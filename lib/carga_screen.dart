import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tema.dart';

/// Pantalla de arranque (como la de Tianguis Club): fondo amarillo del ícono,
/// "CARGANDO..." en letras de pixel y una barra de bloques azul/verde/rojo como
/// los cajoncitos. [cargar] hace el trabajo real; se queda al menos hasta llenar
/// la barra y luego llama [alTerminar].
class CargaScreen extends StatefulWidget {
  final Future<void> Function() cargar;
  final VoidCallback alTerminar;
  const CargaScreen({super.key, required this.cargar, required this.alTerminar});
  @override
  State<CargaScreen> createState() => _CargaScreenState();
}

class _CargaScreenState extends State<CargaScreen> with SingleTickerProviderStateMixin {
  static const _total = 12;
  static const _colores = [Tema.verde, Tema.amarillo, Tema.rojo];
  late final _puntos = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();
  Timer? _timer;
  var _bloques = 0;
  var _listo = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 130), (_) {
      // El último bloque espera a que de verdad termine de cargar
      if (_bloques < _total - 1 || _listo) setState(() => _bloques++);
      if (_bloques >= _total) {
        _timer?.cancel();
        Future.delayed(const Duration(milliseconds: 250), widget.alTerminar);
      }
    });
    widget.cargar().whenComplete(() => _listo = true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _puntos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final lado = (ancho * .78).clamp(0.0, 420.0);
    final px = (lado / 64).clamp(3.0, 6.0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Tema.tinta,
          systemNavigationBarColor: Tema.tinta,
          systemNavigationBarIconBrightness: Brightness.light),
      child: Scaffold(
        backgroundColor: Tema.tinta,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Image.asset('assets/logo.png', width: lado, height: lado, filterQuality: FilterQuality.medium),
            const SizedBox(height: 28),
            AnimatedBuilder(
              animation: _puntos,
              builder: (_, _) => LetrasPixel(
                'CARGANDO${'.' * (_puntos.value * 4).floor()}',
                pixel: px,
                color: Tema.amarillo,
                sombra: Tema.pico,
                // Ancho reservado para los 3 puntos: el texto no brinca
                reservar: 'CARGANDO...',
              ),
            ),
            const SizedBox(height: 18),
            _barra(px),
          ]),
        ),
      ),
    );
  }

  /// Barra de bloques tipo videojuego: marco negro y bloques de colores que se llenan.
  Widget _barra(double px) => Container(
        padding: EdgeInsets.all(px),
        decoration: BoxDecoration(
          color: const Color(0xFF2A2D33),
          border: Border.all(color: Tema.amarillo, width: px),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < _total; i++)
            Container(
              width: px * 3,
              height: px * 4,
              margin: EdgeInsets.only(right: i == _total - 1 ? 0 : px),
              color: i < _bloques ? _colores[i % 3] : Colors.white10,
            ),
        ]),
      );
}

/// Texto en letras de pixel de 5×7, con sombra de un pixel. Solo trae las letras
/// que usa la app (lo demás se deja en blanco).
class LetrasPixel extends StatelessWidget {
  final String texto;
  final double pixel;
  final Color color;
  final Color sombra;
  final String? reservar;
  const LetrasPixel(this.texto,
      {super.key, this.pixel = 4, this.color = Tema.tinta, this.sombra = Tema.pico, this.reservar});

  static const _glifos = {
    'A': ['.###.', '#...#', '#...#', '#####', '#...#', '#...#', '#...#'],
    'C': ['.###.', '#...#', '#....', '#....', '#....', '#...#', '.###.'],
    'D': ['####.', '#...#', '#...#', '#...#', '#...#', '#...#', '####.'],
    'G': ['.###.', '#...#', '#....', '#.###', '#...#', '#...#', '.####'],
    'N': ['#...#', '##..#', '#.#.#', '#..##', '#...#', '#...#', '#...#'],
    'O': ['.###.', '#...#', '#...#', '#...#', '#...#', '#...#', '.###.'],
    'R': ['####.', '#...#', '#...#', '####.', '#.#..', '#..#.', '#...#'],
    '.': ['.', '.', '.', '.', '.', '.', '#'],
    ' ': ['...', '...', '...', '...', '...', '...', '...'],
  };

  static int _columnas(String s) =>
      s.split('').fold(0, (n, c) => n + (_glifos[c]?.first.length ?? 5) + 1) - 1;

  @override
  Widget build(BuildContext context) {
    final cols = _columnas(reservar ?? texto);
    return CustomPaint(
      size: Size((cols + 1) * pixel, 8 * pixel),
      painter: _Pintor(texto, pixel, color, sombra),
    );
  }
}

class _Pintor extends CustomPainter {
  final String texto;
  final double px;
  final Color color;
  final Color sombra;
  _Pintor(this.texto, this.px, this.color, this.sombra);

  @override
  void paint(Canvas canvas, Size size) {
    final pinturas = [Paint()..color = sombra, Paint()..color = color];
    // Primero la sombra (un pixel abajo a la derecha), luego la letra
    for (final (capa, d) in [(0, px), (1, 0.0)]) {
      var x = 0.0;
      for (final c in texto.split('')) {
        final g = LetrasPixel._glifos[c] ?? LetrasPixel._glifos[' ']!;
        for (var fila = 0; fila < g.length; fila++) {
          for (var col = 0; col < g[fila].length; col++) {
            if (g[fila][col] == '#') {
              canvas.drawRect(Rect.fromLTWH(x + col * px + d, fila * px + d, px, px), pinturas[capa]);
            }
          }
        }
        x += (g.first.length + 1) * px;
      }
    }
  }

  @override
  bool shouldRepaint(_Pintor old) => old.texto != texto || old.px != px;
}
