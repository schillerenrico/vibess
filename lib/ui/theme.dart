import 'package:material_ui/material_ui.dart';

/// Farben der App, dieselben Töne wie in Vibify.
abstract final class Palette {
  static const background = Color(0xFF0A0F14);
  static const panel = Color(0xFF0E141B);
  static const surface = Color(0xFF22272E);
  static const line = Color(0xFF2D353F);
  static const darkSquare = Color(0xFF10171F);
  static const lightSquare = Color(0xFF222B35);
  static const text = Color(0xFFF1F5F9);
  static const muted = Color(0xFF8E99A6);
  static const green = Color(0xFF3EE07A);
  static const yellow = Color(0xFFFFB02E);
  static const red = Color(0xFFFF6B6B);
}

ThemeData buildTheme() => ThemeData(
  brightness: Brightness.dark,
  fontFamily: 'Nunito',
  scaffoldBackgroundColor: Palette.background,
  colorScheme: const ColorScheme.dark(
    primary: Palette.green,
    onPrimary: Palette.background,
    surface: Palette.background,
    onSurface: Palette.text,
  ),
);

/// Nunito ist eine variable Schrift, die Stärke wird deshalb doppelt gesetzt.
TextStyle textStyle(
  double size, {
  int weight = 600,
  Color color = Palette.text,
}) => TextStyle(
  fontSize: size,
  height: 1.3,
  color: color,
  fontWeight: FontWeight.values[weight ~/ 100 - 1],
  fontVariations: [FontVariation.weight(weight.toDouble())],
  fontFeatures: const [FontFeature.tabularFigures()],
);
