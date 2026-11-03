import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/application/auth_controller.dart';
import 'auth/application/auth_providers.dart';
import 'auth/presentation/auth_screens.dart';
import 'telemetry/telemetry_providers.dart';
import 'telemetry/telemetry_reporter.dart';
import 'ui/music_room_ui.dart';

class MusicRoomApp extends StatelessWidget {
  const MusicRoomApp({required this.authController, this.telemetry, super.key});

  final AuthController authController;
  final TelemetryReporter? telemetry;

  NavigatorObserver? get _navigatorObserver {
    final reporter = telemetry;
    return reporter == null ? null : TelemetryNavigatorObserver(reporter);
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((ref) => authController),
        telemetryReporterProvider.overrideWithValue(telemetry),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Music Room',
        theme: MusicRoomTheme.light(),
        navigatorObservers: [?_navigatorObserver],
        home: const AuthRoot(),
      ),
    );
  }
}
