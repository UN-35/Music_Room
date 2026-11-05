import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app_settings.dart';
import 'auth/application/auth_controller.dart';
import 'auth/application/auth_providers.dart';
import 'auth/data/client_metadata.dart';
import 'auth/presentation/auth_screens.dart';
import 'telemetry/telemetry_providers.dart';
import 'telemetry/telemetry_reporter.dart';
import 'ui/app_colors.dart';
import 'ui/music_room_ui.dart';

class MusicRoomApp extends StatefulWidget {
  const MusicRoomApp({
    required this.authController,
    this.telemetry,
    this.showWelcome = true,
    this.metadata,
    super.key,
  });

  final AuthController authController;
  final TelemetryReporter? telemetry;
  final bool showWelcome;
  final ClientMetadataProvider? metadata;

  @override
  State<MusicRoomApp> createState() => _MusicRoomAppState();
}

class _MusicRoomAppState extends State<MusicRoomApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _appSettings = AppSettingsController();
  late AuthPhase _phase;
  late final NavigatorObserver? _telemetryObserver = widget.telemetry == null
      ? null
      : TelemetryNavigatorObserver(widget.telemetry!);

  @override
  void initState() {
    super.initState();
    _phase = widget.authController.phase;
    widget.authController.addListener(_onAuthChanged);
    _appSettings.load();
  }

  @override
  void dispose() {
    widget.authController.removeListener(_onAuthChanged);
    _appSettings.dispose();
    AppColors.useLight = false;
    super.dispose();
  }

  /// Leaving the authenticated state (logout, revocation, rejected refresh, backend
  /// switch) closes every pushed feature screen, so the user lands on sign-in instead
  /// of staying on a screen whose session no longer exists.
  void _onAuthChanged() {
    final wasAuthenticated = _phase == AuthPhase.authenticated;
    _phase = widget.authController.phase;
    if (wasAuthenticated && _phase != AuthPhase.authenticated) {
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _appSettings,
      builder: (context, _) {
        AppColors.useLight = _appSettings.lightMode;
        return ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((ref) => widget.authController),
            telemetryReporterProvider.overrideWithValue(widget.telemetry),
          ],
          child: MaterialApp(
            navigatorKey: _navigatorKey,
            debugShowCheckedModeBanner: false,
            title: 'Music Room',
            theme: _appSettings.lightMode
                ? MusicRoomTheme.light()
                : MusicRoomTheme.dark(),
            navigatorObservers: [?_telemetryObserver],
            home: AppSettingsScope(
              notifier: _appSettings,
              child: AuthRoot(
                showWelcome: widget.showWelcome,
                metadata: widget.metadata,
              ),
            ),
          ),
        );
      },
    );
  }
}
