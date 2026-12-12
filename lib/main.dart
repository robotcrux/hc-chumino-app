import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'almacen.dart';
import 'carga_screen.dart';
import 'chumino_page.dart';
import 'config_page.dart';
import 'interprete.dart';
import 'notas_page.dart';
import 'tema.dart';
import 'widget_chumino.dart';

void main() {
  final almacen = Almacen();
  // Primero la pantalla amarilla de "CARGANDO"; al terminar se cambia por la app
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    home: CargaScreen(
      cargar: almacen.cargar,
      alTerminar: () => runApp(ChuminoApp(almacen: almacen)),
    ),
  ));
}

class ChuminoApp extends StatelessWidget {
  final Almacen almacen;
  const ChuminoApp({super.key, required this.almacen});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chumino',
      debugShowCheckedModeBanner: false,
      theme: Tema.claro,
      home: Inicio(almacen: almacen),
    );
  }
}

class Inicio extends StatefulWidget {
  final Almacen almacen;
  const Inicio({super.key, required this.almacen});

  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> with WidgetsBindingObserver {
  late final _almacen = widget.almacen;
  final _voz = SpeechToText();
  final _texto = TextEditingController();
  int _pestana = 0;
  bool _vozLista = false;
  // modo continuo: el celular corta en cada pausa y aquí se vuelve a poner a escuchar
  bool _continuo = false;
  // Armar graba todo de corrido en la caja de texto (● / ■) y el botón Chumino lo reparte
  String _dictado = ''; // lo ya cerrado por el reconocedor; la caja muestra esto + lo provisional
  // como Notas: iOS marca todo error como permanente (hasta "no oí nada" en una pausa);
  // en vez de apagar se reintenta, y solo se para tras 20 fallos o 2 min sin palabras
  static const _silencioMaxArmar = Duration(minutes: 2);
  DateTime _ultimaPalabraArmar = DateTime.now();
  int _fallosArmar = 0;
  int _tramoArmar = 0; // para ignorar resultados de un tramo que ya se cerró
  bool _reaperturaPendiente = false;
  // lo provisional del tramo: si el celular corta sin resultado final, se aplica esto
  String _parcialArmar = '';
  // lo ya aplicado dentro del tramo (pedazos antes de una pausa), para no repetirlo en el final
  String _yaDelTramoArmar = '';
  // lo último que se entendió, lo más nuevo arriba: "1 → D (antes A)"
  final List<({String texto, bool cambio})> _historial = [];
  final _notas = GlobalKey<NotasPageState>();
  // equivocación en Armar: destello rojo en la pantalla + tu-tú (si el sonido está prendido)
  bool _destello = false;
  bool _sonidoError = true;

  @override
  void initState() {
    super.initState();
    _almacen.addListener(() => setState(() {}));
    WidgetsBinding.instance.addObserver(this);
    _iniciarVoz();
    WidgetChumino.actualizar();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _sonidoError = p.getBool('sonido_error') ?? true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    // en el widget pudieron cambiar grupos, artículos o el armado
    if (estado == AppLifecycleState.resumed) _almacen.recargar();
    // fuera de la app Android deja de escuchar: se apaga y se regresa el sonido.
    // En iOS sigue grabando con la pantalla bloqueada (UIBackgroundModes audio).
    if (estado == AppLifecycleState.paused && _continuo && !Platform.isIOS) {
      _pararContinuo();
    }
  }

  Future<void> _pararContinuo() async {
    // lo provisional se queda en la caja; lo que llegue tarde de este tramo ya no cuenta
    _tramoArmar++;
    _anotar(_parcialArmar);
    _parcialArmar = '';
    _yaDelTramoArmar = '';
    setState(() => _continuo = false);
    await _voz.stop();
    // un momento más en silencio para que tampoco suene el bip de cierre
    await Future.delayed(const Duration(milliseconds: 800));
    if (!_continuo) WidgetChumino.microfonoLargo(false);
  }

  Future<void> _iniciarVoz() async {
    final ok = await _voz.initialize(
      onStatus: (s) {
        print('CHUMINO estado=$s');
        if (s == 'done' || s == 'notListening') {
          if (_continuo) {
            _tramoArmarTerminado();
          } else {
            _notas.currentState?.tramoTerminado();
          }
          setState(() {});
        }
      },
      onError: (e) {
        print('CHUMINO error=${e.errorMsg} permanente=${e.permanent}');
        // grabando nota: las pausas provocan error_client al reanudar; Notas reintenta
        if (!_continuo && (_notas.currentState?.errorDeVoz(e.errorMsg) ?? false)) return;
        if (_continuo && _errorDeVozArmar(e.errorMsg)) return;
        if (e.permanent || _continuo) {
          setState(() => _continuo = false);
          WidgetChumino.microfonoLargo(false);
          _notas.currentState?.detener();
          _avisar('Error de voz: ${e.errorMsg}');
        }
      },
    );
    setState(() => _vozLista = ok);
  }

  Future<void> _alternarVoz() async {
    if (_continuo) {
      await _pararContinuo();
      return;
    }
    // si Notas está grabando, suelta el micrófono
    await _notas.currentState?.detener();
    // se sigue sobre lo que ya hay en la caja (se puede grabar en varias tandas)
    _dictado = _texto.text.trim();
    setState(() => _continuo = true);
    _ultimaPalabraArmar = DateTime.now();
    _fallosArmar = 0;
    _parcialArmar = '';
    _yaDelTramoArmar = '';
    await WidgetChumino.microfonoLargo(true);
    _escucharTramo();
  }

  /// Vuelve a abrir el micrófono de Armar una sola vez aunque lleguen varios avisos
  /// (notListening + done + error); espera más cada vez que falla seguido.
  void _reabrirArmar() {
    if (_reaperturaPendiente) return;
    _reaperturaPendiente = true;
    final espera = _fallosArmar == 0 ? 80 : 400 * (1 + _fallosArmar.clamp(0, 6));
    Future.delayed(Duration(milliseconds: espera), () {
      _reaperturaPendiente = false;
      _escucharTramo();
    });
  }

  /// El celular cerró el tramo (pausa larga): aplicar lo que se oyó aunque no haya
  /// llegado el resultado final, y volver a escuchar salvo 2 min de silencio.
  void _tramoArmarTerminado() {
    if (_voz.isListening) return; // aviso viejo: el siguiente tramo ya arrancó
    _tramoArmar++;
    final pendiente = _parcialArmar.trim();
    _parcialArmar = '';
    _yaDelTramoArmar = '';
    if (pendiente.isNotEmpty) _anotar(pendiente);
    if (DateTime.now().difference(_ultimaPalabraArmar) > _silencioMaxArmar) {
      _pararContinuo();
      _avisar('Se paró solo: 2 min sin oír nada');
      return;
    }
    _reabrirArmar();
  }

  /// Error del reconocedor en Armar: reintentar en vez de apagar. Devuelve si lo atendió.
  bool _errorDeVozArmar(String error) {
    // "no oí nada" en una pausa no es falla: de eso se encarga la regla de los 2 min
    final silencio = error.contains('no_match') || error.contains('speech_timeout');
    if (!silencio) _fallosArmar++;
    print('CHUMINO armar reintento=$_fallosArmar por $error');
    if (_fallosArmar > 20) return false; // algo de verdad anda mal: parar y avisar
    _tramoArmarTerminado();
    return true;
  }

  /// Tras una pausa el celular empieza otro pedazo dentro del mismo tramo y lo
  /// provisional vuelve a empezar (misma regla que Notas).
  bool _esOtroPedazo(String antes, String nuevo) {
    final a = antes.trim().toLowerCase();
    final n = nuevo.trim().toLowerCase();
    if (a.isEmpty) return false;
    if (n.isEmpty) return true;
    final pa = a.split(RegExp(r'\s+')).first;
    final pn = n.split(RegExp(r'\s+')).first;
    return (pa != pn && n.length < a.length) || n.length + 15 < a.length;
  }

  Future<void> _escucharTramo() async {
    if (!_continuo || _voz.isListening) return;
    final tramo = _tramoArmar;
    // si el tramo anterior no ha terminado de cerrarse (en iPhone tarda cuando no entendió
    // una palabra), el plugin rechaza abrir sin avisar y Armar se quedaba trabado: vigilar
    Future.delayed(const Duration(milliseconds: 800), () {
      if (!_continuo || tramo != _tramoArmar || _voz.isListening || _reaperturaPendiente) return;
      _fallosArmar++;
      print('CHUMINO armar no abrió el micrófono, reintento=$_fallosArmar');
      if (_fallosArmar > 20) {
        _pararContinuo();
        _avisar('El micrófono no se pudo volver a abrir');
        return;
      }
      _reabrirArmar();
    });
    try {
      await _escucharArmar(tramo);
    } catch (e) {
      print('CHUMINO armar listen falló: $e');
    }
  }

  Future<void> _escucharArmar(int tramo) async {
    await _voz.listen(
      listenOptions: SpeechListenOptions(
        localeId: 'es_MX',
        listenFor: const Duration(minutes: 5),
        // en iOS el plugin junta lo de antes y después de cada pausa: cortar poco
        pauseFor: Duration(seconds: Platform.isIOS ? 25 : 8),
        partialResults: true,
        listenMode: ListenMode.dictation,
      ),
      onResult: (r) {
        if (!_continuo || tramo != _tramoArmar) return; // ya se aplicó como parcial
        final nuevo = r.recognizedWords.trim();
        if (nuevo.isNotEmpty) {
          _ultimaPalabraArmar = DateTime.now();
          _fallosArmar = 0;
        }
        if (!r.finalResult) _mostrarDictado(nuevo);
        if (r.finalResult) {
          // hay celulares que en el final repiten el tramo entero: quitar lo ya aplicado
          var resto = nuevo;
          final ya = _yaDelTramoArmar.trim();
          if (ya.isNotEmpty && resto.toLowerCase().startsWith(ya.toLowerCase())) {
            resto = resto.substring(ya.length).trim();
          }
          if (resto.isEmpty) resto = _parcialArmar.trim();
          _parcialArmar = '';
          _yaDelTramoArmar = '';
          _tramoArmar++; // lo que llegue después de este tramo ya no cuenta
          if (resto.isNotEmpty) _anotar(resto);
        } else {
          // solo Android: en iOS el plugin ya junta los pedazos y esto aplicaba doble
          if (!Platform.isIOS && _esOtroPedazo(_parcialArmar, nuevo)) {
            _anotar(_parcialArmar.trim());
            _yaDelTramoArmar = '$_yaDelTramoArmar ${_parcialArmar.trim()}';
          }
          _parcialArmar = nuevo;
        }
      },
    );
  }

  /// Lo grabado o escrito pasa a la caja de texto (todavía no se reparte).
  void _anotar(String x) {
    x = x.trim();
    if (x.isEmpty) return;
    _dictado = _dictado.isEmpty ? x : '$_dictado $x';
    _mostrarDictado('');
  }

  void _mostrarDictado(String provisional) {
    final t = [_dictado, provisional.trim()].where((e) => e.isNotEmpty).join(' ');
    _texto.value = TextEditingValue(
        text: t, selection: TextSelection.collapsed(offset: t.length));
  }

  /// Botón Chumino: lee todo lo de la caja y lo reparte de una vez. Si hubo un error
  /// el texto se queda para corregirlo; si no, se limpia.
  Future<void> _repartir() async {
    if (_continuo) await _pararContinuo();
    final t = _texto.text.trim();
    if (t.isEmpty) {
      _avisar('No hay nada que repartir: graba ● o escribe');
      return;
    }
    // el texto tal cual (sin reglas) queda en Notas guardadas para revisarlo después
    _notas.currentState?.guardarTexto('Armar', t);
    if (_aplicar(t)) {
      _texto.clear();
      _dictado = '';
    }
  }

  /// ✕ de la caja: borra todo lo transcrito; no toca los grupos ya repartidos.
  Future<void> _borrarTexto() async {
    if (_continuo) await _pararContinuo();
    _texto.clear();
    _dictado = '';
    setState(() {});
  }

  /// Devuelve si todo se entendió.
  bool _aplicar(String frase) {
    final todos = interpretar(frase, _almacen.grupos);
    // sin tope de artículos (crece con lo dictado); solo el 0 o algo absurdo no existe
    final fuera = todos.keys.where((a) => a < 1 || a > 999).toList();
    final validos = Map.of(todos)..removeWhere((a, _) => fuera.contains(a));
    if (validos.isNotEmpty) {
      final antes = Map.of(_almacen.armado);
      setState(() {
        for (final e in validos.entries) {
          final previo = antes[e.key];
          final cambio = previo != null && previo != e.value;
          _historial.insert(0, (
            texto: '${e.key} → ${e.value}${cambio ? '  (antes $previo)' : ''}',
            cambio: cambio,
          ));
        }
        if (_historial.length > 30) _historial.removeRange(30, _historial.length);
      });
      _almacen.asignar(validos);
    }
    if (todos.isEmpty || fuera.isNotEmpty) _senalarError();
    if (todos.isEmpty) {
      _avisar('No entendí: "$frase"');
    } else {
      final ok = validos.entries.map((e) => '${e.key}-${e.value}').join('  ');
      final mal = fuera.isEmpty
          ? ''
          : '\nNo existen: ${fuera.join(', ')}';
      _avisar('$ok$mal');
    }
    return !(todos.isEmpty || fuera.isNotEmpty);
  }

  /// Destello rojo + tu-tú: para darse cuenta de la equivocación sin ver el texto.
  void _senalarError() {
    if (_sonidoError) WidgetChumino.tutu();
    HapticFeedback.heavyImpact();
    setState(() => _destello = true);
    Future.delayed(const Duration(milliseconds: 450), () {
      if (mounted) setState(() => _destello = false);
    });
  }

  Future<void> _alternarSonido() async {
    setState(() => _sonidoError = !_sonidoError);
    (await SharedPreferences.getInstance()).setBool('sonido_error', _sonidoError);
    _avisar(_sonidoError ? 'Sonido de error prendido' : 'Sonido de error apagado');
  }

  void _avisar(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  void _confirmar(String titulo, String boton, VoidCallback accion) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('No')),
          FilledButton(
            onPressed: () {
              accion();
              Navigator.pop(ctx);
            },
            child: Text(boton),
          ),
        ],
      ),
    );
  }

  void _random() {
    if (_almacen.armado.isEmpty) {
      _almacen.aleatorio();
    } else {
      _confirmar('¿Reemplazar el armado con uno al azar?', 'Sí', _almacen.aleatorio);
    }
  }

  @override
  Widget build(BuildContext context) {
    final armar = _pestana == 1;
    return Scaffold(
      appBar: AppBar(
        title: Text(const ['Chumino', 'Armar', 'Ordena', 'Notas'][_pestana]),
        actions: [
          if (armar) ...[
            IconButton(
              tooltip: _sonidoError ? 'Apagar sonido de error' : 'Prender sonido de error',
              icon: Icon(_sonidoError ? Icons.volume_up : Icons.volume_off),
              onPressed: _alternarSonido,
            ),
            IconButton(
              tooltip: 'Limpiar',
              icon: const Icon(Icons.delete_sweep),
              onPressed: _almacen.armado.isEmpty
                  ? null
                  : () => _confirmar('¿Borrar todo el armado?', 'Sí, borrar',
                      () {
                        _almacen.limpiar();
                        setState(_historial.clear);
                      }),
            ),
            IconButton(
              tooltip: 'Random',
              icon: const Icon(Icons.shuffle),
              onPressed: _random,
            ),
          ],
          IconButton(
            tooltip: 'Configuración',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ConfigPage(almacen: _almacen)),
            ),
          ),
        ],
      ),
      body: Stack(children: [
        IndexedStack(
        index: _pestana,
        children: [
          const ChuminoPage(),
          _vistaArmar(),
          _vistaOrdena(),
          NotasPage(
            key: _notas,
            voz: _voz,
            vozLista: _vozLista,
            antesDeGrabar: () {
              if (!_continuo) return;
              setState(() => _continuo = false);
              _voz.stop();
              WidgetChumino.microfonoLargo(false);
            },
          ),
        ],
      ),
        // destello rojo de equivocación (no estorba a los toques)
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _destello ? 0.55 : 0,
              duration: Duration(milliseconds: _destello ? 60 : 380),
              child: const ColoredBox(color: Colors.red),
            ),
          ),
        ),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _pestana,
        onDestinationSelected: (i) => setState(() => _pestana = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.egg), label: 'Chumino'),
          NavigationDestination(icon: Icon(Icons.mic), label: 'Armar'),
          NavigationDestination(icon: Icon(Icons.list), label: 'Ordena'),
          NavigationDestination(icon: Icon(Icons.menu_book), label: 'Notas'),
        ],
      ),
    );
  }

  Widget _vistaArmar() {
    return Column(
      children: [
        _deckSinAsignar(),
        Expanded(
          child: GridView.count(
            crossAxisCount: 2,
            padding: const EdgeInsets.all(8),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 0.85,
            children: [for (final g in _almacen.grupos) _tarjetaGrupo(g)],
          ),
        ),
        if (_almacen.armado.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text('Aprieta ●, dicta todo y aprieta ■.\nLuego Chumino lo reparte: "1 al A check, 2 al D check"',
                textAlign: TextAlign.center),
          ),
        if (_historial.isNotEmpty) _vistaHistorial(),
        // caja con lo grabado (se puede corregir a mano) + ● grabar / ■ parar + Chumino
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _texto,
                  readOnly: _continuo,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    hintText: _continuo ? 'Escuchando…' : 'Graba ● o escribe: 1 a, 2 d, 5 c',
                    isDense: true,
                    border: const OutlineInputBorder(),
                    // ✕ borra todo lo transcrito (si está grabando, primero para)
                    suffixIcon: IconButton(
                      tooltip: 'Borrar texto',
                      icon: const Icon(Icons.clear),
                      onPressed: _borrarTexto,
                    ),
                  ),
                  onSubmitted: (_) => _repartir(),
                ),
              ),
              const SizedBox(width: 10),
              _botonArmar(
                etiqueta: _continuo ? 'Parar' : 'Grabar',
                icono: _continuo ? Icons.stop : Icons.fiber_manual_record,
                fondo: _continuo ? Tema.rojo : null,
                color: _continuo ? Colors.white : Tema.rojo,
                accion: _vozLista ? _alternarVoz : null,
              ),
              const SizedBox(width: 8),
              _botonArmar(
                etiqueta: 'Chumino',
                icono: Icons.egg,
                accion: _repartir,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _botonArmar({
    required String etiqueta,
    required IconData icono,
    Color? fondo,
    Color? color,
    VoidCallback? accion,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 60,
          height: 60,
          child: FloatingActionButton(
            heroTag: null,
            backgroundColor: fondo,
            foregroundColor: color,
            onPressed: accion,
            child: Icon(icono, size: 34),
          ),
        ),
        const SizedBox(height: 2),
        Text(etiqueta, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  /// Últimas asignaciones entendidas; las correcciones salen resaltadas.
  Widget _vistaHistorial() {
    return Container(
      height: 74,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.black12),
      ),
      child: ListView.builder(
        padding: EdgeInsets.zero,
        itemCount: _historial.length,
        itemBuilder: (_, i) {
          final h = _historial[i];
          return Text(
            h.texto,
            style: TextStyle(
              fontSize: i == 0 ? 20 : 15,
              fontWeight: i == 0 || h.cambio ? FontWeight.bold : FontWeight.normal,
              color: h.cambio ? Tema.pico : (i == 0 ? Tema.tinta : Colors.black54),
            ),
          );
        },
      ),
    );
  }

  Widget _vistaOrdena() {
    final lista = _almacen.ordenados;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text('${lista.length} artículos por ordenar',
              style: const TextStyle(color: Colors.grey)),
        ),
        Expanded(
          child: lista.isEmpty
              ? const Center(
                  child: Text('Todavía no hay artículos armados.\nDíctalos en Armar.',
                      textAlign: TextAlign.center))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: lista.length,
                  itemBuilder: (_, i) {
                    final a = lista[i];
                    final g = _almacen.armado[a]!;
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: _almacen.color(g),
                          child: Text(g.substring(0, 1),
                              style: const TextStyle(color: Colors.white)),
                        ),
                        title: Text('$a - $g',
                            style: const TextStyle(
                                fontSize: 24, fontWeight: FontWeight.bold)),
                        trailing: FilledButton(
                          onPressed: () => _almacen.listo(a),
                          child: const Text('Listo'),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Asignación a mano (arrastrando un paquete a un grupo), con su renglón en el historial.
  void _mover(int a, String g) {
    final previo = _almacen.armado[a];
    if (previo == g) return;
    setState(() {
      _historial.insert(0, (
        texto: '$a → $g${previo != null ? '  (antes $previo)' : ''}  ✋',
        cambio: previo != null,
      ));
      if (_historial.length > 30) _historial.removeRange(30, _historial.length);
    });
    _almacen.asignar({a: g});
  }

  /// Un paquete que se arrastra: mantener presionado y llevarlo a otro grupo o al deck.
  Widget _paquete(int a, Color? color) {
    final chip = Chip(
      label: Text('$a',
          style: TextStyle(fontSize: 18, color: color == null ? null : Colors.white)),
      backgroundColor: color,
    );
    return LongPressDraggable<int>(
      data: a,
      delay: const Duration(milliseconds: 250),
      hapticFeedbackOnStart: true,
      feedback: Material(color: Colors.transparent, child: Transform.scale(scale: 1.3, child: chip)),
      childWhenDragging: Opacity(opacity: 0.3, child: chip),
      child: chip,
    );
  }

  /// Deck de arriba: los números que faltan (del 1 al más alto dictado) y no están en
  /// ningún grupo. También recibe paquetes para sacarlos de su grupo.
  Widget _deckSinAsignar() {
    final faltan = _almacen.sinAsignar;
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) => _almacen.armado.containsKey(d.data),
      onAcceptWithDetails: (d) => _almacen.quitar(d.data),
      builder: (context, candidatos, _) {
        if (faltan.isEmpty && candidatos.isEmpty) return const SizedBox.shrink();
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Tema.rojo.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: Tema.rojo, width: candidatos.isEmpty ? 1 : 3),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Sin asignar (${faltan.length}) — arrástralos a su grupo',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 96),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [for (final a in faltan) _paquete(a, Tema.rojo)],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tarjetaGrupo(String g) {
    final articulos = _almacen.articulosDe(g);
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) => _almacen.armado[d.data] != g,
      onAcceptWithDetails: (d) => _mover(d.data, g),
      builder: (context, candidatos, _) => Card(
      clipBehavior: Clip.antiAlias,
      shape: candidatos.isEmpty
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: _almacen.color(g), width: 4)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: _almacen.color(g),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              '$g  (${articulos.length})',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(6),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final a in articulos) _paquete(a, null),
                ],
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
