package cloud.huitzil.agrupa_paquetes

/// Copia de lib/interprete.dart para dictar desde el widget sin abrir la app.
/// Si cambias uno, cambia el otro.
/// "1 al a 2 al d 5 c"  /  "uno a la a, dos a la de, cinco ce"  ->  {1: A, 2: D, 5: C}
/// Regla: tras cada número, la ÚLTIMA palabra que sea grupo antes del siguiente
/// número es su grupo (así "a la a" o "al a" no confunden la preposición con el grupo A).
object Interprete {
    private val numeros = mapOf(
        "cero" to 0, "uno" to 1, "una" to 1, "un" to 1, "dos" to 2, "tres" to 3, "cuatro" to 4,
        "cinco" to 5, "seis" to 6, "siete" to 7, "ocho" to 8, "nueve" to 9, "diez" to 10,
        "once" to 11, "doce" to 12, "trece" to 13, "catorce" to 14, "quince" to 15,
        "dieciseis" to 16, "diecisiete" to 17, "dieciocho" to 18, "diecinueve" to 19,
        "veinte" to 20, "veintiuno" to 21, "veintidos" to 22, "veintitres" to 23,
        "veinticuatro" to 24, "veinticinco" to 25, "veintiseis" to 26, "veintisiete" to 27,
        "veintiocho" to 28, "veintinueve" to 29, "treinta" to 30, "cuarenta" to 40,
        "cincuenta" to 50, "sesenta" to 60, "setenta" to 70, "ochenta" to 80, "noventa" to 90,
        "cien" to 100,
    )

    // cómo se oye cada letra en español
    private val letrasHabladas = mapOf(
        "a" to listOf("a"), "b" to listOf("b", "be"), "c" to listOf("c", "ce", "se"), "d" to listOf("d", "de"),
        "e" to listOf("e"), "f" to listOf("f", "efe"), "g" to listOf("g", "ge"), "h" to listOf("h", "hache"),
        "i" to listOf("i"), "j" to listOf("j", "jota"), "k" to listOf("k", "ka"), "l" to listOf("l", "ele"),
        "m" to listOf("m", "eme"), "n" to listOf("n", "ene"), "ñ" to listOf("ñ", "eñe"), "o" to listOf("o"),
        "p" to listOf("p", "pe"), "q" to listOf("q", "cu"), "r" to listOf("r", "erre", "ere"),
        "s" to listOf("s", "ese"), "t" to listOf("t", "te"), "u" to listOf("u"), "v" to listOf("v", "ve", "uve"),
        "w" to listOf("w"), "x" to listOf("x", "equis"), "y" to listOf("ye"), "z" to listOf("z", "zeta"),
    )

    private fun sinAcentos(s: String) = s.lowercase()
        .replace('á', 'a').replace('é', 'e').replace('í', 'i').replace('ó', 'o').replace('ú', 'u')

    private fun vocabulario(grupos: List<String>): Map<String, String> {
        val voc = mutableMapOf<String, String>()
        val hayV = grupos.any { sinAcentos(it) == "v" }
        for (g in grupos) {
            val n = sinAcentos(g)
            for (v in letrasHabladas[n] ?: emptyList()) voc[v] = g
            // en México "ve" suele decirse por la B si no hay grupo V
            if (n == "b" && !hayV) {
                voc["ve"] = g
                voc["v"] = g
            }
        }
        // el nombre exacto del grupo gana sobre cualquier letra hablada
        for (g in grupos) voc[sinAcentos(g)] = g
        return voc
    }

    fun interpretar(frase: String, grupos: List<String>): Map<Int, String> {
        val voc = vocabulario(grupos)
        var limpia = sinAcentos(frase)
            // separa "1a" / "2d" pegados
            .replace(Regex("(\\d)([a-zñ])"), "$1 $2")
            .replace(Regex("([a-zñ])(\\d)"), "$1 $2")
            .replace(Regex("[^\\w\\dñ]+"), " ")
        // "treinta y cinco" -> 35
        limpia = Regex("\\b(treinta|cuarenta|cincuenta|sesenta|setenta|ochenta|noventa) y " +
            "(uno|dos|tres|cuatro|cinco|seis|siete|ocho|nueve)\\b")
            .replace(limpia) { m -> "${numeros[m.groupValues[1]]!! + numeros[m.groupValues[2]]!!}" }

        val resultado = linkedMapOf<Int, String>()
        var articulo: Int? = null
        var grupo: String? = null
        fun cerrar() {
            val a = articulo
            val g = grupo
            if (a != null && g != null) resultado[a] = g
        }
        for (t in limpia.split(' ').filter { it.isNotEmpty() }) {
            val n = t.toIntOrNull() ?: numeros[t]
            if (n != null) {
                cerrar()
                articulo = n
                grupo = null
            } else if (articulo != null && voc.containsKey(t)) {
                grupo = voc[t]
            }
        }
        cerrar()
        return resultado
    }
}
