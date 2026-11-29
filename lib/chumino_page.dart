import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'frases.dart';
import 'tema.dart';

/// Una categoría de la bola: su ícono y qué puede salir.
class _Categoria {
  final IconData? icono;
  final String? emoji;
  final List<String> opciones;
  const _Categoria(this.opciones, {this.icono, this.emoji});
}

const _moneda = 0;
const _siNo = 1;
const _ppt = 5;
const _categorias = [
  _Categoria(['ÁGUILA', 'SOL'], icono: Icons.monetization_on),
  _Categoria(['SÍ', 'NO'], icono: Icons.thumbs_up_down),
  _Categoria(frasesSabias, icono: Icons.lightbulb),
  _Categoria(frasesBurrito, emoji: '🫏'),
  _Categoria(citasBiblicas, icono: Icons.menu_book),
  _Categoria(['PIEDRA', 'PAPEL', 'TIJERA'], emoji: '✊'),
];

const _manos = {'PIEDRA': '✊', 'PAPEL': '✋', 'TIJERA': '✌️'};

/// Ms entre cambios del barajeo: cada vez más lento, como rodillos que frenan.
/// Son los mismos tiempos con que se generó assets/sonidos/tirar.wav.
const _pasos = [45, 45, 50, 55, 60, 70, 80, 95, 115, 140];

/// Pestaña Chumino: dado o bola. Los botones de los lados se giran como perilla
/// (dado: hasta qué número llega; bola: la categoría, o la bola = cualquiera) y
/// se tira con el del centro.
class ChuminoPage extends StatefulWidget {
  const ChuminoPage({super.key});

  @override
  State<ChuminoPage> createState() => _ChuminoPageState();
}

class _ChuminoPageState extends State<ChuminoPage> {
  static const _minDado = 2;
  static const _maxDado = 100;

