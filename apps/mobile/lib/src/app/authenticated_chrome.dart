import 'package:flutter/material.dart';

import '../auth/application/auth_controller.dart';
import '../auth/presentation/auth_screens.dart';
import '../auth/presentation/sessions_screen.dart';
import '../config/app_flags.dart';
import '../providers/provider_screen.dart';
import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';
import 'authenticated_scaffold.dart';
import 'authenticated_services.dart';
import 'instant_material_page_route.dart';

class MusicRoomSettingsScreen extends StatelessWidget {
  const MusicRoomSettingsScreen({
    required this.auth,
    required this.services,
    required this.navigator,
    this.embedded = false,
    super.key,
  });

  final AuthController auth;
  final AuthenticatedServices services;
  final MusicRoomSectionNavigator navigator;
  final bool embedded;

  @override
  Widget build(BuildContext context) => MusicRoomSectionScaffold(
    title: 'Settings',
    auth: auth,
    section: MusicRoomSection.settings,
    navigator: navigator,
    embedded: embedded,
    body: ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Card(
          child: Column(
            children: [
              ListTile(
                key: const Key('settings-sessions'),
                leading: const Icon(Icons.security_outlined),
                title: const Text('Sessions & devices'),
                subtitle: const Text('Review and revoke signed-in devices'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  InstantMaterialPageRoute<void>(
                    settings: const RouteSettings(name: 'sessions'),
                    builder: (_) => SessionsScreen(
                      api: services.sessions,
                      logoutCurrent: auth.logout,
                      auth: auth,
                      navigator: navigator,
                      embedded: embedded,
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                key: const Key('settings-music-devices'),
                leading: const Icon(Icons.headphones_outlined),
                title: const Text('Music and devices'),
                subtitle: const Text(
                  'Provider connections, catalog, and playback devices',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  InstantMaterialPageRoute<void>(
                    settings: const RouteSettings(name: 'music_devices'),
                    builder: (_) => MusicDevicesScreen(
                      api: services.providers,
                      auth: auth,
                      navigator: navigator,
                      embedded: embedded,
                    ),
                  ),
                ),
              ),
              if (AppFlags.showDevTools) ...[
                const Divider(height: 1),
                ListTile(
                  key: const Key('settings-backend'),
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('Backend settings'),
                  subtitle: Text(
                    auth.baseUrl.toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    InstantMaterialPageRoute<void>(
                      settings: const RouteSettings(name: 'backend_settings'),
                      builder: (_) => BackendSettingsScreen(
                        navigator: navigator,
                        embedded: embedded,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class MusicRoomSubscriptionScreen extends StatelessWidget {
  const MusicRoomSubscriptionScreen({
    required this.auth,
    required this.navigator,
    this.embedded = false,
    super.key,
  });

  final AuthController auth;
  final MusicRoomSectionNavigator navigator;
  final bool embedded;

  @override
  Widget build(BuildContext context) => MusicRoomSectionScaffold(
    title: 'Subscription',
    auth: auth,
    section: MusicRoomSection.subscription,
    navigator: navigator,
    embedded: embedded,
    body: AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Free plan',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  const Text('You are using the free Music Room plan.'),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          const Text(
            'Paid plans are not available in this build.',
            style: TextStyle(color: AppColors.textMuted),
          ),
        ],
      ),
    ),
  );
}
