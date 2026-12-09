import Flutter
import AVFoundation

class PreviewViewFactory: NSObject, FlutterPlatformViewFactory {
    weak var camera: Camera?

    var preview: PreviewView?

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        let view = PreviewView(frame: frame)
        camera?.attachPreview(view.videoPreviewLayer)
        preview = view
        return view
    }
}