  final _azar = Random();
  final _sonido = AudioPlayer();
  SharedPreferences? _prefs;
  bool _dado = true;
  int _caras = 12;
  // -1 = la bola sin girar: sale cualquier cosa de cualquier categoría
  int _cat = -1;
  // de qué categoría salió el resultado (con la bola puede ser cualquiera)
  int _catResultado = -1;
  String? _resultado;
  bool _tirando = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => setState(() {
          _prefs = p;
          _caras = p.getInt('dado_caras') ?? _caras;
        }));
    // que no pause la música que esté sonando
    _sonido.setAudioContext(
        AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build());
    _sonido.setSource(AssetSource('sonidos/tirar.wav'));
  }

  void _elegir(bool dado) {
    if (_tirando || dado == _dado) return;
    setState(() {
      _dado = dado;
      _resultado = null;
    });
  }

  // Girar el dado: sube o baja hasta qué número llega
  void _girarDado(int d) {
    if (_tirando) return;
    final n = (_caras + d).clamp(_minDado, _maxDado);
    if (n == _caras && _dado) return;
    HapticFeedback.selectionClick();
    setState(() {
      _dado = true;
      _caras = n;
      _resultado = null;
    });
    _prefs?.setInt('dado_caras', n);
  }

  // Girar la bola: bola → moneda → sí/no → frases → burro → citas → piedra/papel/tijera → bola…
  void _girarBola(int d) {
    if (_tirando) return;
    HapticFeedback.selectionClick();
    setState(() {
      // el primer giro solo la elige, sin brincar de categoría
      if (!_dado) {
        final total = _categorias.length + 1;
        _cat = (_cat + 1 + d) % total - 1;
      }
      _dado = false;
      _resultado = null;
    });
  }

  void _uno() {
    if (_dado) {
      _resultado = '${_azar.nextInt(_caras) + 1}';
      return;
    }
    _catResultado = _cat >= 0 ? _cat : _azar.nextInt(_categorias.length);
    final o = _categorias[_catResultado].opciones;
    // en las frases no se repite la misma dos veces seguidas
    String r;
    do {
      r = o[_azar.nextInt(o.length)];
    } while (o.length > 3 && r == _resultado);
    _resultado = r;
  }

  // Se barajea un ratito antes de caer, como tragamonedas
  Future<void> _tirar() async {
    if (_tirando) return;
    _tirando = true;
    _sonido.stop().then((_) => _sonido.resume());
    for (final ms in _pasos) {
      if (!mounted) return;
      HapticFeedback.selectionClick();
      setState(_uno);
      await Future.delayed(Duration(milliseconds: ms));
    }
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    setState(() {
      _uno();
      _tirando = false;
    });
  }

  @override
  void dispose() {
    _sonido.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _perilla(
                activo: _dado,
                alTocar: () => _elegir(true),
                alGirar: _girarDado,
                grados: 20,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.casino, size: 34, color: Tema.tinta),
                  Text('$_caras',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w900, color: Tema.tinta, height: 1)),
                ]),
              ),
              GestureDetector(
                onTap: _tirar,
                child: Container(
                  width: 120,
                  height: 120,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: Tema.tinta, shape: BoxShape.circle),
                  child: const Text('TIRAR',
                      style: TextStyle(
                          color: Tema.amarillo, fontSize: 24, fontWeight: FontWeight.w900)),
                ),
              ),
              _perilla(
                activo: !_dado,
                alTocar: () => _elegir(false),
                alGirar: _girarBola,
                grados: 45,
                child: _cat < 0 ? const _BolaOcho(lado: 58) : _iconoCategoria(_categorias[_cat], 46),
              ),
            ],
          ),
        ),
        Expanded(child: Center(child: _dado ? _caraDado() : _resultadoBola())),
      ],
    );
  }

  Widget _iconoCategoria(_Categoria c, double lado) => c.emoji != null
      ? Text(c.emoji!, style: TextStyle(fontSize: lado * .9, height: 1.1))
      : Icon(c.icono, size: lado, color: Tema.tinta);

  /// Botón de los lados: se toca para elegirlo y se gira como perilla.
  Widget _perilla({
    required bool activo,
    required VoidCallback alTocar,
    required ValueChanged<int> alGirar,
    required double grados,
    required Widget child,
  }) =>
      _Giratorio(
        alTocar: alTocar,
        alGirar: alGirar,
        gradosPorPaso: grados,
        child: Container(
          width: 96,
          height: 96,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: activo ? Tema.amarillo : Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: Tema.tinta, width: activo ? 4 : 2),
          ),
          child: child,
        ),
      );

  Widget _caraDado() => Container(
        width: 200,
        height: 200,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(36),
          border: Border.all(color: Tema.tinta, width: 6),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12, offset: Offset(0, 6))],
        ),
        child: Text(_resultado ?? '?',
            style: TextStyle(
                fontSize: (_resultado?.length ?? 1) >= 3 ? 80 : 110,
                fontWeight: FontWeight.w900,
                color: Tema.tinta)),
      );

  Widget _resultadoBola() {
    final lado = min(MediaQuery.sizeOf(context).width * .75, 300.0);
    final r = _resultado;
    // antes de tirar se ve lo que está elegido (la bola si es cualquiera)
    final cat = r == null ? _cat : _catResultado;
    if (cat < 0) return _BolaOcho(lado: lado);
    if (cat == _siNo) return _BolaOcho(lado: lado, texto: r);
    if (cat == _moneda) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        _Quarter(lado: lado, aguila: r != 'SOL'),
        const SizedBox(height: 14),
        Text(r ?? 'ÁGUILA O SOL',
            style: TextStyle(
                fontSize: r == null ? 22 : 34, fontWeight: FontWeight.w900, color: Tema.tinta)),
      ]);
    }
    if (cat == _ppt) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Text(r == null ? '✊✋✌️' : _manos[r]!, style: TextStyle(fontSize: r == null ? lado * .25 : lado * .5)),
        const SizedBox(height: 10),
        Text(r ?? 'PIEDRA, PAPEL O TIJERA',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: r == null ? 22 : 38, fontWeight: FontWeight.w900, color: Tema.tinta)),
      ]);
    }
    // frases, burro y citas: solo el texto (la cita lleva su referencia abajo)
    final partes = r?.split(' — ');
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Tema.tinta, width: 4),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12, offset: Offset(0, 6))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(partes?.first ?? '?',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 24, fontWeight: FontWeight.bold, color: Tema.tinta, height: 1.3)),
          if (partes != null && partes.length > 1) ...[
            const SizedBox(height: 12),
            Text(partes.last,
                style: const TextStyle(fontSize: 18, fontStyle: FontStyle.italic, color: Colors.black54)),
          ],
        ]),
      ),
    );
  }
}

/// Detecta el giro del dedo alrededor del centro, como perilla de volumen:
/// a la derecha +1 y a la izquierda −1 cada [gradosPorPaso] grados. Tocar sin
/// girar llama [alTocar].
class _Giratorio extends StatefulWidget {
  final Widget child;
  final VoidCallback alTocar;
  final ValueChanged<int> alGirar;
  final double gradosPorPaso;
  const _Giratorio(
      {required this.child, required this.alTocar, required this.alGirar, required this.gradosPorPaso});

