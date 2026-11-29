package cloud.huitzil.agrupa_paquetes

import android.Manifest
import android.animation.ObjectAnimator
import android.animation.ValueAnimator
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.min

/// Ventanita transparente que sale encima del widget al tocar un círculo, sin
/// abrir la app: perilla para girar (grupos / artículos) o micrófono para dictar.
/// Se cierra al tocar afuera, con "atrás" o al salir a otra cosa.
class PerillaActivity : Activity() {

    companion object {
        const val EXTRA_MODO = "modo"
        const val GRUPOS = "grupos"
        const val ARTICULOS = "articulos"
        const val GRABAR = "grabar"
        private const val TINTA = 0xFF1C1E22.toInt()
        private const val AMARILLO = 0xFFF2A900.toInt()
        private const val PERMISO_MIC = 1
    }

    private val dp get() = resources.displayMetrics.density
    private lateinit var raiz: FrameLayout
    private lateinit var contenido: LinearLayout
    private var voz: SpeechRecognizer? = null
    private var escuchando = false
    private val handler = Handler(Looper.getMainLooper())
    private var estado: TextView? = null
    private var hechos: TextView? = null
    private var pulso: ObjectAnimator? = null
    // lo último que se entendió, lo más nuevo primero: (texto, ¿fue corrección?)
    private val historial = ArrayDeque<Pair<String, Boolean>>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        SonidoMic.restaurarSiQuedo(this)
        raiz = FrameLayout(this).apply {
            setBackgroundColor(0x59000000)
            // tocar afuera cierra
            setOnClickListener { finish() }
        }
        contenido = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            isClickable = true // que tocar el contenido no cierre
        }
        raiz.addView(contenido, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT))
        when (intent.getStringExtra(EXTRA_MODO)) {
            GRUPOS -> perilla("Grupos", ChuminoWidget.grupos(this).size, ChuminoWidget.maxGrupos(this), 30f) {
                ChuminoWidget.fijarGrupos(this, it)
            }
            ARTICULOS -> perilla("Artículos", ChuminoWidget.articulos(this), ChuminoWidget.MAX_ARTICULOS, 12f) {
                ChuminoWidget.fijarArticulos(this, it)
            }
            else -> microfono()
        }
        setContentView(raiz)
        // encima del círculo que se tocó (el launcher manda dónde está)
        raiz.post { acomodar() }
    }

    private fun acomodar() {
        val b = intent.sourceBounds
        val loc = IntArray(2).also { raiz.getLocationOnScreen(it) }
        val w = contenido.width
        val h = contenido.height
        val cx = b?.centerX()?.minus(loc[0]) ?: (raiz.width / 2)
        val cy = b?.centerY()?.minus(loc[1]) ?: (raiz.height / 2)
        // el círculo (arriba del contenido) centrado en el toque, sin salirse de la pantalla
        val circulo = contenido.getChildAt(0).height
        contenido.x = (cx - w / 2f).coerceIn(0f, (raiz.width - w).toFloat().coerceAtLeast(0f))
        contenido.y = (cy - circulo / 2f).coerceIn(0f, (raiz.height - h).toFloat().coerceAtLeast(0f))
    }

    private fun etiqueta(texto: String, tam: Float) = TextView(this).apply {
        text = texto
        textSize = tam
        setTextColor(Color.WHITE)
        typeface = Typeface.DEFAULT_BOLD
        gravity = Gravity.CENTER
        setShadowLayer(4f, 0f, 1f, Color.BLACK)
    }

    private fun perilla(nombre: String, valor: Int, max: Int, grados: Float, alCambiar: (Int) -> Unit) {
        val lado = (min(resources.displayMetrics.widthPixels, resources.displayMetrics.heightPixels) * .62f).toInt()
        contenido.addView(Perilla(this, valor, 1, max, grados, alCambiar), LinearLayout.LayoutParams(lado, lado))
        contenido.addView(etiqueta(nombre, 18f), LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            topMargin = (8 * dp).toInt()
        })
    }

    // ---------- dictado ----------

    private fun microfono() {
        val lado = (150 * dp).toInt()
        val boton = FrameLayout(this).apply {
            setBackgroundResource(R.drawable.widget_circulo_grande)
            addView(ImageView(context).apply { setImageResource(R.drawable.widget_mic) },
                FrameLayout.LayoutParams((70 * dp).toInt(), (70 * dp).toInt(), Gravity.CENTER))
            // tocar el micrófono termina
            setOnClickListener { finish() }
        }
        contenido.addView(boton, LinearLayout.LayoutParams(lado, lado))
        pulso = ObjectAnimator.ofFloat(boton, View.ALPHA, 1f, .55f).apply {
            duration = 700
            repeatMode = ValueAnimator.REVERSE
            repeatCount = ValueAnimator.INFINITE
        }
        val ancho = (resources.displayMetrics.widthPixels * .86f).toInt()
        estado = etiqueta("Dicta: 1 al A, 2 al D…", 17f)
        hechos = etiqueta("", 24f)
        val lp = { LinearLayout.LayoutParams(ancho, LinearLayout.LayoutParams.WRAP_CONTENT).apply {
            topMargin = (10 * dp).toInt()
        } }
        contenido.addView(estado, lp())
        contenido.addView(hechos, lp())

        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            estado?.text = "Este celular no tiene reconocimiento de voz"
            return
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISO_MIC)
            return
        }
        empezar()
    }

    override fun onRequestPermissionsResult(code: Int, permisos: Array<out String>, r: IntArray) {
        super.onRequestPermissionsResult(code, permisos, r)
        if (code != PERMISO_MIC) return
        if (r.firstOrNull() == PackageManager.PERMISSION_GRANTED) empezar()
        else estado?.text = "Sin permiso del micrófono no puedo escuchar"
    }

    private fun empezar() {
        voz = SpeechRecognizer.createSpeechRecognizer(this).apply { setRecognitionListener(oyente) }
        escuchando = true
        // micrófono largo: pantalla prendida y sin bip en cada reinicio
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        SonidoMic.silenciar(this, true)
        pulso?.start()
        escuchar()
    }

    // El celular corta en cada pausa; aquí se vuelve a poner a escuchar, como el
    // modo continuo de la app.
    private fun escuchar() {
        if (!escuchando) return
        val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "es-MX")
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 5000L)
        voz?.startListening(i)
    }

    private fun reintentar(ms: Long = 80) {
        handler.removeCallbacksAndMessages(null)
        handler.postDelayed({ escuchar() }, ms)
    }

    private val oyente = object : RecognitionListener {
        override fun onPartialResults(b: Bundle?) {
            val t = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
            if (!t.isNullOrBlank()) estado?.text = "\"$t\""
        }

        override fun onResults(b: Bundle?) {
            val t = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
            if (!t.isNullOrBlank()) aplicar(t)
            reintentar()
        }

        override fun onError(error: Int) {
            when (error) {
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> {
                    escuchando = false
                    estado?.text = "Sin permiso del micrófono no puedo escuchar"
                }
                SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> reintentar(800)
                // silencio o no entendió: seguir escuchando
                else -> reintentar()
            }
        }

        override fun onReadyForSpeech(p: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rms: Float) {}
        override fun onBufferReceived(b: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(t: Int, p: Bundle?) {}
    }

    private fun aplicar(frase: String) {
        val total = ChuminoWidget.articulos(this)
        val todos = Interprete.interpretar(frase, ChuminoWidget.grupos(this))
        val validos = todos.filterKeys { it in 1..total }
        val fuera = todos.keys - validos.keys
        if (validos.isNotEmpty()) {
            val antes = ChuminoWidget.armado(this)
            for ((a, g) in validos) {
                val previo = antes.optString("$a", "")
                val cambio = previo.isNotEmpty() && previo != g
                historial.addFirst("$a → $g" + (if (cambio) "  (antes $previo)" else "") to cambio)
            }
            while (historial.size > 6) historial.removeLast()
            ChuminoWidget.asignar(this, validos)
            contenido.performHapticFeedback(HapticFeedbackConstants.CONFIRM)
        }
        estado?.text = if (todos.isEmpty()) "No entendí: \"$frase\"" else "\"$frase\""
        val mal = if (fuera.isEmpty()) "" else "No existen: ${fuera.joinToString(", ")} (máx $total)"
        if (todos.isNotEmpty()) mostrarHistorial(mal)
    }

    /// Últimas asignaciones: la más nueva grande; las correcciones en ámbar.
    private fun mostrarHistorial(mal: String) {
        val sb = SpannableStringBuilder()
        historial.forEachIndexed { i, (t, cambio) ->
            if (i > 0) sb.append("\n")
            val ini = sb.length
            sb.append(t)
            if (cambio) sb.setSpan(ForegroundColorSpan(AMARILLO), ini, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            if (i > 0) sb.setSpan(RelativeSizeSpan(.7f), ini, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        if (mal.isNotEmpty()) {
            val ini = sb.length
            sb.append("\n").append(mal)
            sb.setSpan(RelativeSizeSpan(.7f), ini, sb.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
        }
        hechos?.text = sb
    }

    // Al salir a otra cosa se cierra: no se queda escuchando ni guardada en recientes.
    override fun onPause() {
        super.onPause()
        if (!isChangingConfigurations && !esperandoPermiso()) finish()
    }

    // Mientras sale el diálogo del permiso la ventanita pasa a pausa; no se cierra.
    private fun esperandoPermiso() = intent.getStringExtra(EXTRA_MODO) == GRABAR && voz == null &&
        checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED

    override fun onDestroy() {
        // si estaba dictando, se regresa el sonido (un rato después, para que no suene el bip de cierre)
        if (voz != null) SonidoMic.regresarEnUnRato(this)
        escuchando = false
        handler.removeCallbacksAndMessages(null)
        pulso?.cancel()
        voz?.destroy()
        super.onDestroy()
    }

    override fun finish() {
        super.finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }

    /// Perilla tipo control de volumen, sin marquita: girar el dedo a la derecha
    /// sube y a la izquierda baja, un paso cada [grados] grados.
    private class Perilla(
        context: Context,
        private var valor: Int,
        private val minimo: Int,
        private val maximo: Int,
        grados: Float,
        private val alCambiar: (Int) -> Unit,
    ) : View(context) {
        private val paso = grados * PI.toFloat() / 180f
        private var anterior = 0f
        private var sobrante = 0f
        private var girando = false
        private val d = context.resources.displayMetrics.density
        private val fondo = Paint(Paint.ANTI_ALIAS_FLAG)
        private val borde = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = TINTA
            strokeWidth = 5 * d
        }
        private val texto = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = TINTA
            typeface = Typeface.DEFAULT_BOLD
            textAlign = Paint.Align.CENTER
        }

        private fun angulo(e: MotionEvent) = atan2(e.y - height / 2f, e.x - width / 2f)

        override fun onTouchEvent(e: MotionEvent): Boolean {
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    girando = true
                    anterior = angulo(e)
                    sobrante = 0f
                }
                MotionEvent.ACTION_MOVE -> {
                    val a = angulo(e)
                    var delta = a - anterior
                    // brinco al cruzar ±180°
                    if (delta > PI) delta -= 2 * PI.toFloat()
                    if (delta < -PI) delta += 2 * PI.toFloat()
                    anterior = a
                    sobrante += delta
                    var v = valor
                    while (sobrante >= paso) { sobrante -= paso; if (v < maximo) v++ }
                    while (sobrante <= -paso) { sobrante += paso; if (v > minimo) v-- }
                    if (v != valor) {
                        valor = v
                        performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                        alCambiar(v)
                    }
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> girando = false
            }
            invalidate()
            return true
        }

        override fun onDraw(c: Canvas) {
            val r = min(width, height) / 2f
            fondo.color = if (girando) AMARILLO else Color.WHITE
            c.drawCircle(width / 2f, height / 2f, r - borde.strokeWidth / 2, fondo)
            c.drawCircle(width / 2f, height / 2f, r - borde.strokeWidth / 2, borde)
            texto.textSize = r * .7f
            c.drawText("$valor", width / 2f, height / 2f - (texto.descent() + texto.ascent()) / 2, texto)
        }
    }
}
