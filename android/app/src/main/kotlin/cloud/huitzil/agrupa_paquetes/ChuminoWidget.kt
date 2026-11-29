package cloud.huitzil.agrupa_paquetes

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

/// Widget de Chumino: círculo de grupos, círculo grande "Grabar" y círculo de
/// artículos. Cada uno abre [PerillaActivity] encima del widget (sin abrir la app):
/// perilla para girar o micrófono para dictar. Lee y guarda en las mismas
/// preferencias que lib/almacen.dart, con el mismo formato de Flutter.
class ChuminoWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        dibujarTodos(context)
    }

    companion object {
        // Así guarda shared_preferences de Flutter: prefijo "flutter." y las listas
        // como JSON detrás de este prefijo.
        private const val ARCHIVO = "FlutterSharedPreferences"
        private const val PREFIJO_LISTA = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu!"
        private const val LETRAS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        const val MAX_ARTICULOS = 999

        private fun prefs(context: Context) = context.getSharedPreferences(ARCHIVO, Context.MODE_PRIVATE)

        fun grupos(context: Context): MutableList<String> {
            val s = prefs(context).getString("flutter.grupos", null)
                ?: return mutableListOf("A", "B", "C", "D")
            val a = JSONArray(s.removePrefix(PREFIJO_LISTA))
            return MutableList(a.length()) { a.getString(it) }
        }

        fun articulos(context: Context) = prefs(context).getLong("flutter.articulos", 30L).toInt()

        fun armado(context: Context) = JSONObject(prefs(context).getString("flutter.armado", null) ?: "{}")

        /// Igual que Almacen.configurar: se quitan del armado los artículos de
        /// grupos borrados o con número mayor al total.
        private fun guardar(context: Context, g: List<String>, n: Int, armado: JSONObject = armado(context)) {
            for (k in armado.keys().asSequence().toList()) {
                if (k.toInt() > n || armado.getString(k) !in g) armado.remove(k)
            }
            prefs(context).edit()
                .putString("flutter.grupos", PREFIJO_LISTA + JSONArray(g).toString())
                .putLong("flutter.articulos", n.toLong())
                .putString("flutter.armado", armado.toString())
                .apply()
            dibujarTodos(context)
        }

        /// Cuántos grupos caben: los que hay más las letras que faltan.
        fun maxGrupos(context: Context): Int {
            val g = grupos(context)
            return g.size + LETRAS.count { it.toString() !in g }
        }

        /// Perilla de grupos: subir agrega letras libres; bajar quita los últimos.
        fun fijarGrupos(context: Context, n: Int) {
            val g = grupos(context)
            while (g.size < n) g.add(LETRAS.map { it.toString() }.firstOrNull { it !in g } ?: break)
            while (g.size > n && g.size > 1) g.removeAt(g.size - 1)
            guardar(context, g, articulos(context))
        }

        fun fijarArticulos(context: Context, n: Int) {
            guardar(context, grupos(context), n.coerceIn(1, MAX_ARTICULOS))
        }

        /// Lo dictado en el widget: igual que Almacen.asignar.
        fun asignar(context: Context, nuevos: Map<Int, String>) {
            val armado = armado(context)
            for ((a, g) in nuevos) armado.put("$a", g)
            guardar(context, grupos(context), articulos(context), armado)
        }

        fun dibujarTodos(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, ChuminoWidget::class.java))
            if (ids.isEmpty()) return
            val v = vista(context)
            for (id in ids) manager.updateAppWidget(id, v)
        }

        private fun abrir(context: Context, modo: String, codigo: Int): PendingIntent {
            val i = Intent(context, PerillaActivity::class.java)
                .putExtra(PerillaActivity.EXTRA_MODO, modo)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            return PendingIntent.getActivity(
                context, codigo, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        private fun vista(context: Context): RemoteViews {
            val v = RemoteViews(context.packageName, R.layout.widget_chumino)
            v.setTextViewText(R.id.grupos_circulo, "${grupos(context).size}")
            v.setTextViewText(R.id.art_circulo, "${articulos(context)}")
            v.setOnClickPendingIntent(R.id.grupos_circulo, abrir(context, PerillaActivity.GRUPOS, 5101))
            v.setOnClickPendingIntent(R.id.grabar, abrir(context, PerillaActivity.GRABAR, 5102))
            v.setOnClickPendingIntent(R.id.art_circulo, abrir(context, PerillaActivity.ARTICULOS, 5103))
            return v
        }
    }
}
