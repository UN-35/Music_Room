import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/application/auth_providers.dart';
import '../auth/data/client_metadata.dart';
import '../auth/presentation/auth_screens.dart';
import '../auth/presentation/sessions_screen.dart';
import '../control/control_realtime.dart';
import '../control/control_screen.dart';
import '../playlists/playlist_realtime.dart';
import '../playlists/playlist_screen.dart';
import '../providers/provider_screen.dart';
import '../social/social_screen.dart';
import '../telemetry/telemetry_providers.dart';
import '../ui/music_room_ui.dart';
import '../ui/app_colors.dart';
import '../vote_events/vote_events_realtime.dart';
import '../vote_events/vote_events_screen.dart';
import 'account_tab.dart';
import 'authenticated_chrome.dart';
import 'authenticated_scaffold.dart';
import 'authenticated_services.dart';
import 'home_dashboard.dart';
import 'instant_material_page_route.dart';
import 'music_room_bottom_bar.dart';
import 'settings_screen.dart';

class AuthenticatedShell extends ConsumerStatefulWidget {
  const AuthenticatedShell({this.metadata, super.key});

  final ClientMetadataProvider? metadata;

  @override
  ConsumerState<AuthenticatedShell> createState() => _AuthenticatedShellState();
}

class _AuthenticatedShellState extends ConsumerState<AuthenticatedShell>
    implements MusicRoomSectionNavigator {
  static const _tabNames = ['home', 'events', 'playlists', 'devices'];
  static const _tabTitles = ['Home', 'Events', 'Playlists', 'Devices'];
  static const _tabsRoute = 'tabs';
  static const _sectionRoutes = {
    MusicRoomSection.profile: 'profile',
    MusicRoomSection.friends: 'friends',
    MusicRoomSection.subscription: 'subscription',
    MusicRoomSection.settings: 'settings',
  };
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _innerNavigatorKey = GlobalKey<NavigatorState>();
  final _friendsKey = GlobalKey<CommunityScreenState>();
  final _profileKey = GlobalKey<AccountTabState>();
  final _homeKey = GlobalKey<HomeDashboardState>();
  final _eventsKey = GlobalKey<VoteEventsScreenState>();
  final _playlistsKey = GlobalKey<PlaylistScreenState>();
  static final _instantTransitions = PageTransitionsTheme(
    builders: {
      for (final platform in TargetPlatform.values)
        platform: const _InstantPageTransitionsBuilder(),
    },
  );
  final Set<int> _visited = {0};
  late final AuthenticatedServices services;
  late final VoteEventsRealtime _voteRealtime;
  late final PlaylistRealtime _playlistRealtime;
  late final ControlRealtime _controlRealtime;
  late final _ShellRouteObserver _routeObserver;
  int _index = 0;
  String _routeName = _tabsRoute;
  bool _eventCreateView = false;
  bool _playlistCreateView = false;
  bool _playlistDetailView = false;
  bool _eventDetailView = false;

  @override
  void initState() {
    super.initState();
    services = AuthenticatedServices(
      ref.read(authControllerProvider),
      metadata: widget.metadata,
    );
    _voteRealtime = services.voteRealtime();
    _playlistRealtime = services.playlistRealtime();
    _controlRealtime = services.controlRealtime();
    _routeObserver = _ShellRouteObserver(_handleRouteChanged);
  }

  @override
  void dispose() {
    services.dispose();
    super.dispose();
  }

  void _handleRouteChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final name = _routeObserver.currentName;
      if (_routeName != name) setState(() => _routeName = name);
    });
  }

  void _selectTab(int value) {
    if (value != 0) _homeKey.currentState?.dismissProfileReminder();
    if (value == 0) _homeKey.currentState?.reload();
    if (value != _index) {
      ref.read(telemetryReporterProvider)?.screenView(_tabNames[value]);
    }
    setState(() {
      _visited.add(value);
      _index = value;
      _routeName = _tabsRoute;
    });
  }

  void _openDrawer() => _scaffoldKey.currentState?.openDrawer();

  void _closeDrawer() => _scaffoldKey.currentState?.closeDrawer();

  void _fromDrawer(VoidCallback action) {
    _closeDrawer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) action();
    });
  }

  @override
  void openSection(MusicRoomSection section) {
    _homeKey.currentState?.dismissProfileReminder();
    _playlistsKey.currentState?.closeCreateView();
    _playlistsKey.currentState?.closeDetailView();
    _eventsKey.currentState?.closeCreateView();
    _eventsKey.currentState?.closeEventView();
    final navigator = _innerNavigatorKey.currentState;
    if (navigator == null) return;
    navigator.popUntil((route) => route.isFirst);
    navigator.pushNamed(_sectionRoutes[section]!);
  }

  @override
  void openTab(int index) {
    _playlistsKey.currentState?.closeCreateView();
    _playlistsKey.currentState?.closeDetailView();
    _eventsKey.currentState?.closeCreateView();
    _eventsKey.currentState?.closeEventView();
    _innerNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    _selectTab(index);
  }

  void _logout() {
    _closeDrawer();
    services.auth.logout();
  }

  void _openPreferences() {
    openSection(MusicRoomSection.profile);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _profileKey.currentState?.openPreferences();
    });
  }

  void _openProfile() => openSection(MusicRoomSection.profile);

  Future<List<String>> _missingProfileFields() async {
    final profile = await services.social.myProfile();
    final public = profile['public'] as Map<String, Object?>? ?? {};
    final friends = profile['friends'] as Map<String, Object?>? ?? {};
    final private = profile['private'] as Map<String, Object?>? ?? {};
    final missing = <String>[];
    if ((public['bio'] as String? ?? '').trim().isEmpty) missing.add('bio');
    if ((friends['note'] as String? ?? '').trim().isEmpty) {
      missing.add('friends note');
    }
    if ((private['note'] as String? ?? '').trim().isEmpty) {
      missing.add('private note');
    }
    return missing;
  }

  Future<HomeMetrics> _loadHomeMetrics() async {
    final results = await Future.wait<Object>([
      services.voteEvents.events(),
      services.playlists.mine(),
      services.social.friends(),
      services.providers.devices(),
    ]);
    return HomeMetrics(
      events: (results[0] as List<Object?>).length,
      playlists: (results[1] as List<Map<String, Object?>>).length,
      friends: (results[2] as List<Object?>).length,
      devices: (results[3] as List<Object?>).length,
    );
  }

  MusicRoomSection? get _selectedSection => switch (_routeName) {
    'profile' => MusicRoomSection.profile,
    'friends' => MusicRoomSection.friends,
    'subscription' => MusicRoomSection.subscription,
    'settings' ||
    'sessions' ||
    'music_devices' ||
    'backend_settings' => MusicRoomSection.settings,
    _ => null,
  };

  String get _title => _routeName == _tabsRoute && _playlistCreateView
      ? 'New playlist'
      : _routeName == _tabsRoute && _playlistDetailView
      ? _playlistsKey.currentState?.selectedPlaylistTitle ?? 'Playlist'
      : _routeName == _tabsRoute && _eventCreateView
      ? 'New event'
      : _routeName == _tabsRoute && _eventDetailView
      ? _eventsKey.currentState?.selectedEventTitle ?? 'Event'
      : switch (_routeName) {
          'profile' => 'Profile',
          'friends' => 'Friends',
          'subscription' => 'Subscription',
          'settings' => 'Settings',
          'sessions' => 'Sessions & devices',
          'music_devices' => 'Music and devices',
          'backend_settings' => 'Backend settings',
          'change_password' => 'Change password',
          'faq' => 'FAQ',
          'about' => 'About us',
          _ => _tabTitles[_index],
        };

  Route<dynamic> _onGenerateRoute(RouteSettings settings) {
    final route = switch (settings.name) {
      'profile' => InstantMaterialPageRoute<void>(
        settings: settings,
        builder: (_) => AccountTab(
          key: _profileKey,
          auth: services.auth,
          services: services,
          title: 'Profile',
          navigator: this,
          embedded: true,
        ),
      ),
      'friends' => InstantMaterialPageRoute<void>(
        settings: settings,
        builder: (_) => CommunityScreen(
          key: _friendsKey,
          api: services.social,
          title: 'Friends',
          auth: services.auth,
          navigator: this,
          embedded: true,
        ),
      ),
      'subscription' => InstantMaterialPageRoute<void>(
        settings: settings,
        builder: (_) => MusicRoomSubscriptionScreen(
          auth: services.auth,
          navigator: this,
          embedded: true,
        ),
      ),
      'settings' => InstantMaterialPageRoute<void>(
        settings: settings,
        builder: (_) => MusicRoomSettingsScreen(
          auth: services.auth,
          services: services,
          navigator: this,
          embedded: true,
        ),
      ),
      'sessions' => InstantMaterialPageRoute<void>(
        settings: settings,
        builder: (_) => SessionsScreen(
          api: services.sessions,
          logoutCurrent: services.auth.logout,
          auth: services.auth,
          navigator: this,
          embedded: true,
        ),
      ),
      'music_devices' => InstantMaterialPageRoute<void>(
        settings: settings,
        builder: (_) => MusicDevicesScreen(
          api: services.providers,
          auth: services.auth,
          navigator: this,
          embedded: true,
        ),
      ),
      'backend_settings' => InstantMaterialPageRoute<void>(
        settings: settings,
        builder: (_) => BackendSettingsScreen(navigator: this, embedded: true),
      ),
      _ => InstantMaterialPageRoute<void>(
        settings: const RouteSettings(name: _tabsRoute),
        builder: (_) => _tabsBody(),
      ),
    };
    return route;
  }

  Widget _tabsBody() => IndexedStack(
    index: _index,
    children: List.generate(
      4,
      (index) => _visited.contains(index)
          ? KeyedSubtree(
              key: ValueKey('authenticated-tab-$index'),
              child: switch (index) {
                0 => HomeDashboard(
                  key: _homeKey,
                  loadMetrics: _loadHomeMetrics,
                  onCreateEvent: () => _selectTab(1),
                  onSetPreferences: _openPreferences,
                  loadMissingProfileFields: _missingProfileFields,
                  onCompleteProfile: _openProfile,
                  isActive: () => _index == 0 && _routeName == _tabsRoute,
                ),
                1 => VoteEventsScreen(
                  key: _eventsKey,
                  api: services.voteEvents,
                  currentUserId: services.auth.user!.id,
                  realtime: _voteRealtime,
                  providerApi: services.providers,
                  socialApi: services.social,
                  onCreateViewChanged: (creating) {
                    setState(() => _eventCreateView = creating);
                  },
                  onEventViewChanged: (showing) {
                    setState(() => _eventDetailView = showing);
                  },
                  showAppBar: false,
                ),
                2 => PlaylistScreen(
                  key: _playlistsKey,
                  onDetailViewChanged: (showing) {
                    setState(() => _playlistDetailView = showing);
                  },
                  onCreateViewChanged: (creating) {
                    setState(() => _playlistCreateView = creating);
                  },
                  api: services.playlists,
                  currentUserId: services.auth.user!.id,
                  socialApi: services.social,
                  realtime: _playlistRealtime,
                  showAppBar: false,
                ),
                _ => ControlScreen(
                  api: services.control,
                  currentUserId: services.auth.user!.id,
                  loadFriends: () async => (await services.social.friends())
                      .whereType<Map<String, Object?>>()
                      .toList(),
                  realtime: _controlRealtime,
                  showAppBar: false,
                ),
              },
            )
          : const SizedBox.shrink(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final atRoot =
        _routeName == _tabsRoute &&
        !_eventCreateView &&
        !_eventDetailView &&
        !_playlistCreateView &&
        !_playlistDetailView;
    final isMainView = atRoot || _sectionRoutes.values.contains(_routeName);
    return PopScope(
      canPop: atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_playlistCreateView) {
            _playlistsKey.currentState?.closeCreateView();
          } else if (_playlistDetailView) {
            _playlistsKey.currentState?.closeDetailView();
          } else if (_eventCreateView) {
            _eventsKey.currentState?.closeCreateView();
          } else if (_eventDetailView) {
            _eventsKey.currentState?.closeEventView();
          } else {
            _innerNavigatorKey.currentState?.maybePop();
          }
        }
      },
      child: Scaffold(
        key: _scaffoldKey,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: isMainView
              ? null
              : BackButton(
                  onPressed: () {
                    if (_playlistCreateView) {
                      _playlistsKey.currentState?.closeCreateView();
                    } else if (_playlistDetailView) {
                      _playlistsKey.currentState?.closeDetailView();
                    } else if (_eventCreateView) {
                      _eventsKey.currentState?.closeCreateView();
                    } else if (_eventDetailView) {
                      _eventsKey.currentState?.closeEventView();
                    } else {
                      _innerNavigatorKey.currentState?.maybePop();
                    }
                  },
                ),
          title: Text(_title),
          actions: [
            if (_eventDetailView &&
                _eventsKey.currentState?.isCurrentUserEventHost == true)
              PopupMenuButton<String>(
                color: AppColors.surface,
                tooltip: 'Event options',
                onSelected: (value) {
                  if (value == 'edit')
                    _eventsKey.currentState?.editSelectedEvent();
                  if (value == 'delete')
                    _eventsKey.currentState?.deleteSelectedEvent();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit event')),
                  PopupMenuItem(value: 'delete', child: Text('Delete event')),
                ],
              ),
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: MusicRoomAvatarButton(onPressed: _openDrawer),
            ),
          ],
        ),
        drawer: MusicRoomProfileDrawer(
          auth: auth,
          selected: _selectedSection,
          onSelect: (section) => _fromDrawer(() => openSection(section)),
          onLogout: _logout,
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: _eventCreateView,
              child: Theme(
                data: Theme.of(context)
                    .copyWith(pageTransitionsTheme: _instantTransitions),
                child: Navigator(
                  key: _innerNavigatorKey,
                  observers: [_routeObserver],
                  initialRoute: _tabsRoute,
                  onGenerateRoute: _onGenerateRoute,
                ),
              ),
            ),
            if (_eventCreateView)
              _eventsKey.currentState?.createEventPage() ??
                  const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: MusicRoomBottomBar(
          selectedIndex: atRoot ? _index : -1,
          onSelected: openTab,
        ),
      ),
    );
  }
}

class _InstantPageTransitionsBuilder extends PageTransitionsBuilder {
  const _InstantPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

class _ShellRouteObserver extends NavigatorObserver {
  _ShellRouteObserver(this.onChanged);

  final VoidCallback onChanged;
  final List<String> _names = [];

  String get currentName =>
      _names.isEmpty ? _AuthenticatedShellState._tabsRoute : _names.last;

  void _changed() => onChanged();

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _names.add(route.settings.name ?? '');
    _changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_names.isNotEmpty) _names.removeLast();
    _changed();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _names.remove(route.settings.name ?? '');
    _changed();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (_names.isNotEmpty && oldRoute != null) {
      final index = _names.lastIndexOf(oldRoute.settings.name ?? '');
      if (index >= 0) _names[index] = newRoute?.settings.name ?? '';
    }
    _changed();
  }
}
