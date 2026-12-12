import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'tema.dart';
import 'widget_chumino.dart';

/// Una nota de voz ya pasada a texto. Cada nota es un .txt en la carpeta Notas
/// (Android/data/cloud.huitzil.agrupa_paquetes/files/Notas); el orden y la fecha
/// de creación van en .indice.json de la misma carpeta.
class Nota {
  String archivo; // sin carpeta, con .txt
  final DateTime creada;
  String texto;
  // true = texto de Armar (sub-pestaña "Ordenamientos"); false = nota de voz
  final bool orden;
  Nota(this.archivo, this.creada, this.texto, {this.orden = false});

  String get titulo => archivo.endsWith('.txt')
      ? archivo.substring(0, archivo.length - 4)
      : archivo;
}

/// Pestaña "Notas" con dos pestañas: "Nota actual" (deck de grabación [ ↓  ● ● ● ●  O ]
/// y el texto en grande) y "Notas guardadas" (las tarjetas, de la más nueva a la más vieja).
class NotasPage extends StatefulWidget {
  final SpeechToText voz;
  final bool vozLista;
  // para que Armar suelte el micrófono antes de grabar aquí
  final VoidCallback antesDeGrabar;
  const NotasPage(
      {super.key, required this.voz, required this.vozLista, required this.antesDeGrabar});

  @override
  State<NotasPage> createState() => NotasPageState();
}

class NotasPageState extends State<NotasPage> {
  final List<Nota> _notas = [];
  Directory? _dir;
  String _idioma = 'es'; // 'es' | 'en'
  bool _grabando = false;
  // lo ya cerrado por el reconocedor + lo que va oyendo del tramo actual
  String _texto = '';
  String _parcial = '';
  double _nivel = 0;
  // rango del nivel visto (Android da ~-2..10 dB, iOS otra escala): se ajusta solo
  double _min = -2, _max = 10;
  // cada tramo de escucha lleva un número; al cerrarse un tramo lo que traía se guarda
  // y lo que llegue tarde de ese tramo ya no se toma (así no se pierde ni se repite)
  int _tramo = 0;
  // lo que ya se guardó de pedazos anteriores dentro del mismo tramo
  String _yaDelTramo = '';
  // pausas: el celular corta a los ~6 s de silencio y aquí se vuelve a escuchar;
  // solo se para sola tras 2 min sin oír palabras
  static const _silencioMax = Duration(minutes: 2);
  DateTime _ultimaPalabra = DateTime.now();
  int _fallos = 0; // reinicios seguidos que fallaron (error_client, ocupado…)

  bool get grabando => _grabando;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final prefs = await SharedPreferences.getInstance();
    _idioma = prefs.getString('notas_idioma') ?? 'es';
    final base = Platform.isAndroid
        ? await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory()
        : await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/Notas');
    await dir.create(recursive: true);
    _dir = dir;

