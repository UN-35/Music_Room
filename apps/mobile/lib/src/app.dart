import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/application/auth_controller.dart';
import 'auth/application/auth_providers.dart';
import 'auth/presentation/auth_screens.dart';
import 'ui/music_room_ui.dart';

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
        theme: MusicRoomTheme.light(),
        home: const AuthRoot(),
      ),
    );
  }
}
