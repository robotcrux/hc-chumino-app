// Convierte lo dictado en asignaciones artículo -> grupo.
// "1 al a 2 al d 5 c"  /  "uno a la a, dos a la de, cinco ce"  ->  {1: A, 2: D, 5: C}
// Regla: tras cada número, la ÚLTIMA palabra que sea grupo antes del siguiente
// número es su grupo (así "a la a" o "al a" no confunden la preposición con el grupo A).
// Varios números antes del grupo van todos a ese grupo: "1, 2, 3 al A check".

const _numeros = {
  'cero': 0, 'uno': 1, 'una': 1, 'un': 1, 'dos': 2, 'tres': 3, 'cuatro': 4,
  'cinco': 5, 'seis': 6, 'siete': 7, 'ocho': 8, 'nueve': 9, 'diez': 10,
  'once': 11, 'doce': 12, 'trece': 13, 'catorce': 14, 'quince': 15,
  'dieciseis': 16, 'diecisiete': 17, 'dieciocho': 18, 'diecinueve': 19,
  'veinte': 20, 'veintiuno': 21, 'veintidos': 22, 'veintitres': 23,
  'veinticuatro': 24, 'veinticinco': 25, 'veintiseis': 26, 'veintisiete': 27,
  'veintiocho': 28, 'veintinueve': 29, 'treinta': 30, 'cuarenta': 40,
  'cincuenta': 50, 'sesenta': 60, 'setenta': 70, 'ochenta': 80, 'noventa': 90,
  'cien': 100,
};

// cómo se oye cada letra en español
const _letrasHabladas = {
  'a': ['a'], 'b': ['b', 'be'], 'c': ['c', 'ce', 'se'], 'd': ['d', 'de'],
  'e': ['e'], 'f': ['f', 'efe'], 'g': ['g', 'ge'], 'h': ['h', 'hache'],
  'i': ['i'], 'j': ['j', 'jota'], 'k': ['k', 'ka'], 'l': ['l', 'ele'],
  'm': ['m', 'eme'], 'n': ['n', 'ene'], 'ñ': ['ñ', 'eñe'], 'o': ['o'],
  'p': ['p', 'pe'], 'q': ['q', 'cu'], 'r': ['r', 'erre', 'ere'],
  's': ['s', 'ese'], 't': ['t', 'te'], 'u': ['u'], 'v': ['v', 've', 'uve'],
  'w': ['w'], 'x': ['x', 'equis'], 'y': ['ye'], 'z': ['z', 'zeta'],
};

String sinAcentos(String s) => s
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u');

Map<String, String> _vocabulario(List<String> grupos) {
  final voc = <String, String>{};
  final hayV = grupos.any((g) => sinAcentos(g) == 'v');
  for (final g in grupos) {
    final n = sinAcentos(g);
    for (final v in _letrasHabladas[n] ?? const <String>[]) {
      voc[v] = g;
    }
    // en México "ve" suele decirse por la B si no hay grupo V
    if (n == 'b' && !hayV) {
      voc['ve'] = g;
      voc['v'] = g;
    }
  }
  // el nombre exacto del grupo gana sobre cualquier letra hablada
  for (final g in grupos) {
    voc[sinAcentos(g)] = g;
  }
  return voc;
}

// cómo puede escribir el dictado la palabra "check" (sin acentos)
const _cierres = {'check', 'chek', 'chec', 'cheque', 'checke', 'chequ', 'checks'};

Map<int, String> interpretar(String frase, List<String> grupos) {
  final voc = _vocabulario(grupos);
  var limpia = sinAcentos(frase)
      // separa "1a" / "2d" pegados
      .replaceAllMapped(RegExp(r'(\d)([a-zñ])'), (m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(RegExp(r'([a-zñ])(\d)'), (m) => '${m[1]} ${m[2]}')
      .replaceAll(RegExp(r'[^\w\dñ]+'), ' ');
  // "treinta y cinco" -> 35
  limpia = limpia.replaceAllMapped(
      RegExp(r'\b(treinta|cuarenta|cincuenta|sesenta|setenta|ochenta|noventa) y '
          r'(uno|dos|tres|cuatro|cinco|seis|siete|ocho|nueve)\b'),
      (m) => '${_numeros[m[1]]! + _numeros[m[2]]!}');

  final resultado = <int, String>{};
  // varios números seguidos esperan juntos a su grupo: "1, 2, 3 al A check"
  final articulos = <int>[];
  String? grupo;

  void cerrar() {
    final g = grupo;
    if (g != null) {
      for (final a in articulos) {
        resultado[a] = g;
      }
    }
    articulos.clear();
    grupo = null;
  }

  final tokens = limpia.split(' ').where((t) => t.isNotEmpty).toList();
  for (var i = 0; i < tokens.length; i++) {
    final t = tokens[i];
    // "check" cierra la asignación: así "5 check 6 al be" no se junta en 56
    if (_cierres.contains(t)) {
      cerrar();
      continue;
    }
    final n = int.tryParse(t) ?? _numeros[t];
    if (n != null) {
      // número después de un grupo = empieza otra asignación
      if (grupo != null) cerrar();
      articulos.add(n);
    } else if (articulos.isNotEmpty && voc.containsKey(t)) {
      grupo = voc[t];
    }
  }
  cerrar();
  return resultado;
}