  @override
  State<_Giratorio> createState() => _GiratorioState();
}

class _GiratorioState extends State<_Giratorio> {
  final _llave = GlobalKey();
  double _anterior = 0;
  double _sobrante = 0;

  double _angulo(Offset global) {
    final caja = _llave.currentContext!.findRenderObject() as RenderBox;
    final p = caja.globalToLocal(global) - caja.size.center(Offset.zero);
    return atan2(p.dy, p.dx);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        key: _llave,
        onTap: widget.alTocar,
        onPanStart: (e) {
          _anterior = _angulo(e.globalPosition);
          _sobrante = 0;
        },
        onPanUpdate: (e) {
          final a = _angulo(e.globalPosition);
          var d = a - _anterior;
          // brinco al cruzar ±180°
          if (d > pi) d -= 2 * pi;
          if (d < -pi) d += 2 * pi;
          _anterior = a;
          _sobrante += d;
          final paso = widget.gradosPorPaso * pi / 180;
          while (_sobrante >= paso) {
            _sobrante -= paso;
            widget.alGirar(1);
          }
          while (_sobrante <= -paso) {
            _sobrante += paso;
            widget.alGirar(-1);
          }
        },
        child: widget.child,
      );
}

/// Bola 8 de billar, con la respuesta en su ventanita si hay.
class _BolaOcho extends StatelessWidget {
  final double lado;
  final String? texto;
  const _BolaOcho({required this.lado, this.texto});

  @override
  Widget build(BuildContext context) => Container(
        width: lado,
        height: lado,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
              center: Alignment(-.35, -.4), colors: [Color(0xFF555555), Colors.black], stops: [0, .7]),
        ),
        child: Container(
          width: lado * (texto == null ? .5 : .6),
          height: lado * (texto == null ? .5 : .6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: texto == null ? Colors.white : const Color(0xFF12245C), shape: BoxShape.circle),
          child: Text(texto ?? '8',
              style: TextStyle(
                  fontSize: texto == null ? lado * .3 : lado * .17,
                  color: texto == null ? Tema.tinta : Colors.white,
                  fontWeight: FontWeight.w900,
                  height: 1)),
        ),
      );
}

/// Moneda de 25 centavos de dólar: plateada, canto estriado y su leyenda.
/// Águila = reverso con el águila; sol = anverso con el perfil (LIBERTY).
class _Quarter extends StatelessWidget {
  final double lado;
  final bool aguila;
  const _Quarter({required this.lado, required this.aguila});

  @override
  Widget build(BuildContext context) => Container(
        width: lado,
        height: lado,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: Colors.black38, blurRadius: 14, offset: Offset(0, 7))],
        ),
        child: CustomPaint(
          painter: _PintorQuarter(aguila),
          child: Center(
            child: aguila
                // el águila en tonos de plata, como grabada
                ? ColorFiltered(
                    colorFilter: const ColorFilter.matrix([
                      .30, .55, .15, 0, 10, //
                      .30, .55, .15, 0, 12,
                      .30, .55, .15, 0, 16,
                      0, 0, 0, .85, 0,
                    ]),
                    child: Text('🦅', style: TextStyle(fontSize: lado * .34)),
                  )
                : null,
          ),
        ),
      );
}

class _PintorQuarter extends CustomPainter {
  final bool aguila;
  _PintorQuarter(this.aguila);

