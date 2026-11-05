import 'package:flutter/material.dart';

import '../auth/application/auth_controller.dart';
import '../auth/presentation/auth_screens.dart';
import '../auth/presentation/sessions_screen.dart';
import '../config/app_flags.dart';
import '../providers/provider_screen.dart';
import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';
import 'app_settings.dart';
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
  Widget build(BuildContext context) {
    final settings = AppSettingsScope.of(context);
    return MusicRoomSectionScaffold(
      title: 'Settings',
      auth: auth,
      section: MusicRoomSection.settings,
      navigator: navigator,
      embedded: embedded,
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          const _SettingsLabel('PREFERENCES'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  key: const Key('settings-notifications'),
                  secondary: const Icon(Icons.notifications_outlined),
                  title: const Text('Notifications'),
                  value: settings.notificationsEnabled,
                  onChanged: (value) => _savePreference(
                    context,
                    settings.setNotificationsEnabled(value),
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  key: const Key('settings-appearance'),
                  secondary: const Icon(Icons.brightness_6_outlined),
                  title: const Text('Appearance'),
                  subtitle: Text(
                    settings.lightMode ? 'Light mode' : 'Dark mode',
                  ),
                  value: settings.lightMode,
                  onChanged: (value) =>
                      _savePreference(context, settings.setLightMode(value)),
                ),
              ],
            ),
          ),
          const _SettingsLabel('ACCOUNT & CONNECTIONS'),
          Card(
            child: Column(
              children: [
                ListTile(
                  key: const Key('settings-change-password'),
                  leading: const Icon(Icons.lock_outline_rounded),
                  title: const Text('Change password'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    InstantMaterialPageRoute<void>(
                      settings: const RouteSettings(name: 'change_password'),
                      builder: (_) => _ChangePasswordScreen(
                        auth: auth,
                        navigator: navigator,
                        embedded: embedded,
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  key: const Key('settings-sessions'),
                  leading: const Icon(Icons.security_outlined),
                  title: const Text('Sessions & devices'),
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
                    title: const Text('Backend server'),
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
          const _SettingsLabel('HELP'),
          Card(
            child: Column(
              children: [
                ListTile(
                  key: const Key('settings-faq'),
                  leading: const Icon(Icons.help_outline_rounded),
                  title: const Text('FAQ'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    InstantMaterialPageRoute<void>(
                      settings: const RouteSettings(name: 'faq'),
                      builder: (_) => _SettingsInfoScreen(
                        title: 'FAQ',
                        auth: auth,
                        navigator: navigator,
                        embedded: embedded,
                        child: const _FaqContent(),
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  key: const Key('settings-about'),
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text('About us'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    InstantMaterialPageRoute<void>(
                      settings: const RouteSettings(name: 'about'),
                      builder: (_) => _SettingsInfoScreen(
                        title: 'About us',
                        auth: auth,
                        navigator: navigator,
                        embedded: embedded,
                        child: const _AboutContent(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _savePreference(
    BuildContext context,
    Future<void> change,
  ) async {
    try {
      await change;
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save this setting on this device.'),
          ),
        );
      }
    }
  }
}

class _SettingsLabel extends StatelessWidget {
  const _SettingsLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 0, 10),
    child: Text(
      label,
      style: TextStyle(
        color: AppColors.textMuted,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.3,
      ),
    ),
  );
}

class _SettingsInfoScreen extends StatelessWidget {
  const _SettingsInfoScreen({
    required this.title,
    required this.child,
    required this.auth,
    required this.navigator,
    required this.embedded,
  });

  final String title;
  final Widget child;
  final AuthController auth;
  final MusicRoomSectionNavigator navigator;
  final bool embedded;

  @override
  Widget build(BuildContext context) => MusicRoomSectionScaffold(
    title: title,
    auth: auth,
    section: MusicRoomSection.settings,
    navigator: navigator,
    embedded: embedded,
    body: ListView(padding: const EdgeInsets.all(20), children: [child]),
  );
}

class _FaqContent extends StatelessWidget {
  const _FaqContent();

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: const [
        ExpansionTile(
          title: Text('How do I find people to listen with?'),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                'Add artists, genres, and tracks in Profile, then open Friends to discover listeners with shared preferences.',
              ),
            ),
          ],
        ),
        Divider(height: 1),
        ExpansionTile(
          title: Text('Who can see my profile notes?'),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                'Your bio is public. Your friends note is visible to accepted friends. Your private note is only visible to you.',
              ),
            ),
          ],
        ),
        Divider(height: 1),
        ExpansionTile(
          title: Text('How do I manage my signed-in devices?'),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                'Open Sessions & devices in Settings to review and revoke sessions.',
              ),
            ),
          ],
        ),
        Divider(height: 1),
        ExpansionTile(
          title: Text('What happens if I change the backend server?'),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                'The app checks the new server before applying it. Changing servers signs you out, so you will need to sign in again there.',
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _AboutContent extends StatelessWidget {
  const _AboutContent();

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.graphic_eq_rounded, size: 40, color: AppColors.accent),
          const SizedBox(height: 16),
          Text('Music Room', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          const Text(
            'Music Room brings people together around the songs they love. Create events, share playlists, and find listeners with tastes like yours.',
          ),
          const SizedBox(height: 16),
          const Text(
            'Your profile lets you choose what you share publicly, with friends, and privately.',
          ),
        ],
      ),
    ),
  );
}

class _ChangePasswordScreen extends StatefulWidget {
  const _ChangePasswordScreen({
    required this.auth,
    required this.navigator,
    required this.embedded,
  });

  final AuthController auth;
  final MusicRoomSectionNavigator navigator;
  final bool embedded;

  @override
  State<_ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<_ChangePasswordScreen> {
  bool _sending = false;
  String? _result;
  String? _error;

  Future<void> _sendLink() async {
    final email = widget.auth.user?.email;
    if (email == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final sent = await widget.auth.requestPasswordReset(email);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _result = sent ? 'Check $email for a password reset link.' : null;
      _error = sent
          ? null
          : widget.auth.error ?? 'Could not send the link. Try again.';
    });
  }

  @override
  Widget build(BuildContext context) => MusicRoomSectionScaffold(
    title: 'Change password',
    auth: widget.auth,
    section: MusicRoomSection.settings,
    navigator: widget.navigator,
    embedded: widget.embedded,
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.lock_reset_rounded,
                  size: 36,
                  color: AppColors.accent,
                ),
                const SizedBox(height: 16),
                Text(
                  'Change your password',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                Text(
                  widget.auth.user?.hasPassword == true
                      ? 'We will send a secure reset link to ${widget.auth.user?.email}. Follow the link to choose a new password. This signs out your current sessions.'
                      : 'This account uses Google sign-in and has no password to change.',
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                if (_result != null) ...[
                  const SizedBox(height: 12),
                  Text(_result!, style: TextStyle(color: AppColors.accent)),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(
                  key: const Key('settings-password-link'),
                  onPressed: widget.auth.user?.hasPassword == true && !_sending
                      ? _sendLink
                      : null,
                  icon: const Icon(Icons.mail_outline_rounded),
                  label: Text(_sending ? 'Sending…' : 'Send reset link'),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
