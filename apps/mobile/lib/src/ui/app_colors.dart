import 'package:flutter/material.dart';

/// Palette from the renewed Music Room design.
///
/// Keep screen-level styling on these tokens so later view redesigns stay
/// consistent with the sign-in screen.
abstract final class AppColors {
  static const Color background = Color(0xFF0F0F12);
  static const Color surface = Color(0xFF1A1A20);
  static const Color surfaceShell = Color(0xFF16161B);
  static const Color surfaceHighlight = Color(0xFF26262E);
  static const Color surfaceRaised = Color(0xFF202027);
  static const Color avatar = Color(0xFF2A2A33);
  static const Color accent = Color(0xFFC6F432);
  static const Color onAccent = Color(0xFF0F0F12);
  static const Color textPrimary = Color(0xFFF2F2F4);
  static const Color textMuted = Color(0xFFA0A0AB);
  static const Color textSubtle = Color(0xFF757575);
  static const Color divider = Color(0xFF33333D);
  static const Color danger = Color(0xFFFF8A80);

  static const Color error = Color(0xFFFFB4AB);
  static const Color onError = Color(0xFF690005);
  static const Color errorContainer = Color(0xFF93000A);
  static const Color onErrorContainer = Color(0xFFFFDAD6);
}
