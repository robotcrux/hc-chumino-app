import 'package:flutter/material.dart';

/// Colores de Chumino (ícono del canario, 2026-11-19): carbón de fondo, ámbar
/// del canario como acento y tonos oscuros/serios para los grupos.
/// (Los nombres se quedan por compatibilidad: "amarillo" ya es el ámbar.)
class Tema {
  static const amarillo = Color(0xFFF2A900);
  static const tinta = Color(0xFF1C1E22);
  static const crema = Color(0xFFEFEDE8);
  static const pico = Color(0xFFB86800);
  static const azul = Color(0xFF1F4E79);
  static const verde = Color(0xFF1E6B3A);
  static const rojo = Color(0xFF9B2C2C);

  static ThemeData get claro {
    final esquema = ColorScheme.fromSeed(seedColor: tinta).copyWith(
      primary: tinta,
      onPrimary: amarillo,
      secondaryContainer: amarillo,
      onSecondaryContainer: tinta,
      surface: crema,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: esquema,
      scaffoldBackgroundColor: crema,
      appBarTheme: const AppBarTheme(
        backgroundColor: tinta,
        foregroundColor: amarillo,
        titleTextStyle: TextStyle(color: amarillo, fontSize: 24, fontWeight: FontWeight.w900),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: tinta,
        indicatorColor: amarillo,
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? tinta : const Color(0xFFBDBAB2))),
        labelTextStyle: const WidgetStatePropertyAll(
            TextStyle(color: Color(0xFFE6E3DC), fontWeight: FontWeight.bold)),
      ),
      floatingActionButtonTheme:
          const FloatingActionButtonThemeData(backgroundColor: tinta, foregroundColor: amarillo),
      cardTheme: const CardThemeData(color: Colors.white),
    );
  }
}
