import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  // el tu-tú de error; se guarda para que no se libere mientras suena
  private var tutu: AVAudioPlayer?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // Mismo canal que MainActivity.kt en Android. En iOS "microfonoLargo" deja la
    // pantalla prendida mientras se dicta: si el iPhone se bloquea, iOS suspende la
    // app y el micrófono se corta.
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ChuminoWidget") {
      let canal = FlutterMethodChannel(
        name: "chumino/widget", binaryMessenger: registrar.messenger())
      canal.setMethodCallHandler { llamada, resultado in
        switch llamada.method {
        case "microfonoLargo":
          let activo = (llamada.arguments as? Bool) ?? false
          DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = activo
          }
          resultado(nil)
        case "tutu":
          // sin tocar la sesión de audio (la del micrófono sigue igual); mientras
          // se escucha la sesión es playAndRecord y suena aunque el iPhone esté en silencio
          let llave = FlutterDartProject.lookupKey(forAsset: "assets/sonidos/error.wav")
          if let ruta = Bundle.main.path(forResource: llave, ofType: nil) {
            self.tutu = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: ruta))
            self.tutu?.play()
          }
          resultado(nil)
        case "actualizar":
          resultado(nil) // sin widget de inicio en iOS por ahora
        default:
          resultado(FlutterMethodNotImplemented)
        }
      }
    }
  }
}
