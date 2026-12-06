import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tema.dart';
import 'widget_chumino.dart';

// Tonos oscuros: azul, verde, rojo, ámbar, morado, petróleo, vino, café, índigo, olivo
const _paleta = [
  Tema.azul, Tema.verde, Tema.rojo, Tema.pico, Color(0xFF4F3470),
  Color(0xFF1F6663), Color(0xFF7A2148), Color(0xFF5C3D22), Color(0xFF2E3A7A), Color(0xFF55601C),
];

// Configuración (grupos y número de artículos) + el armado actual, guardados en el celular.
class Almacen extends ChangeNotifier {
  List<String> grupos = ['A', 'B', 'C', 'D'];
  int articulos = 30;
  final Map<int, String> armado = {};
  SharedPreferences? _prefs;

  Future<void> cargar() async {
    _prefs = await SharedPreferences.getInstance();
    _leer();
  }

  /// Al volver a la app: el widget pudo cambiar grupos o artículos.
  Future<void> recargar() async {
    await _prefs?.reload();
    _leer();
  }

  void _leer() {
    grupos = _prefs!.getStringList('grupos') ?? grupos;
    articulos = _prefs!.getInt('articulos') ?? articulos;
    armado.clear();
    final a = _prefs!.getString('armado');
    if (a != null) {
      (jsonDecode(a) as Map<String, dynamic>)
          .forEach((k, v) => armado[int.parse(k)] = v as String);
    }
    notifyListeners();
  }

  Future<void> _guardar() async {
    notifyListeners();
    final p = _prefs;
    if (p == null) return;
    // el widget lee el mismo archivo: se le avisa ya que quedó guardado
    await Future.wait([
      p.setStringList('grupos', grupos),
      p.setInt('articulos', articulos),
      p.setString('armado', jsonEncode(armado.map((k, v) => MapEntry('$k', v)))),
    ]);
    WidgetChumino.actualizar();
  }

  Color colorPorIndice(int i) => _paleta[i % _paleta.length];

  Color color(String grupo) {
    final i = grupos.indexOf(grupo);
    return i < 0 ? Colors.grey : colorPorIndice(i);
  }

  List<int> get ordenados => armado.keys.toList()..sort();

  List<int> articulosDe(String grupo) =>
      ordenados.where((a) => armado[a] == grupo).toList();

  void asignar(Map<int, String> nuevos) {
    armado.addAll(nuevos);
    // ya no se configura cuántos artículos hay: crece solo con el número más alto dictado
    for (final a in nuevos.keys) {
      if (a > articulos) articulos = a;
    }
    _guardar();
  }

  void listo(int articulo) {
    armado.remove(articulo);
    _guardar();
  }

  void limpiar() {
    armado.clear();
    _guardar();
  }

  void aleatorio() {
    final r = Random();
    armado.clear();
    for (var i = 1; i <= articulos; i++) {
      armado[i] = grupos[r.nextInt(grupos.length)];
    }
    _guardar();
  }

  void configurar(List<String> nuevosGrupos) {
    grupos = nuevosGrupos;
    armado.removeWhere((a, g) => !grupos.contains(g));
    _guardar();
  }
}
