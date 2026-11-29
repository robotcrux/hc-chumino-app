package cloud.huitzil.agrupa_paquetes

import android.content.Context
import android.media.AudioManager
import android.os.Handler
import android.os.Looper

/// Micrófono largo (app y widget): silencia los streams por donde Android toca
/// el "bip" del reconocedor cada vez que vuelve a escuchar. Se guarda una marca
/// para regresar el sonido si la app muere con el micrófono prendido.
object SonidoMic {
    private val STREAMS_BIP = intArrayOf(
        AudioManager.STREAM_MUSIC, AudioManager.STREAM_NOTIFICATION, AudioManager.STREAM_SYSTEM)
    private const val PREFS = "chumino_mic"
    private const val SILENCIADO = "silenciado"
    private val handler = Handler(Looper.getMainLooper())

    fun silenciar(context: Context, silenciar: Boolean) {
        handler.removeCallbacksAndMessages(null)
        val ctx = context.applicationContext
        val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val dir = if (silenciar) AudioManager.ADJUST_MUTE else AudioManager.ADJUST_UNMUTE
        for (s in STREAMS_BIP) {
            // algunos celulares piden permiso de "No molestar" para ciertos streams: se ignora
            try { am.adjustStreamVolume(s, dir, 0) } catch (_: Exception) {}
        }
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(SILENCIADO, silenciar).apply()
    }

    /// Regresa el sonido un momento después, para que tampoco suene el bip de cierre.
    fun regresarEnUnRato(context: Context, ms: Long = 800) {
        val ctx = context.applicationContext
        handler.removeCallbacksAndMessages(null)
        handler.postDelayed({ silenciar(ctx, false) }, ms)
    }

    /// Al arrancar: si quedó silenciado de una vez anterior, se regresa.
    fun restaurarSiQuedo(context: Context) {
        if (context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(SILENCIADO, false)) {
            silenciar(context, false)
        }
    }
}
