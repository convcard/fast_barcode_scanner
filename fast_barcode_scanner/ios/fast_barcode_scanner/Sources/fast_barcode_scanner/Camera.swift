import AVFoundation
import QuartzCore

class Camera: NSObject {

    // MARK: Session Management

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "fast_barcode_scanner.session.serial")
    private var deviceInput: AVCaptureDeviceInput!
    private var captureDevice: AVCaptureDevice { deviceInput.device }
    private var scanner: BarcodeScanner

    private(set) var configuration: ScannerConfiguration
    private(set) var previewConfiguration: PreviewConfiguration!
    private var torchState = false
    private var isSessionRunning = false

    init(configuration: ScannerConfiguration, scanner: BarcodeScanner) throws {
        self.scanner = scanner
        self.configuration = configuration
        super.init()

        var authorizationGranted = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined:
            sessionQueue.suspend()
            AVCaptureDevice.requestAccess(for: .video) { granted in
                authorizationGranted = granted
                self.sessionQueue.resume()
            }
        default:
            authorizationGranted = false
        }

        try sessionQueue.sync {
            if authorizationGranted {
                try self.configureSession(configuration: configuration)
                self.addObservers()
            } else {
                throw ScannerError.unauthorized
            }
        }
    }

    deinit {
        removeObservers()
    }

    func configureSession(configuration: ScannerConfiguration) throws {
        let requestedDevice: AVCaptureDevice?

        // Grab the requested camera device, otherwise toggle the position and try again.
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera,
                                                for: .video,
                                                position: configuration.position) {
            requestedDevice = device
        } else if let device = AVCaptureDevice.default(.builtInWideAngleCamera,
                                                       for: .video,
                                                       position: configuration.position == .back ? .front : .back) {
            requestedDevice = device
        } else {
            requestedDevice = nil
        }

        guard let device = requestedDevice else {
            throw ScannerError.noInputDeviceForConfig(configuration)
        }

        do {
            session.beginConfiguration()
            // Um throw no meio deixaria a configuração aberta e o próximo startRunning derrubaria o app.
            defer { session.commitConfiguration() }

            session.inputs.forEach(session.removeInput)

            let deviceInput = try AVCaptureDeviceInput(device: device)

            if session.canAddInput(deviceInput) {
                session.addInput(deviceInput)
                self.deviceInput = deviceInput
            } else {
                throw ScannerError.configurationError("Could not add video device input to session")
            }

            // Attach scanner to the session
            self.scanner.session = session
            self.scanner.symbologies = configuration.codes
            self.scanner.onDetection = { [weak self] in
                guard let self = self else { return }

                switch configuration.detectionMode {
                case .pauseDetection:
                    self.scanner.stop()
                case .pauseVideo:
                    self.stop()
                case .continuous: break
                }
            }
        }

        // Find the optimal settings for the requested resolution and frame rate.
        guard let optimalFormat = captureDevice.formats.first(where: {
            let dimensions = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            let mediaSubType = CMFormatDescriptionGetMediaSubType($0.formatDescription).toString()

            return $0.videoSupportedFrameRateRanges.first!.maxFrameRate >= configuration.framerate.doubleValue
                && dimensions.height >= configuration.resolution.height
                && dimensions.width >= configuration.resolution.width
                && mediaSubType == "420f" // maybe 420v is also ok? Who knows...
        }) else {
            throw ScannerError.cameraNotSuitable(configuration.resolution, configuration.framerate)
        }

        do {
            try captureDevice.lockForConfiguration()
            captureDevice.activeFormat = optimalFormat
            captureDevice.activeVideoMaxFrameDuration =
                optimalFormat.videoSupportedFrameRateRanges.first!.minFrameDuration
            captureDevice.unlockForConfiguration()
        } catch {
            throw ScannerError.configurationError(error.localizedDescription)
        }

        let previewSize = CMVideoFormatDescriptionGetDimensions(captureDevice.activeFormat.formatDescription)

        self.configuration = configuration

        self.previewConfiguration = PreviewConfiguration(width: previewSize.width,
                             height: previewSize.height,
                             targetRotation: 0,
                             textureId: 0)
    }

    /// Troca de configuração na mesma fila do start/stop, para o startRunning nunca cair no meio dela.
    func reconfigure(configuration: ScannerConfiguration) throws {
        try sessionQueue.sync {
            try self.configureSession(configuration: configuration)
        }
    }

    /// Ligar a prévia à sessão também configura a sessão (cria a conexão da camada): na mesma fila do start/stop,
    /// para o startRunning nunca cair no meio dela. Assíncrono: com `sync`, a thread principal esperava o startRunning
    /// (0,5 a 2 s) e a tela congelava ao abrir a câmera. O `CATransaction` confirma a mudança da camada fora da main.
    func attachPreview(_ layer: AVCaptureVideoPreviewLayer) {
        sessionQueue.async {
            CATransaction.begin()
            layer.session = self.session
            CATransaction.commit()
        }
    }

    func start() throws {
        scanner.start()
        sessionQueue.async {
            self.session.startRunning()
            self.isSessionRunning = self.session.isRunning
        }

        if torchState {
            try toggleTorch()
        }
    }

    func stop() {
        torchState = captureDevice.isTorchActive
        // Captura forte: no dispose a câmera é solta logo depois do stop, e a sessão precisa parar mesmo assim.
        sessionQueue.async {
            self.session.stopRunning()
            self.isSessionRunning = self.session.isRunning
        }
    }

    @discardableResult
    func toggleTorch() throws -> Bool {
        guard captureDevice.isTorchAvailable else { return false }

        try captureDevice.lockForConfiguration()
        captureDevice.torchMode = captureDevice.isTorchActive ? .off : .on
        captureDevice.unlockForConfiguration()

        return captureDevice.torchMode == .on
    }

    func startDetector() {
        scanner.start()
    }

    func stopDetector() {
        scanner.stop()
    }

    // MARK: KVO and Notifications
    private var runtimeErrorObserver: NSObjectProtocol?

    // A notificação pode chegar em outra thread enquanto a câmera está sendo liberada: observer por bloco com weak self.
    func addObservers() {
        runtimeErrorObserver = NotificationCenter.default.addObserver(forName: .AVCaptureSessionRuntimeError,
                                                                      object: session,
                                                                      queue: nil) { [weak self] notification in
            self?.sessionRuntimeError(notification: notification)
        }
    }

    func removeObservers() {
        if let observer = runtimeErrorObserver {
            NotificationCenter.default.removeObserver(observer)
            runtimeErrorObserver = nil
        }
    }

    // MARK: AVError handling

    func sessionRuntimeError(notification: Notification) {
        guard let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError else { return }

        // Try to restart, if session was running
        guard error.code == .mediaServicesWereReset else { return }

        sessionQueue.async { [weak self] in
            guard let self = self, self.isSessionRunning else { return }

            self.session.startRunning()
            self.isSessionRunning = self.session.isRunning
        }
    }
}
