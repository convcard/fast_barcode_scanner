import 'dart:async';

import 'package:fast_barcode_scanner/fast_barcode_scanner.dart';
import 'package:fast_barcode_scanner_platform_interface/fast_barcode_scanner_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/widgets.dart';

class ScannerState {
  final PreviewConfiguration? cameraInformation;
  final ScannerConfiguration? scannerConfig;
  final bool torch;
  /// Falha da câmera (inclusive PlatformException, como câmera sem permissão).
  final Object? error;

  bool get isInitialized => scannerConfig != null && cameraInformation != null;

  const ScannerState.uninitialized() : cameraInformation = null, scannerConfig = null, torch = false, error = null;

  ScannerState(this.cameraInformation, this.scannerConfig, this.torch, this.error);

  ScannerState withTorch(bool active) {
    return ScannerState(cameraInformation, scannerConfig, active, error);
  }

  ScannerState withError(Object error) {
    return ScannerState(null, null, torch, error);
  }

  @override
  String toString() {
    return 'ScannerState{cameraInformation: $cameraInformation, scannerConfig: $scannerConfig, torch: $torch, error: $error}';
  }
}

/// This class is purely for convinience. You can use [MethodChannelFastBarcodeScanner]
/// or even [FastBarcodeScannerPlatform] directly, if you so wish.
class CameraController {
  CameraController._internal() : super();
  static final shared = CameraController._internal();

  StreamSubscription? _scanSilencerSubscription;

  final _platform = FastBarcodeScannerPlatform.instance;

  DateTime? _lastScanTime;

  final state = ValueNotifier(const ScannerState.uninitialized());
  final resultNotifier = ValueNotifier(List<Barcode>.empty());
  final eventNotifier = ValueNotifier(ScannerEvent.uninitialized);

  static const scannedCodeTimeout = Duration(milliseconds: 250);

  /// A lock that prevents additional commands to the platform side.
  ///
  /// Locks while the platfrom is configuring the camera.
  bool _isConfiguringLock = false;

  /// Fila do initialize/dispose: a câmera é compartilhada, e uma tela que abre enquanto a anterior ainda libera a
  /// câmera chamava o init antes do dispose terminar (ALREADY_INITIALIZED no Android).
  Future<void> _lifecycle = Future.value();

  Future<void> _enqueueLifecycle(Future<void> Function() action) {
    final result = _lifecycle.then((_) => action());
    _lifecycle = result.catchError((_) {});
    return result;
  }

  /// User-defined handler that is called on barcode detection.
  OnDetectionHandler? _onScan;

  /// Builds a wrapper for [_onScan].
  ///
  /// This ensures that each scan receipt is done consistently.
  /// We log [_lastScanTime] and update the [resultNotifier] ValueNotifier
  OnDetectionHandler _buildScanHandler(OnDetectionHandler? onScan) {
    return (barcodes) {
      _lastScanTime = DateTime.now();
      resultNotifier.value = barcodes;
      onScan?.call(barcodes);
    };
  }

  Future<void> initialize({
    required List<BarcodeType> types,
    required Resolution resolution,
    required Framerate framerate,
    required CameraPosition position,
    required DetectionMode mode,
    required ApiMode api,
    OnDetectionHandler? onScan,
  }) {
    return _enqueueLifecycle(() => _initialize(types, resolution, framerate, position, mode, api, onScan));
  }

  Future<void> _initialize(
    List<BarcodeType> types,
    Resolution resolution,
    Framerate framerate,
    CameraPosition position,
    DetectionMode mode,
    ApiMode api,
    OnDetectionHandler? onScan,
  ) async {
    // A decisão entre iniciar e reconfigurar é tomada na fila, depois do dispose pendente da tela anterior.
    if (state.value.isInitialized) {
      await configure(types: types, resolution: resolution, framerate: framerate, mode: mode, position: position, onScan: onScan);
      return;
    }

    try {
      print('[FAST_BARCODE_SCANNER] init');
      final cameraInfo = await _platform.init(types, resolution, framerate, mode, position, api);

      _onScan = _buildScanHandler(onScan);

      _scanSilencerSubscription?.cancel();
      _scanSilencerSubscription = Stream.periodic(scannedCodeTimeout).listen((event) {
        final scanTime = _lastScanTime;
        if (scanTime != null && DateTime.now().difference(scanTime) > scannedCodeTimeout) {
          // it's been too long since we've seen a scanned code, clear the list
          resultNotifier.value = const <Barcode>[];
        }
      });

      _platform.setOnDetectHandler(_onDetectHandler);

      final scanner = ScannerConfiguration(types, resolution, framerate, mode, position);

      state.value = ScannerState(cameraInfo, scanner, false, null);
      eventNotifier.value = ScannerEvent.resumed;
      print('[FAST_BARCODE_SCANNER] initialized');
    } catch (error) {
      // Câmera negada ou indisponível vira estado de erro (o BarcodeCamera mostra o errorBuilder), não exceção solta.
      print('[FAST_BARCODE_SCANNER] init error $error');
      state.value = state.value.withError(error);
      eventNotifier.value = ScannerEvent.error;
    }
  }

