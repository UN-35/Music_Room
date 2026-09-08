import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/application/auth_controller.dart';
import 'auth/application/auth_providers.dart';
import 'auth/presentation/auth_screens.dart';

class MusicRoomApp extends StatelessWidget {
  const MusicRoomApp({required this.authController, super.key});

  final AuthController authController;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [authControllerProvider.overrideWith((ref) => authController)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Music Room',
        theme: ThemeData(
          brightness: Brightness.light,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF087F8C),
            surface: const Color(0xFFF7F8F8),
          ),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
          ),
          scaffoldBackgroundColor: const Color(0xFFF1F3F3),
          useMaterial3: true,
        ),
        home: const AuthRoot(),
      ),
    );
  }
}
