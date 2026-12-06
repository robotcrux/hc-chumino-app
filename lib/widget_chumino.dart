import 'package:flutter/services.dart';

/// Canal con MainActivity.kt / ChuminoWidget.kt (widget de pantalla de inicio).
class WidgetChumino {
  static const _canal = MethodChannel('chumino/widget');

  /// Que el widget vuelva a dibujar grupos y artículos.
  static Future<void> actualizar() async {
    try {
      await _canal.invokeMethod('actualizar');
    } catch (_) {
      // sin widget nativo (iOS por ahora): no pasa nada
    }
  }

  /// Micrófono largo: mantiene la pantalla prendida y silencia el bip del
  /// reconocedor (Android lo toca cada vez que vuelve a escuchar).
  static Future<void> microfonoLargo(bool activo) async {
    try {
      await _canal.invokeMethod('microfonoLargo', activo);
    } catch (_) {}
  }

  /// Sonido de error "tu-tú" (nativo, para no mover la sesión de audio del micrófono).
  static Future<void> tutu() async {
    try {
      await _canal.invokeMethod('tutu');
    } catch (_) {}
  }
}