  /// Falha do lado nativo ao liberar (câmera nunca iniciada, já liberada) não interessa a quem está saindo da tela:
  /// o estado volta para não inicializado de qualquer jeito, para a próxima tela iniciar a câmera do zero.
  Future<void> dispose() {
    return _enqueueLifecycle(_dispose);
  }

  Future<void> _dispose() async {
    try {
      await _platform.dispose();
    } catch (error) {
      print('[FAST_BARCODE_SCANNER] dispose error $error');
    }

    _scanSilencerSubscription?.cancel();
    _scanSilencerSubscription = null;
    state.value = const ScannerState.uninitialized();
    eventNotifier.value = ScannerEvent.uninitialized;
  }

  Future<void> pauseCamera() async {
    try {
      await _platform.stop();
      eventNotifier.value = ScannerEvent.paused;
    } catch (error) {
      state.value = state.value.withError(error);
      eventNotifier.value = ScannerEvent.error;
    }
  }

  Future<void> resumeCamera() async {
    try {
      await _platform.start();
      eventNotifier.value = ScannerEvent.resumed;
    } catch (error) {
      state.value = state.value.withError(error);
      eventNotifier.value = ScannerEvent.error;
    }
  }

  Future<void> pauseScanner() async {
    try {
      await _platform.stopDetector();
    } catch (error) {
      state.value = state.value.withError(error);
      eventNotifier.value = ScannerEvent.error;
    }
  }

  Future<void> resumeScanner() async {
    try {
      await _platform.startDetector();
    } catch (error) {
      state.value = state.value.withError(error);
      eventNotifier.value = ScannerEvent.error;
    }
  }

  Future<bool> toggleTorch() async {
    if (!state.value.isInitialized || _isConfiguringLock) {
      return state.value.torch;
    }

    _isConfiguringLock = true;

    try {
      final torchState = await _platform.toggleTorch();
      state.value = state.value.withTorch(torchState);
    } catch (error) {
      state.value = state.value.withError(error);
      eventNotifier.value = ScannerEvent.error;
    } finally {
      _isConfiguringLock = false;
    }

    return state.value.torch;
  }

  Future<void> configure({
    List<BarcodeType>? types,
    Resolution? resolution,
    Framerate? framerate,
    DetectionMode? mode,
    CameraPosition? position,
    OnDetectionHandler? onScan,
  }) async {
    if (!state.value.isInitialized || _isConfiguringLock) return;

    _isConfiguringLock = true;

    final scannerConfig = state.value.scannerConfig!;

    try {
      final preview = await _platform.changeConfiguration(
        types: types,
        resolution: resolution,
        framerate: framerate,
        mode: mode,
        position: position,
      );

      final scanner = scannerConfig.copyWith(types: types, resolution: resolution, framerate: framerate, mode: mode, position: position);

      _onScan = _buildScanHandler(onScan);

      state.value = ScannerState(preview, scanner, state.value.torch, null);
    } catch (error) {
      state.value = state.value.withError(error);
      eventNotifier.value = ScannerEvent.error;
    } finally {
      _isConfiguringLock = false;
    }
  }

  Future<List<Barcode>?> scanImage(ImageSource source) async {
    try {
      return await _platform.scanImage(source);
    } catch (error) {
      return null;
    }
  }

  void _onDetectHandler(List<Barcode> codes) {
    eventNotifier.value = ScannerEvent.detected;
    _onScan?.call(codes);
  }
}

sealed class ScanResult {
  final List<Barcode> barcodes;
  final DateTime timestamp;

  ScanResult(this.barcodes) : timestamp = DateTime.now();

  ScanResult.none() : this([]);
}
