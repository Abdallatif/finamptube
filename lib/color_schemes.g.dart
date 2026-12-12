import 'package:flutter/material.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:finamp/services/finamp_settings_helper.dart';

const jellyfinBlueColor = Color(0xFF00A4DC);
const jellyfinPurpleColor = Color(0xFFAA5CC3);

const lightColorScheme = ColorScheme(
  brightness: Brightness.light,
  // Primary
  primary: Color(0xFF00668A),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFFC4E8FF),
  onPrimaryContainer: Color(0xFF001E2C),
  // Secondary
  secondary: Color(0xFF406374),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0xFFCCE8F8),
  onSecondaryContainer: Color(0xFF1B333F),
  // Tertiary
  tertiary: Color(0xFF893DA2),
  onTertiary: Color(0xFFFFFFFF),
  tertiaryContainer: Color(0xFFFAD7FF),
  onTertiaryContainer: Color(0xFF330044),
  // Error
  error: Color(0xFFBA1A1A),
  errorContainer: Color(0xFFFFDAD6),
  onError: Color(0xFFFFFFFF),
  onErrorContainer: Color(0xFF410002),
  // Background & Surface
  background: Color(0xFFFCFDFE),
  onBackground: Color(0xFF191C1E),
  surface: Color(0xFFFCFDFE),
  surfaceContainerHighest: Color(0xFFFCFCFE),
  onSurface: Color(0xFF191C1E),
  surfaceVariant: Color(0xFFDDE4E8),
  onSurfaceVariant: Color(0xFF41484D),
  // Other colors
  outline: Color(0xFF727A7F),
  onInverseSurface: Color(0xFFF0F1F3),
  inverseSurface: Color(0xFF2E3133),
  inversePrimary: Color(0xFF7BD0FF),
  shadow: Color(0xFF000000),
  surfaceTint: Color(0xFF00668A),
  outlineVariant: Color(0xFFC0C7CD),
  scrim: Color(0xFF000000),
);

const darkColorScheme = ColorScheme(
  brightness: Brightness.dark,
  // Primary
  primary: Color(0xFFC4ADFF),
  onPrimary: Color(0xFF24163F),
  primaryContainer: Color(0xFF463761),
  onPrimaryContainer: Color(0xFFEADFFF),
  // Secondary
  secondary: Color(0xFFA6C8F6),
  onSecondary: Color(0xFF112732),
  secondaryContainer: Color(0xFF206B8C),
  onSecondaryContainer: Color(0xFFCEEEFF),
  // Tertiary
  tertiary: Color(0xFFC979E2),
  onTertiary: Color(0xFF3D0050),
  tertiaryContainer: Color(0xFF762A90),
  onTertiaryContainer: Color(0xFFFAD7FF),
  // Error
  error: Color(0xFFFFB4AB),
  errorContainer: Color(0xFF93000A),
  onError: Color(0xFF690005),
  onErrorContainer: Color(0xFFFFDAD6),
  // Background & Surface
  background: Color(0xFF101013),
  onBackground: Color(0xFFF7F6F9),
  surface: Color(0xFF101013),
  surfaceContainerLowest: Color(0xFF0B0B0E),
  surfaceContainerLow: Color(0xFF19191D),
  surfaceContainer: Color(0xFF202024),
  surfaceContainerHigh: Color(0xFF29292F),
  surfaceContainerHighest: Color(0xFF323238),
  onSurface: Color(0xFFF7F6F9),
  surfaceVariant: Color(0xFF35353B),
  onSurfaceVariant: Color(0xFFB4B2BE),
  // Other colors
  outline: Color(0xFF86848F),
  onInverseSurface: Color(0xFF191C1E),
  inverseSurface: Color(0xFFF7F6F9),
  inversePrimary: Color(0xFF645195),
  shadow: Color(0xFF000000),
  surfaceTint: Color(0xFFC4ADFF),
  outlineVariant: Color(0xFF3C3B43),
  scrim: Color(0xFF000000),
);

/// If [color] is provided -> returns a generated color scheme
/// otherwise falls back to default color schemes
/// [lightColorScheme] or [darkColorScheme]
ColorScheme getColorScheme(Color? color, Brightness brightness, bool amoledTheme) {
  ColorScheme scheme = brightness == Brightness.dark ? darkColorScheme : lightColorScheme;

  if (color != null) {
    scheme = ColorScheme.fromSeed(
      seedColor: color,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    );
  }

  if (amoledTheme && brightness == Brightness.dark) {
    scheme = scheme.copyWith(background: Color(0xFF000000), surface: Color(0xFF000000));
  }

  return scheme;
}

extension WarningColorScheme on ColorScheme {
  bool get _isLightMode => brightness == Brightness.light;

  Color get warning => _isLightMode ? const Color(0xFFE4572E) : Color(0xFFFFC759);
}
