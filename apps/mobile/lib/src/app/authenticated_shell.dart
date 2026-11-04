import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/application/auth_controller.dart';
import '../auth/application/auth_providers.dart';
import '../auth/presentation/auth_screens.dart';
import '../auth/presentation/sessions_screen.dart';
import '../config/app_flags.dart';
import '../control/control_screen.dart';
import '../health/health_client.dart';
import '../playlists/playlist_screen.dart';
import '../providers/provider_screen.dart';
import '../social/social_screen.dart';
import '../telemetry/telemetry_providers.dart';
import '../ui/music_room_ui.dart';
import '../vote_events/vote_events_screen.dart';
import 'authenticated_services.dart';

class AuthenticatedShell extends ConsumerStatefulWidget {
  const AuthenticatedShell({super.key});

  @override
  ConsumerState<AuthenticatedShell> createState() => _AuthenticatedShellState();
}

class _AuthenticatedShellState extends ConsumerState<AuthenticatedShell> {
  static const _tabNames = ['home', 'community', 'music', 'account'];
  int _index = 0;
  final Set<int> _visited = {0};
  late final AuthenticatedServices services;

  @override
  void initState() {
    super.initState();
    services = AuthenticatedServices(ref.read(authControllerProvider));
  }

  @override
  void dispose() {
    services.dispose();
    super.dispose();
  }

  void _openVote() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'vote_events'),
      builder: (_) => VoteEventsScreen(
        api: services.voteEvents,
        currentUserId: services.auth.user!.id,
        realtime: services.voteRealtime(),
        providerApi: services.providers,
        socialApi: services.social,
      ),
    ),
  );

  void _openPlaylists() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'playlists'),
      builder: (_) => PlaylistScreen(
        api: services.playlists,
        currentUserId: services.auth.user!.id,
        socialApi: services.social,
        realtime: services.playlistRealtime(),
      ),
    ),
  );

  void _openControl() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'control'),
      builder: (_) => ControlScreen(
        api: services.control,
        currentUserId: services.auth.user!.id,
        loadFriends: () async => (await services.social.friends())
            .whereType<Map<String, Object?>>()
            .toList(),
        realtime: services.controlRealtime(),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: List.generate(
          4,
          (index) => _visited.contains(index)
              ? KeyedSubtree(
                  key: ValueKey('authenticated-tab-$index'),
                  child: switch (index) {
                    0 => HomeDashboard(
                      services: services,
                      onVote: _openVote,
                      onPlaylists: _openPlaylists,
                      onControl: _openControl,
                    ),
                    1 => CommunityScreen(api: services.social),
                    2 => MusicDevicesScreen(api: services.providers),
                    _ => AccountTab(auth: auth, services: services),
                  },
                )
              : const SizedBox.shrink(),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) {
          if (value != _index) {
            ref.read(telemetryReporterProvider)?.screenView(_tabNames[value]);
          }
          setState(() {
            _visited.add(value);
            _index = value;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Community',
          ),
          NavigationDestination(
            icon: Icon(Icons.headphones_outlined),
            selectedIcon: Icon(Icons.headphones),
            label: 'Music',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Account',
          ),
        ],
      ),
    );
  }
}

class HomeDashboard extends StatefulWidget {
  const HomeDashboard({
    required this.services,
    required this.onVote,
    required this.onPlaylists,
    required this.onControl,
    this.healthGateway,
    super.key,
  });

  final AuthenticatedServices services;
  final VoidCallback onVote;
  final VoidCallback onPlaylists;
  final VoidCallback onControl;
  final HealthGateway? healthGateway;

