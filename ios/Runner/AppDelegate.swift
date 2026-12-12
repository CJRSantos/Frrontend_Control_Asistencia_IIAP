import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "QrImageSharePlugin") {
      QrImageSharePlugin.register(with: registrar)
    }
  }
}

private final class QrImageSharePlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "pe.gob.iiap.attendance/qr_share",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "shareQrImage" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let arguments = call.arguments as? [String: Any],
        let typedImage = arguments["image"] as? FlutterStandardTypedData,
        let image = UIImage(data: typedImage.data)
      else {
        result(FlutterError(code: "INVALID_IMAGE", message: "La imagen QR no es válida.", details: nil))
        return
      }

      let text = arguments["text"] as? String ?? ""
      DispatchQueue.main.async {
        guard let controller = registrar.viewController() else {
          result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "No se encontró la pantalla para compartir.", details: nil))
          return
        }
        let activity = UIActivityViewController(activityItems: [image, text], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
          popover.sourceView = controller.view
          popover.sourceRect = CGRect(
            x: controller.view.bounds.midX,
            y: controller.view.bounds.midY,
            width: 0,
            height: 0
          )
          popover.permittedArrowDirections = []
        }
        controller.present(activity, animated: true) { result(nil) }
      }
    }
  }
}