  static const _plataOscura = Color(0xFF6E737A);
  static const _grabado = Color(0xFF4F545B);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final circulo = Rect.fromCircle(center: c, radius: r);
    // cuerpo de plata
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-.35, -.4),
            colors: [Color(0xFFF4F5F7), Color(0xFFC9CCD1), Color(0xFF8E9399)],
            stops: [0, .55, 1],
          ).createShader(circulo));
    // canto estriado
    final estria = Paint()
      ..color = _plataOscura
      ..strokeWidth = max(1.0, r * .012);
    for (var i = 0; i < 120; i++) {
      final a = i * 2 * pi / 120;
      final d = Offset(cos(a), sin(a));
      canvas.drawLine(c + d * r * .93, c + d * r * .995, estria);
    }
    // borde levantado
    canvas.drawCircle(
        c,
        r * .9,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .035
          ..color = const Color(0xFFB4B8BE));
    canvas.drawCircle(
        c,
        r * .88,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .01
          ..color = _plataOscura);

    final letra = r * .1;
    if (aguila) {
      _arco(canvas, c, r * .74, 'UNITED STATES OF AMERICA', letra, arriba: true);
      _arco(canvas, c, r * .74, 'QUARTER DOLLAR', letra, arriba: false);
    } else {
      _arco(canvas, c, r * .74, 'LIBERTY', letra * 1.3, arriba: true);
      _arco(canvas, c, r * .74, '2026', letra * 1.1, arriba: false);
      _texto(canvas, c + Offset(-r * .56, r * .22), 'IN GOD\nWE TRUST', letra * .6);
      _perfil(canvas, c, r);
    }
  }

  /// Perfil mirando a la izquierda (como el anverso del quarter).
  void _perfil(Canvas canvas, Offset c, double r) {
    // puntos en una caja de 100×100 centrada en la moneda
    const pts = [
      Offset(56, 10), Offset(40, 16), Offset(32, 28), Offset(31, 38), Offset(26, 46),
      Offset(22, 52), Offset(28, 55), Offset(26, 59), Offset(29, 62), Offset(27, 66),
      Offset(31, 72), Offset(38, 75), Offset(44, 78), Offset(45, 88), Offset(40, 96),
      Offset(80, 96), Offset(73, 86), Offset(79, 76), Offset(86, 66), Offset(78, 60),
      Offset(84, 46), Offset(80, 26), Offset(70, 14),
    ];
    final escala = r * 1.05 / 100;
    final origen = c - const Offset(52, 52) * escala;
    Offset p(int i) => origen + pts[i % pts.length] * escala;
    final camino = Path()..moveTo((p(0).dx + p(1).dx) / 2, (p(0).dy + p(1).dy) / 2);
    for (var i = 1; i <= pts.length; i++) {
      final a = p(i), b = p(i + 1);
      camino.quadraticBezierTo(a.dx, a.dy, (a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    }
    camino.close();
    final caja = camino.getBounds();
    canvas.drawPath(
        camino,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFE9EBEE), Color(0xFF9DA2A8)],
          ).createShader(caja));
    canvas.drawPath(
        camino,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .015
          ..color = _grabado);
    // rizos de la peluca, a los lados de la cabeza
    final rizo = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .012
      ..color = _grabado;
    for (final (x, y) in [(66.0, 30.0), (70.0, 42.0), (72.0, 54.0)]) {
      canvas.drawArc(Rect.fromCircle(center: origen + Offset(x, y) * escala, radius: r * .05),
          pi * .6, pi * 1.4, false, rizo);
    }
    // moño de la coleta
    canvas.drawCircle(
        origen + const Offset(80, 70) * escala,
        r * .04,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .012
          ..color = _grabado);
    // ojo
    canvas.drawLine(origen + const Offset(33, 43) * escala, origen + const Offset(38, 43) * escala,
        Paint()
          ..strokeWidth = r * .014
          ..strokeCap = StrokeCap.round
          ..color = _grabado);
  }

  void _texto(Canvas canvas, Offset centro, String t, double tam) {
    final tp = TextPainter(
      text: TextSpan(
          text: t,
          style: TextStyle(color: _grabado, fontSize: tam, fontWeight: FontWeight.w800, height: 1.1)),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, centro - Offset(tp.width / 2, tp.height / 2));
  }

  /// Texto siguiendo el círculo: arriba se lee de izquierda a derecha por fuera,
  /// abajo también de izquierda a derecha (por dentro).
  void _arco(Canvas canvas, Offset c, double radio, String t, double tam, {required bool arriba}) {
    final estilo = TextStyle(color: _grabado, fontSize: tam, fontWeight: FontWeight.w800, letterSpacing: 0);
    final letras = [
      for (final ch in t.split(''))
        TextPainter(text: TextSpan(text: ch, style: estilo), textDirection: TextDirection.ltr)..layout()
    ];
    final espacio = tam * .18;
    final total = letras.fold<double>(0, (s, l) => s + l.width + espacio) - espacio;
    final angTotal = total / radio;
    var a = arriba ? -pi / 2 - angTotal / 2 : pi / 2 + angTotal / 2;
    for (final l in letras) {
      final paso = (l.width + espacio) / radio;
      final medio = arriba ? a + l.width / 2 / radio : a - l.width / 2 / radio;
      canvas.save();
      canvas.translate(c.dx + radio * cos(medio), c.dy + radio * sin(medio));
      canvas.rotate(arriba ? medio + pi / 2 : medio - pi / 2);
      l.paint(canvas, Offset(-l.width / 2, arriba ? 0 : -l.height));
      canvas.restore();
      a += arriba ? paso : -paso;
    }
  }

  @override
  bool shouldRepaint(_PintorQuarter old) => old.aguila != aguila;
}