  @override
  State<HomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<HomeDashboard> {
  bool _checking = true;
  bool _online = false;
  bool _providerReady = false;
  int _deviceCount = 0;

  @override
  void initState() {
    super.initState();
    _checkReadiness();
  }

  Future<void> _checkReadiness() async {
    if (mounted) setState(() => _checking = true);
    try {
      await (widget.healthGateway ?? HttpHealthGateway()).check(
        widget.services.baseUrl,
      );
      final values = await Future.wait([
        widget.services.providers.connections(),
        widget.services.providers.devices(),
      ]);
      final connections = values[0];
      final devices = values[1];
      if (!mounted) return;
      setState(() {
        _online = true;
        _providerReady = connections.whereType<Map<String, Object?>>().any(
          (row) => row['status'] == 'connected',
        );
        _deviceCount = devices.length;
      });
    } on Object {
      if (mounted) setState(() => _online = false);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Music Room')),
    body: RefreshIndicator(
      onRefresh: _checkReadiness,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (!_checking && !_online)
            AppOfflineBanner(onRetry: _checkReadiness),
          AppPage(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Listen together',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                const Text(
                  'Choose a collaborative service to begin. Your account and backend session are shared across the app.',
                ),
                const SizedBox(height: AppSpacing.md),
                if (AppFlags.showDevTools)
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      AppStatusChip(
                        label: _checking
                            ? 'Checking backend'
                            : _online
                            ? 'Backend ready'
                            : 'Backend unavailable',
                        tone: _checking
                            ? AppStatusTone.neutral
                            : _online
                            ? AppStatusTone.positive
                            : AppStatusTone.negative,
                      ),
                      AppStatusChip(
                        label: _providerReady
                            ? 'DemoProvider ready'
                            : 'DemoProvider not connected',
                        tone: _providerReady
                            ? AppStatusTone.positive
                            : AppStatusTone.warning,
                      ),
                      AppStatusChip(
                        label:
                            '$_deviceCount playback device${_deviceCount == 1 ? '' : 's'}',
                      ),
                      AppStatusChip(
                        label: widget.services.auth.user?.emailVerified == true
                            ? 'Account verified'
                            : 'Verification needed',
                        tone: widget.services.auth.user?.emailVerified == true
                            ? AppStatusTone.positive
                            : AppStatusTone.warning,
                      ),
                    ],
                  ),
                const AppSectionHeader(
                  'Collaborate',
                  subtitle: 'The three required Music Room services',
                ),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth >= 900
                        ? (constraints.maxWidth - 32) / 3
                        : constraints.maxWidth >= 600
                        ? (constraints.maxWidth - 16) / 2
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.md,
                      children: [
                        SizedBox(
                          width: width,
                          child: _FeatureCard(
                            key: const Key('home-track-vote'),
                            icon: Icons.how_to_vote_outlined,
                            title: 'Track Vote',
                            message: 'Create, join, and discover live collaborative voting events.',
                            action: _online
                                ? 'Open Track Vote'
                                : 'Unavailable while offline',
                            onTap: _online ? widget.onVote : null,
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: _FeatureCard(
                            key: const Key('home-playlists'),
                            icon: Icons.queue_music_outlined,
                            title: 'Playlists',
                            message: 'Browse your playlists and edit shared track ordering together.',
                            action: _online
                                ? 'Open Playlists'
                                : 'Unavailable while offline',
                            onTap: _online ? widget.onPlaylists : null,
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: _FeatureCard(
                            key: const Key('home-control'),
                            icon: Icons.speaker_group_outlined,
                            title: 'Control',
                            message: 'Manage owned and shared devices with delegated playback control.',
                            action: _online
                                ? 'Open Control'
                                : 'Unavailable while offline',
                            onTap: _online ? widget.onControl : null,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
    required this.onTap,
    super.key,
  });
  final IconData icon;
  final String title;
  final String message;
  final String action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      borderRadius: BorderRadius.circular(AppRadii.card),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 36, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: AppSpacing.md),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppSpacing.sm),
            Text(message),
            const SizedBox(height: AppSpacing.md),
            Text(
              action,
              style: TextStyle(
                color: onTap == null
                    ? Theme.of(context).colorScheme.onSurfaceVariant
                    : Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class AccountTab extends StatelessWidget {
  const AccountTab({required this.auth, required this.services, super.key});
  final AuthController auth;
  final AuthenticatedServices services;

  @override
  Widget build(BuildContext context) {
    final user = auth.user!;
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        children: [
          AppPage(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CircleAvatar(
                  radius: 32,
                  child: Icon(Icons.person, size: 32),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  user.email,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.sm),
                const Center(
                  child: AppStatusChip(
                    label: 'Email verified',
                    tone: AppStatusTone.positive,
                  ),
                ),
                const AppSectionHeader('Security and sign-in'),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.account_circle_outlined),
                        title: const Text('Google'),
                        subtitle: Text(
                          user.googleLinked ? 'Linked' : 'Not linked',
                        ),
                        trailing: user.hasPassword
                            ? TextButton(
                                onPressed: auth.busy
                                    ? null
                                    : () => _confirmGoogleChange(
                                        context,
                                        user.googleLinked,
                                      ),
                                child: Text(
                                  user.googleLinked ? 'Unlink' : 'Link',
                                ),
                              )
                            : null,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        key: const Key('sessions-button'),
                        leading: const Icon(Icons.security_outlined),
                        title: const Text('Sessions & devices'),
                        subtitle: const Text(
                          'Review and revoke signed-in devices',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            settings: const RouteSettings(name: 'sessions'),
                            builder: (_) => SessionsScreen(
                              api: services.sessions,
                              logoutCurrent: auth.logout,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (AppFlags.showDevTools) ...[
                  const AppSectionHeader('App environment'),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.dns_outlined),
                      title: const Text('Backend settings'),
                      subtitle: Text(
                        auth.baseUrl.toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          settings: const RouteSettings(
                            name: 'backend_settings',
                          ),
                          builder: (_) => const BackendSettingsScreen(),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.lg),
                OutlinedButton.icon(
                  key: const Key('logout-button'),
                  onPressed: auth.busy ? null : auth.logout,
                  icon: const Icon(Icons.logout),
                  label: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmGoogleChange(BuildContext context, bool unlink) async {
    final password = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(unlink ? 'Unlink Google' : 'Link Google'),
        content: SingleChildScrollView(
          child: TextField(
            controller: password,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Confirm current password',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(unlink ? 'Unlink' : 'Continue'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      if (unlink) {
        await auth.unlinkGoogle(password.text);
      } else {
        await auth.linkGoogle(password.text);
      }
    }
    password.dispose();
  }
}
