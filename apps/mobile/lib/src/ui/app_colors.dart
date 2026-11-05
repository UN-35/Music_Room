import 'package:flutter/material.dart';

/// Palette from the renewed Music Room design.
///
/// Keep screen-level styling on these tokens so later view redesigns stay
/// consistent with the sign-in screen.
abstract final class AppColors {
  static bool useLight = false;

  static Color get background =>
      useLight ? const Color(0xFFF7F8F2) : const Color(0xFF0F0F12);
  static Color get surface =>
      useLight ? const Color(0xFFFFFFFF) : const Color(0xFF1A1A20);
  static Color get surfaceShell =>
      useLight ? const Color(0xFFF0F3E9) : const Color(0xFF16161B);
  static Color get surfaceHighlight =>
      useLight ? const Color(0xFFE1E9D2) : const Color(0xFF26262E);
  static Color get surfaceRaised =>
      useLight ? const Color(0xFFEBF0E4) : const Color(0xFF202027);
  static Color get avatar =>
      useLight ? const Color(0xFFE0E8D6) : const Color(0xFF2A2A33);
  static Color get accent =>
      useLight ? const Color(0xFF536B0F) : const Color(0xFFC6F432);
  static Color get onAccent =>
      useLight ? const Color(0xFFFFFFFF) : const Color(0xFF0F0F12);
  static Color get textPrimary =>
      useLight ? const Color(0xFF1B2118) : const Color(0xFFF2F2F4);
  static Color get textMuted =>
      useLight ? const Color(0xFF596252) : const Color(0xFFA0A0AB);
  static Color get textSubtle =>
      useLight ? const Color(0xFF6D7766) : const Color(0xFF757575);
  static Color get divider =>
      useLight ? const Color(0xFFD9E1D1) : const Color(0xFF33333D);
  static Color get danger =>
      useLight ? const Color(0xFFB42318) : const Color(0xFFFF8A80);

  static const Color error = Color(0xFFFFB4AB);
  static const Color onError = Color(0xFF690005);
  static const Color errorContainer = Color(0xFF93000A);
  static const Color onErrorContainer = Color(0xFFFFDAD6);
}
