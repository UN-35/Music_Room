import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/app_colors.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({required this.onSignIn, super.key});

  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          final artworkSize = math.min(
            math.min(width * 0.66, height * 0.48),
            310.0,
          );
          final compact = height < 560;

          return SizedBox.expand(
            key: const Key('welcome-screen'),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF171D22),
                    Color(0xFF121517),
                    AppColors.background,
                  ],
                  stops: [0, 0.55, 1],
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    top: -height * 0.2,
                    right: -width * 0.18,
                    child: _Glow(
                      size: math.min(width * 0.95, 520),
                      color: AppColors.accent.withValues(alpha: 0.13),
                    ),
                  ),
                  Positioned(
                    bottom: -height * 0.28,
                    left: -width * 0.25,
                    child: _Glow(
                      size: math.min(width * 1.2, 600),
                      color: const Color(0xFF336B75).withValues(alpha: 0.2),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: math.min(width * 0.07, 40),
                    ),
                    child: Column(
                      children: [
                        Expanded(
                          flex: compact ? 5 : 6,
                          child: Center(child: _HeroArtwork(size: artworkSize)),
                        ),
                        Expanded(
                          flex: compact ? 4 : 3,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'YOUR MUSIC, TOGETHER',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: AppColors.accent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 2.6,
                                  ),
                                ),
                                SizedBox(height: compact ? 8 : 18),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    'A better way to\nlisten together.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: width >= 700 ? 54 : 40,
                                      fontWeight: FontWeight.w800,
                                      height: 1.05,
                                      letterSpacing: -1.8,
                                    ),
                                  ),
                                ),
                                SizedBox(height: compact ? 8 : 14),
                                const Text(
                                  'Share the moment. Shape the soundtrack.',
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 15,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          flex: compact ? 2 : 2,
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 360),
                              child: SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  key: const Key('welcome-sign-in'),
                                  onPressed: onSignIn,
                                  icon: const Icon(Icons.arrow_forward_rounded),
                                  label: const Text('Sign in'),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    ),
  );
}

class _HeroArtwork extends StatelessWidget {
  const _HeroArtwork({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.accent.withValues(alpha: 0.14)),
          ),
        ),
        Container(
          width: size * 0.79,
          height: size * 0.79,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.accent.withValues(alpha: 0.25)),
          ),
        ),
        Container(
          width: size * 0.59,
          height: size * 0.59,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFD9FF6C), AppColors.accent, Color(0xFF78AE22)],
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.accent.withValues(alpha: 0.22),
                blurRadius: size * 0.2,
                spreadRadius: size * 0.015,
              ),
            ],
          ),
          child: Icon(
            Icons.graphic_eq_rounded,
            size: size * 0.31,
            color: AppColors.onAccent,
          ),
        ),
        Positioned(
          left: size * 0.02,
          top: size * 0.18,
          child: _OrbitIcon(icon: Icons.music_note_rounded, size: size * 0.17),
        ),
        Positioned(
          right: size * 0.01,
          bottom: size * 0.17,
          child: _OrbitIcon(icon: Icons.favorite_rounded, size: size * 0.14),
        ),
        Positioned(
          right: size * 0.13,
          top: size * 0.05,
          child: Container(
            width: size * 0.035,
            height: size * 0.035,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accent,
            ),
          ),
        ),
      ],
    ),
  );
}

class _OrbitIcon extends StatelessWidget {
  const _OrbitIcon({required this.icon, required this.size});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: AppColors.surfaceRaised,
      shape: BoxShape.circle,
      border: Border.all(color: AppColors.divider),
    ),
    child: Icon(icon, color: AppColors.accent, size: size * 0.48),
  );
}
