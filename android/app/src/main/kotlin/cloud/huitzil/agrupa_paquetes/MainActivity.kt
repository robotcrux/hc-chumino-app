package cloud.huitzil.agrupa_paquetes

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Si la app murió con el micrófono largo prendido, el sonido quedó silenciado: se regresa
        SonidoMic.restaurarSiQuedo(this)
    }

    // Canal con lib/widget_chumino.dart: la app avisa cuando cambia algo.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "chumino/widget").setMethodCallHandler { call, result ->
            when (call.method) {
                "actualizar" -> {
                    ChuminoWidget.dibujarTodos(applicationContext)
                    result.success(null)
                }
                // Micrófono largo (dictado de 20-30 min): pantalla prendida + sin bip en cada reinicio
                "microfonoLargo" -> {
                    val activo = call.arguments as? Boolean ?: false
                    if (activo) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    SonidoMic.silenciar(this, activo)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
