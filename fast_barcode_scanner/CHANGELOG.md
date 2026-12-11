## 5.0.3
- iOS: a prévia é ligada à sessão sem a thread principal esperar o `startRunning` (a tela congelava ao abrir a câmera)

## 5.0.2
- `init` com uma câmera ainda aberta do lado nativo libera a anterior e inicia de novo, em vez de devolver `ALREADY_INITIALIZED`

## 5.0.1
- iOS: prévia ligada à sessão da câmera na mesma fila do start/stop (crash do `startRunning` entre `beginConfiguration` e `commitConfiguration` ao abrir a tela)
- `CameraController`: `initialize` e `dispose` em fila; com a câmera já iniciada o `initialize` reconfigura (tela aberta enquanto a anterior liberava a câmera dava `ALREADY_INITIALIZED` no Android)

## 5.0.0
- Suporte flutter 3.50.1 (Dart 3.14), Java 25, compileSdk 37 e iOS mínimo 15.0
- Android com Gradle KTS (AGP 9) e CameraX 1.7.0; iOS com Swift Package Manager
- Seletor de imagem do iOS usa o view controller do registrar (compatível com UIScene)
- Android: `dispose` repetido ou com a câmera ainda iniciando não lança mais `NOT_INITIALIZED` e libera a textura
- Android: aparelho sem câmera ou câmera indisponível devolve erro em vez de fechar o app; câmera não liga se a tela fechou durante o carregamento
- iOS: sessão da câmera iniciada, parada e configurada na mesma fila (crash do `startRunning` entre `beginConfiguration` e `commitConfiguration`)
- `dispose` não lança mais erro e `BarcodeCamera` não chama `setState` depois de fechada
- `CameraController`: falha que não é `Error` (ex.: câmera sem permissão) vira estado de erro em vez de exceção solta; trava de configuração sempre liberada

## 4.0.0
- Suporte flutter 3.35.5

## 3.0.0
- Suporte flutter 3.24.3

## 2.1.1
- Remove rethrow

## 2.1.0
- Add flutter exception handling, safe set state for barcode camera

## 2.0.0-dev.10
- Update nexus to gojitsu

## 2.0.0-dev.9
- fix android build

## 2.0.0-dev.8
- Fix iOS freezing issue

## 2.0.0-dev.7
- Fix error handling for iOS Vision scanner

## 2.0.0-dev.2

- Analyze still images from binary or native image pickers on iOS and Android
- Added options to customize the QR scanner: sensingColor, backgroundColor, cutOutShape, cutOutBorderColor
- Added first tests
- Even more refactoring
- Simplified Readme

## 2.0.0-dev.1

- Added ability to change the scanner configuration while running
- Restructured and simplified native code on iOS and Android
- Fully implemented error handling
- UPC-A is now correctly reported on iOS (EAN-13 with a leading 0 is regarded as UPC-A).
- Massively improved sample app with controls over all features.
- Updated CameraX and ML Kit to the newest versions

## 1.1.4

- Fixes `pauseDetector` on iOS
- Fixes no error reported when permissions are denied on Android
- Updates CameraX (compileSdk is now 31)

## 1.1.3

- Remove references to FlutterActivity (required by local_auth package)

## 1.1.2

- Fixed a bug where the app would crash when denying permissions on iOS.
- Smaller code cleanups
- Updated CameraX and ML Kit to latest versions.

## 1.1.1

- Camera position now taken into account on Android.
- Fix DetectionMode.pauseDetection on Android.
- Updated CameraX to v1.1.0-alpha05

## 1.1.0

- Relaxed kotlin version to 1.3.50
- Updated MLKit version (16.1.2)
- The camera state now contains the torch state (on/off)
- Fixed toggling the torch in the example project

## 1.0.2

- Even more documentation.

## 1.0.1

- Updated documentation.

## 1.0.0

- Initial pre-release.