    final indice = <String, DateTime>{};
    final ordenes = <String, bool>{};
    final fi = File('${dir.path}/.indice.json');
    if (await fi.exists()) {
      try {
        for (final e in jsonDecode(await fi.readAsString()) as List) {
          indice[e['archivo'] as String] = DateTime.parse(e['creada'] as String);
          if (e['orden'] is bool) ordenes[e['archivo'] as String] = e['orden'] as bool;
        }
      } catch (_) {}
    }
    final notas = <Nota>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.txt')) continue;
      final nombre = f.uri.pathSegments.last;
      // un .txt que no está en el índice (copiado a mano) toma la fecha del archivo
      notas.add(Nota(nombre, indice[nombre] ?? (await f.lastModified()), await f.readAsString(),
          // las de Armar guardadas antes de esta marca se reconocen por el nombre
          orden: ordenes[nombre] ?? nombre.startsWith('Armar ')));
    }
    notas.sort((a, b) => b.creada.compareTo(a.creada));
    if (!mounted) return;
    setState(() => _notas
      ..clear()
      ..addAll(notas));
  }

  Future<void> _guardarIndice() async {
    final d = _dir;
    if (d == null) return;
    await File('${d.path}/.indice.json').writeAsString(jsonEncode([
      for (final n in _notas)
        {'archivo': n.archivo, 'creada': n.creada.toIso8601String(), 'orden': n.orden}
    ]));
  }

  Future<void> _cambiarIdioma() async {
    if (_grabando) return;
    setState(() => _idioma = _idioma == 'es' ? 'en' : 'es');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('notas_idioma', _idioma);
  }

  // ---------- grabación ----------

  Future<void> _alternarGrabar() async {
    if (_grabando) {
      await detener();
      return;
    }
    widget.antesDeGrabar();
    // como el micrófono largo de Armar: pantalla prendida y sin el bip en cada tramo
    WidgetChumino.microfonoLargo(true);
    setState(() {
      _grabando = true;
      _parcial = '';
    });
    _ultimaPalabra = DateTime.now();
    _fallos = 0;
    _escucharTramo();
  }

  /// El celular corta en cada pausa larga; Inicio avisa aquí y se vuelve a escuchar.
  void tramoTerminado() {
    // llegan dos avisos por corte (notListening y done): si el siguiente tramo
    // ya arrancó, este aviso es viejo y no hay que tocar nada
    if (widget.voz.isListening) return;
    if (_grabando) {
      // el celular cortó (a veces sin mandar el resultado final): guardar lo que llevaba
      // antes de que el siguiente tramo lo tape
      _tramo++;
      _sumar(_parcial);
      _parcial = '';
      if (DateTime.now().difference(_ultimaPalabra) > _silencioMax) {
        detener();
        _avisar(_idioma == 'es'
            ? 'Se paró sola: 2 min sin oír nada'
            : 'Stopped: 2 min of silence');
      } else {
        // si el reconocedor no se soltó todavía (error_client), esperar más cada vez
        final espera = 400 * (1 + _fallos.clamp(0, 6));
        Future.delayed(Duration(milliseconds: espera), _escucharTramo);
      }
    }
    if (mounted) setState(() => _nivel = 0);
  }

  /// Error del reconocedor mientras se graba una nota: en vez de parar, se vuelve a
  /// intentar (lo normal es error_client al reanudar tras una pausa). Devuelve si lo atendió.
  bool errorDeVoz(String error) {
    if (!_grabando) return false;
    // "no oí nada" (iOS lo manda en cada pausa) no es falla: de eso se encarga la regla de 2 min
    final silencio = error.contains('no_match') || error.contains('speech_timeout');
    if (!silencio) _fallos++;
    print('CHUMINO reintento=$_fallos por $error');
    if (_fallos > 20) return false; // algo de verdad anda mal: dejar que pare y avise
    if (!widget.voz.isListening) {
      Future.delayed(Duration(milliseconds: 400 * (1 + _fallos.clamp(0, 6))), _escucharTramo);
    }
    return true;
  }

  Future<void> detener() async {
    if (!_grabando) return;
    setState(() {
      _grabando = false;
      _tramo++;
      _sumar(_parcial);
      _parcial = '';
      _nivel = 0;
    });
    await widget.voz.stop();
    // un momento en silencio para que tampoco suene el bip de cierre
    await Future.delayed(const Duration(milliseconds: 800));
    if (!_grabando) WidgetChumino.microfonoLargo(false);
  }

  /// ¿[nuevo] ya no es continuación de [antes]? (empezó otro pedazo tras una pausa)
  bool _esOtroPedazo(String antes, String nuevo) {
    final a = antes.trim().toLowerCase();
    final n = nuevo.trim().toLowerCase();
    if (a.isEmpty) return false;
    if (n.isEmpty) return true;
    // el reconocedor corrige palabras, pero no la primera: si cambia y además se acortó, es otro pedazo
    final pa = a.split(RegExp(r'\s+')).first;
    final pn = n.split(RegExp(r'\s+')).first;
    // o si de golpe se encogió mucho (corregir una palabra no quita tanto)
    return (pa != pn && n.length < a.length) || n.length + 15 < a.length;
  }

  void _sumar(String s) {
    s = s.trim();
    if (s.isNotEmpty) _texto = _texto.isEmpty ? s : '$_texto $s';
  }

  Future<void> _escucharTramo() async {
    if (!_grabando || widget.voz.isListening) return;
    final tramo = ++_tramo;
    _yaDelTramo = '';
    // si el tramo anterior no ha terminado de cerrarse (en iPhone tarda cuando no entendió
    // una palabra), el plugin rechaza abrir sin avisar y aquí se quedaba trabado: vigilar
    _vigilarArranque(tramo);
    try {
      await _listen(tramo);
    } catch (e) {
      print('CHUMINO listen falló: $e');
    }
  }

  /// A los 800 ms del intento, si el micrófono no quedó abierto, volver a intentar.
  void _vigilarArranque(int tramo) {
    Future.delayed(const Duration(milliseconds: 800), () {
      if (!_grabando || tramo != _tramo || widget.voz.isListening) return;
      _fallos++;
      print('CHUMINO no abrió el micrófono, reintento=$_fallos');
      if (_fallos > 20) {
        detener();
        _avisar(_idioma == 'es'
            ? 'El micrófono no se pudo volver a abrir'
            : 'Could not reopen the microphone');
        return;
      }
      Future.delayed(Duration(milliseconds: 400 * (1 + _fallos.clamp(0, 6))), _escucharTramo);
    });
  }

  Future<void> _listen(int tramo) async {
    await widget.voz.listen(
      listenOptions: SpeechListenOptions(
        localeId: _idioma == 'es' ? 'es_MX' : 'en_US',
        listenFor: const Duration(minutes: 5),
        // en iOS el plugin junta lo de antes y después de cada pausa en el mismo tramo:
        // conviene cortar poco, porque cada vuelta a abrir el micrófono se come palabras
        pauseFor: Duration(seconds: Platform.isIOS ? 25 : 8),
        partialResults: true,
        listenMode: ListenMode.dictation,
      ),
      onSoundLevelChange: (l) {
        if (!_grabando || !mounted) return;
        if (l < _min) _min = l;
        if (l > _max) _max = l;
        setState(() => _nivel = ((l - _min) / (_max - _min)).clamp(0.0, 1.0));
      },
      onResult: (r) {
        // lo que llega después de ↓ o de parar ya se tomó como parcial
        if (!_grabando || !mounted || tramo != _tramo) return;
        setState(() {
          final nuevo = r.recognizedWords.trim();
          if (nuevo.isNotEmpty) {
            _ultimaPalabra = DateTime.now();
            _fallos = 0;
          }
          // diagnóstico (adb logcat | grep CHUMINO): qué manda el reconocedor
          print('CHUMINO tramo=$tramo final=${r.finalResult} "$nuevo"');
          if (r.finalResult) {
            // hay celulares que en el final repiten todo el tramo: quitar lo ya guardado
            var resto = nuevo;
            final ya = _yaDelTramo.trim();
            if (ya.isNotEmpty && resto.toLowerCase().startsWith(ya.toLowerCase())) {
              resto = resto.substring(ya.length);
            }
            _sumar(resto.trim().isEmpty && _parcial.trim().isNotEmpty ? _parcial : resto);
            _parcial = '';
            _yaDelTramo = '';
          } else {
            // tras una pausa el celular empieza otro pedazo en el mismo tramo y el texto
            // provisional vuelve a empezar de cero: guardar el pedazo anterior antes de taparlo
            // (solo Android: en iOS el texto ya viene completo y esta regla lo duplicaba)
            if (!Platform.isIOS && _esOtroPedazo(_parcial, nuevo)) {
              _sumar(_parcial);
              _yaDelTramo = '$_yaDelTramo ${_parcial.trim()}';
            }
            _parcial = nuevo;
          }
        });
      },
    );
  }

  /// Armar guarda aquí el texto dictado tal cual, como nota "<prefijo> YYMMDDHHMM".
  Future<void> guardarTexto(String prefijo, String texto) async {
    final d = _dir;
    if (d == null || texto.trim().isEmpty) return;
    final ahora = DateTime.now();
    String d2(int n) => n.toString().padLeft(2, '0');
    final archivo = _libre('$prefijo ${d2(ahora.year % 100)}${d2(ahora.month)}${d2(ahora.day)}'
        '${d2(ahora.hour)}${d2(ahora.minute)}');
    await File('${d.path}/$archivo').writeAsString(texto.trim());
    if (!mounted) return;
    setState(() => _notas.insert(0, Nota(archivo, ahora, texto.trim(), orden: true)));
    await _guardarIndice();
  }

  /// ↓ : lo grabado pasa a una nota nueva "Grabación YYMMDDHHMM".
  Future<void> _aNota() async {
    await detener();
    final texto = _texto.trim();
    if (texto.isEmpty) {
      _avisar(_idioma == 'es' ? 'No hay nada grabado' : 'Nothing recorded yet');
      return;
    }
    final ahora = DateTime.now();
    String d2(int n) => n.toString().padLeft(2, '0');
    final sello = '${d2(ahora.year % 100)}${d2(ahora.month)}${d2(ahora.day)}'
        '${d2(ahora.hour)}${d2(ahora.minute)}';
    final archivo = _libre('${_idioma == 'es' ? 'Grabación' : 'Recording'} $sello');
    await File('${_dir!.path}/$archivo').writeAsString(texto);
    setState(() {
      _notas.insert(0, Nota(archivo, ahora, texto));
      _texto = '';
    });
    await _guardarIndice();
    _avisar(_idioma == 'es' ? 'Guardada en Notas guardadas' : 'Saved in Saved notes');
  }

  // ---------- notas ----------

  /// Nombre de archivo válido y que no choque con otra nota.
  String _libre(String titulo, {Nota? salvo}) {
    var base = titulo.trim().replaceAll(RegExp(r'[\\/:*?"<>|\n\r]'), '-');
    if (base.isEmpty) base = 'Nota';
    bool ocupado(String a) => _notas.any((n) => n != salvo && n.archivo == a);
    var archivo = '$base.txt';
    for (var i = 2; ocupado(archivo); i++) {
      archivo = '$base ($i).txt';
    }
    return archivo;
  }

  Future<void> _renombrar(Nota n) async {
    final ctrl = TextEditingController(text: n.titulo);
    final nuevo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_idioma == 'es' ? 'Renombrar nota' : 'Rename note'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(_idioma == 'es' ? 'Cancelar' : 'Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: Text(_idioma == 'es' ? 'Guardar' : 'Save')),
        ],
      ),
    );
    if (nuevo == null || nuevo.trim().isEmpty || nuevo.trim() == n.titulo) return;
    final archivo = _libre(nuevo, salvo: n);
    await File('${_dir!.path}/${n.archivo}').rename('${_dir!.path}/$archivo');
    setState(() => n.archivo = archivo);
    await _guardarIndice();
  }

  Future<void> _editar(Nota n) async {
    final ctrl = TextEditingController(text: n.texto);
    final guardar = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          appBar: AppBar(
            title: Text(n.titulo, overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(
                tooltip: _idioma == 'es' ? 'Copiar' : 'Copy',
                icon: const Icon(Icons.copy),
                onPressed: () => Clipboard.setData(ClipboardData(text: ctrl.text)),
              ),
              IconButton(
                tooltip: _idioma == 'es' ? 'Guardar' : 'Save',
                icon: const Icon(Icons.check),
                onPressed: () => Navigator.pop(ctx, true),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: ctrl,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(fontSize: 18),
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ),
        ),
      ),
    );
    if (guardar != true || ctrl.text == n.texto) return;
    await File('${_dir!.path}/${n.archivo}').writeAsString(ctrl.text);
    setState(() => n.texto = ctrl.text);
  }

  Future<void> _borrar(Nota n) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_idioma == 'es' ? '¿Borrar "${n.titulo}"?' : 'Delete "${n.titulo}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_idioma == 'es' ? 'Sí, borrar' : 'Yes, delete')),
        ],
      ),
    );
    if (ok != true) return;
    await File('${_dir!.path}/${n.archivo}').delete();
    setState(() => _notas.remove(n));
    await _guardarIndice();
  }

  void _avisar(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------- pantalla ----------

  @override
  Widget build(BuildContext context) {
    final es = _idioma == 'es';
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          TabBar(
            labelColor: Tema.tinta,
            unselectedLabelColor: Colors.black45,
            indicatorColor: Tema.amarillo,
            indicatorWeight: 3,
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            tabs: [
              Tab(text: es ? 'Nota actual' : 'Current note'),
              Tab(text: '${es ? 'Notas guardadas' : 'Saved notes'} (${_notas.length})'),
            ],
          ),
          Expanded(
            child: TabBarView(children: [_actual(es), _guardadas(es)]),
          ),
        ],
      ),
    );
  }

  /// Pestaña "Nota actual": el deck arriba y abajo, en grande, lo que se va anotando.
  /// El texto se recorre solo: lo último dicho queda siempre a la vista.
  Widget _actual(bool es) {
    final hayTexto = _texto.trim().isNotEmpty || _parcial.trim().isNotEmpty;
    return Column(
      children: [
        _deck(es),
        Expanded(
          child: Card(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: !hayTexto
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                          _grabando
                              ? (es ? 'Te escucho…' : 'Listening…')
                              : (es
                                  ? 'Aprieta O para grabar tu idea\ny ↓ para guardarla en Notas guardadas.'
                                  : 'Press O to record your idea\nand ↓ to save it in Saved notes.'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.black54)),
                    ))
                : SingleChildScrollView(
                    reverse: true, // pegado al final: lo último anotado siempre se ve
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: _texto.trim()),
                          if (_parcial.trim().isNotEmpty)
                            TextSpan(
                                text: '${_texto.trim().isEmpty ? '' : ' '}${_parcial.trim()}',
                                // lo que todavía está oyendo, en gris hasta que se cierra
                                style: const TextStyle(color: Colors.black45)),
                        ]),
                        style: const TextStyle(fontSize: 20, height: 1.4, color: Tema.tinta),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  /// Pestaña "Notas guardadas": dos sub-pestañas, "Notas de voz" (abre primero) y
  /// "Ordenamientos" (lo dictado en Armar); de la más nueva a la más vieja.
  Widget _guardadas(bool es) {
    final voz = _notas.where((n) => !n.orden).toList();
    final ordenes = _notas.where((n) => n.orden).toList();
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          TabBar(
            labelColor: Tema.tinta,
            unselectedLabelColor: Colors.black45,
            indicatorColor: Tema.amarillo,
            indicatorSize: TabBarIndicatorSize.label,
            labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            unselectedLabelStyle: const TextStyle(fontSize: 13),
            tabs: [
              Tab(height: 36, text: '${es ? 'Notas de voz' : 'Voice notes'} (${voz.length})'),
              Tab(height: 36, text: '${es ? 'Ordenamientos' : 'Sortings'} (${ordenes.length})'),
            ],
          ),
          Expanded(
            child: TabBarView(children: [
              _listaNotas(voz, es ? 'Todavía no hay notas de voz.' : 'No voice notes yet.', es),
              _listaNotas(ordenes,
                  es ? 'Todavía no hay ordenamientos.' : 'No sortings yet.', es),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _listaNotas(List<Nota> notas, String vacio, bool es) {
    if (notas.isEmpty) {
      return Center(child: Text(vacio, style: const TextStyle(color: Colors.black54)));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: notas.length,
      itemBuilder: (_, i) => _tarjeta(notas[i], es),
    );
  }

  Widget _deck(bool es) {
    final enVivo = [_texto, _parcial].where((s) => s.trim().isNotEmpty).join(' ');
    const colores = [Tema.azul, Tema.verde, Tema.pico, Tema.rojo];
    return Card(
      margin: const EdgeInsets.all(12),
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _grabando ? (es ? '● Grabando…' : '● Recording…') : (es ? 'Notas de voz' : 'Voice notes'),
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: _grabando ? Tema.rojo : Tema.tinta),
                  ),
                ),
                // idioma del dictado
                OutlinedButton(
                  onPressed: _grabando ? null : _cambiarIdioma,
                  style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                  child: Text(es ? 'ES' : 'EN',
                      style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                // ↓ : pasar lo grabado a una nota
                IconButton.filledTonal(
                  iconSize: 34,
                  tooltip: es ? 'Pasar a nota' : 'Save as note',
                  onPressed: (enVivo.isEmpty && !_grabando) ? null : _aNota,
                  icon: const Icon(Icons.arrow_downward),
                ),
                const Spacer(),
                // medidores de izquierda a derecha según el volumen
                for (var i = 0; i < 4; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _grabando && _nivel > i / 4 ? colores[i] : Colors.transparent,
                        border: Border.all(
                            color: _grabando ? colores[i] : Colors.black26, width: 3),
                      ),
                    ),
                  ),
                const Spacer(),
                // borrar lo grabado sin pasarlo a nota (si sigue grabando, empieza de cero)
                IconButton(
                  iconSize: 30,
                  tooltip: es ? 'Empezar de nuevo' : 'Start over',
                  onPressed: enVivo.isEmpty
                      ? null
                      : () => setState(() {
                            _texto = '';
                            _parcial = '';
                          }),
                  icon: const Icon(Icons.restart_alt),
                ),
                const SizedBox(width: 4),
                // O : grabar / parar
                SizedBox(
                  width: 64,
                  height: 64,
                  child: FloatingActionButton(
                    heroTag: null,
                    shape: const CircleBorder(),
                    backgroundColor: _grabando ? Tema.rojo : Tema.tinta,
                    foregroundColor: _grabando ? Colors.white : Tema.amarillo,
                    tooltip: _grabando ? (es ? 'Parar' : 'Stop') : (es ? 'Grabar' : 'Record'),
                    onPressed: widget.vozLista ? _alternarGrabar : null,
                    child: Icon(_grabando ? Icons.stop : Icons.fiber_manual_record, size: 36),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tarjeta(Nota n, bool es) {
    final c = n.creada;
    String d2(int x) => x.toString().padLeft(2, '0');
    final fecha = '${d2(c.day)}/${d2(c.month)}/${c.year} ${d2(c.hour)}:${d2(c.minute)}';
    return Card(
      child: InkWell(
        onTap: () => _editar(n),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    // tocar el título = renombrar
                    child: GestureDetector(
                      onTap: () => _renombrar(n),
                      child: Text(n.titulo,
                          style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              decoration: TextDecoration.underline,
                              decorationStyle: TextDecorationStyle.dotted)),
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'copiar') {
                        Clipboard.setData(ClipboardData(text: n.texto));
                        _avisar(es ? 'Copiada' : 'Copied');
                      } else if (v == 'renombrar') {
                        _renombrar(n);
                      } else if (v == 'borrar') {
                        _borrar(n);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'renombrar', child: Text(es ? 'Renombrar' : 'Rename')),
                      PopupMenuItem(value: 'copiar', child: Text(es ? 'Copiar texto' : 'Copy text')),
                      PopupMenuItem(value: 'borrar', child: Text(es ? 'Borrar' : 'Delete')),
                    ],
                  ),
                ],
              ),
              Text(fecha, style: const TextStyle(color: Colors.grey, fontSize: 12)),
              const SizedBox(height: 6),
              Text(n.texto, maxLines: 4, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}
