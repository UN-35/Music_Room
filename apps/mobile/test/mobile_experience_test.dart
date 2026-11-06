import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/app.dart';
import 'package:music_room/src/app/account_tab.dart';
import 'package:music_room/src/app/authenticated_scaffold.dart';
import 'package:music_room/src/app/authenticated_services.dart';
import 'package:music_room/src/auth/application/auth_controller.dart';
import 'package:music_room/src/auth/application/auth_providers.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/presentation/auth_screens.dart';
import 'package:music_room/src/health/health_client.dart';
import 'package:music_room/src/providers/provider_api.dart';
import 'package:music_room/src/providers/provider_screen.dart';
import 'package:music_room/src/social/social_api.dart';
import 'package:music_room/src/social/social_screen.dart';
import 'package:music_room/src/ui/app_colors.dart';
import 'package:music_room/src/ui/music_room_ui.dart';
import 'package:music_room/src/vote_events/location_provider.dart';
import 'package:music_room/src/vote_events/vote_events_api.dart';
import 'package:music_room/src/vote_events/vote_events_screen.dart';

import 'support/auth_fakes.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {
    'x-installation-id': 'mobile-experience-test',
    'x-client-platform': 'android',
    'x-client-device': 'Test phone',
    'x-client-app-version': '0.1.0+1',
    'x-request-id': '00000000-0000-4000-8000-000000000001',
  };
}

class _Health implements HealthGateway {
  Uri? checked;

  @override
  Future<HealthSnapshot> check(Uri baseUrl) async {
    checked = baseUrl;
    return const HealthSnapshot(
      service: 'music-room-api',
      status: 'ready',
      version: '0.1.0',
    );
  }
}

class _Social implements SocialClient {
  _Social({this.fail = false});
  final bool fail;

  Future<T> _value<T>(T value) async {
    if (fail) throw Exception('database internals must not be displayed');
    return value;
  }

  @override
  Future<Map<String, Object?>> myProfile() => _value({
    'public': {'displayName': 'Demo Listener', 'bio': 'Ready to collaborate'},
    'friends': {'note': ''},
  });
  @override
  Future<Map<String, Object?>> profile(String id) => myProfile();
  @override
  Future<Map<String, Object?>> updateProfile(Map<String, String> body) =>
      myProfile();
  @override
  Future<Map<String, Object?>> preferences() => _value({
    'artists': <Object?>[],
    'genres': <Object?>[],
    'tracks': <Object?>[],
  });
  @override
  Future<Map<String, Object?>> addPreference(String kind, String value) =>
      preferences();
  @override
  Future<Map<String, Object?>> removePreference(String kind, String value) =>
      preferences();
  @override
  Future<List<Object?>> discovery() => _value(<Object?>[]);
  @override
  Future<List<Object?>> friends() => _value(<Object?>[]);
  @override
  Future<List<Object?>> incomingRequests() => _value(<Object?>[]);
  @override
  Future<List<Object?>> outgoingRequests() => _value(<Object?>[]);
  @override
  Future<List<Object?>> blockedUsers() => _value(<Object?>[]);
  @override
  Future<List<Object?>> searchUsers(String query) => _value(<Object?>[]);
  @override
  Future<void> requestFriend(String id) async {}
  @override
  Future<void> acceptFriend(String id) async {}
  @override
  Future<void> rejectFriend(String id) async {}
  @override
  Future<void> cancelFriend(String id) async {}
  @override
  Future<void> removeFriend(String id) async {}
  @override
  Future<void> block(String id) async {}
  @override
  Future<void> unblock(String id) async {}
}

class _EditableSocial extends _Social {
  final profileData = <String, Object?>{
    'public': <String, Object?>{
      'displayName': 'Demo Listener',
      'bio': 'Old bio',
    },
    'friends': <String, Object?>{'note': ''},
    'private': <String, Object?>{'note': ''},
  };
  final preferenceData = <String, Object?>{
    'artists': <String>[],
    'genres': <String>[],
    'tracks': <String>[],
  };
  Map<String, String>? savedFields;
  final added = <String>[];

  @override
  Future<Map<String, Object?>> myProfile() async => profileData;
  @override
  Future<Map<String, Object?>> preferences() async => preferenceData;
  @override
  Future<Map<String, Object?>> updateProfile(Map<String, String> body) async {
    savedFields = body;
    final public = profileData['public'] as Map<String, Object?>;
    if (body['publicDisplayName'] != null) {
      public['displayName'] = body['publicDisplayName'];
    }
    if (body['publicBio'] != null) public['bio'] = body['publicBio'];
    return profileData;
  }

  @override
  Future<Map<String, Object?>> addPreference(String kind, String value) async {
    added.add('$kind:$value');
    (preferenceData['${kind}s'] as List<String>).add(value);
    return preferenceData;
  }
}

class _FriendsSocial extends _Social {
  @override
  Future<List<Object?>> friends() async => [
    {
      'otherUserId': 'friend-1',
      'user': {
        'public': {'displayName': 'Samira'},
      },
    },
  ];

  @override
  Future<List<Object?>> incomingRequests() async => [
    {
      'otherUserId': 'request-1',
      'user': {
        'public': {'displayName': 'Youssef'},
      },
    },
  ];
}

class _SearchSocial extends _Social {
  final queries = <String>[];
  final requests = <String>[];

  @override
  Future<List<Object?>> searchUsers(String query) async {
    queries.add(query);
    return [
      {
        'id': 'listener-1',
        'public': {'displayName': 'Alice', 'bio': 'Loves jazz'},
      },
    ];
  }

  @override
  Future<void> requestFriend(String id) async => requests.add(id);
}

class _SectionNavigator implements MusicRoomSectionNavigator {
  @override
  void openSection(MusicRoomSection section) {}
  @override
  void openTab(int index) {}
}

class _Provider implements ProviderClient {
  _Provider({
    this.fail = false,
    this.provider = 'demo',
    this.configured = true,
  });
  final bool fail;
  final String provider;
  final bool configured;

  @override
  Future<Map<String, Object?>> configuration() =>
      _value({'provider': provider, 'configured': configured});
  @override
  Future<Map<String, Object?>> authorizeSpotify() =>
      _value({'authorizationUrl': 'https://accounts.spotify.com/authorize'});

  Future<T> _value<T>(T value) async {
    if (fail) throw Exception('raw provider exception');
    return value;
  }

  @override
  Future<Map<String, Object?>> installation() => _value({'id': 'install'});
  @override
  Future<List<Object?>> installations() => _value(<Object?>[
    {'id': 'install'},
  ]);
  @override
  Future<List<Object?>> connections() => _value(<Object?>[]);
  @override
  Future<Map<String, Object?>> connectDemo() =>
      _value({'id': 'connection', 'status': 'connected'});
  @override
  Future<void> disconnect(String connectionId) async {}
  @override
  Future<List<Object?>> searchTracks(String query) => _value(<Object?>[]);
  @override
  Future<List<Object?>> syncDevices(String connectionId) => _value(<Object?>[]);
  @override
  Future<List<Object?>> devices() => _value(<Object?>[]);
  @override
  Future<Map<String, Object?>> command(
    String deviceId,
    String action, {
    String? trackId,
  }) => _value({'id': deviceId});
}

class _Location implements CurrentLocationProvider {
  _Location(this.problem);
  final LocationAccessProblem problem;
  int requests = 0;

  @override
  Future<Map<String, Object?>> current() async {
    requests++;
    throw LocationAccessException(problem);
  }
}

VoteEventsApi _voteApi() => VoteEventsApi(
  Uri.parse('https://fixture.music-room.test'),
  _Metadata(),
  accessToken: () => 'access-token',
  refreshSession: () async => throw StateError('unexpected refresh'),
  invalidateSession: () async {},
  client: MockClient((request) async {
    if (request.url.path == '/v1/vote-events') {
      return http.Response(jsonEncode(<Object?>[]), 200);
    }
    return http.Response('[]', 200);
  }),
);

Future<AuthController> _authenticatedController({
  FakeAuthApi? api,
  MemorySessionStorage? storage,
}) async {
  final controller = AuthController(
    api ?? FakeAuthApi(),
    storage ?? MemorySessionStorage(),
    FakeGoogleIdentityGateway(),
  );
  await controller.restore();
  await controller.login('listener@example.com', 'safe-password');
  return controller;
}

Widget _app(Widget child) {
  AppColors.useLight = true;
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: MusicRoomTheme.light(),
    home: child,
  );
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('location problems have distinct, nonfatal guidance', () {
    expect(
      locationAccessMessage(LocationAccessProblem.servicesDisabled),
      contains('services are turned off'),
    );
    expect(
      locationAccessMessage(LocationAccessProblem.denied),
      contains('Other Music Room features remain available'),
    );
    expect(
      locationAccessMessage(LocationAccessProblem.permanentlyDenied),
      contains('system settings'),
    );
  });

  testWidgets('location is requested only after an action rationale', (
    tester,
  ) async {
    final location = _Location(LocationAccessProblem.denied);
    await tester.pumpWidget(
      _app(
        VoteEventsScreen(
          api: _voteApi(),
          currentUserId: 'listener',
          locationProvider: location,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(location.requests, 0);

    await tester.tap(find.byKey(const Key('create-event-open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Event name'),
      'Nearby music',
    );
    await tester.tap(find.text('Place & time'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-event-submit')));
    await tester.pumpAndSettle();

    expect(find.text('Use your location?'), findsOneWidget);
    expect(location.requests, 0);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(location.requests, 0);
    expect(find.textContaining('non-location features'), findsOneWidget);
  });

  testWidgets('permanent location denial offers system settings guidance', (
    tester,
  ) async {
    final location = _Location(LocationAccessProblem.permanentlyDenied);
    await tester.pumpWidget(
      _app(
        VoteEventsScreen(
          api: _voteApi(),
          currentUserId: 'listener',
          locationProvider: location,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-event-open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Event name'),
      'Nearby music',
    );
    await tester.tap(find.text('Place & time'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-event-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(location.requests, 1);
    expect(find.text('Open settings'), findsOneWidget);
    expect(find.textContaining('system settings'), findsOneWidget);
  });

  testWidgets('community renders a useful empty state', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(CommunityScreen(api: _Social())));
    await tester.pumpAndSettle();

    expect(find.text('No new requests'), findsOneWidget);
    expect(find.text('No accepted friends yet'), findsOneWidget);
    expect(find.text('Add a friend'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/community.png'),
    );
  });

  testWidgets('friends and requests fit a narrow phone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(CommunityScreen(api: _FriendsSocial())));
    await tester.pumpAndSettle();

    expect(find.text('Youssef'), findsOneWidget);
    expect(find.text('Accept'), findsOneWidget);
    expect(find.text('Samira'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('add friend searches live inside the dialog', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final social = _SearchSocial();
    await tester.pumpWidget(_app(CommunityScreen(api: social)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('user-search')), findsNothing);
    await tester.tap(find.byKey(const Key('friends-add')));
    await tester.pumpAndSettle();
    expect(find.text('Search'), findsNothing);
    await tester.enterText(
      find.byKey(const Key('friend-search-input')),
      'alice',
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(social.queries, ['alice']);
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Loves jazz'), findsOneWidget);
    await tester.tap(find.byTooltip('Send friend request'));
    await tester.pumpAndSettle();
    expect(social.requests, ['listener-1']);
    expect(find.byTooltip('Close search'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile saves inline details and staged music preferences', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = await _authenticatedController();
    final services = AuthenticatedServices(controller, metadata: _Metadata());
    addTearDown(services.dispose);
    final social = _EditableSocial();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: AccountTab(
            auth: controller,
            services: services,
            navigator: _SectionNavigator(),
            socialApi: social,
            embedded: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    FilledButton saveButton() =>
        tester.widget<FilledButton>(find.byKey(const Key('profile-save')));
    expect(saveButton().onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('profile-display-name')),
      'Alex Martin',
    );
    await tester.pump();
    expect(saveButton().onPressed, isNotNull);
    await tester.scrollUntilVisible(
      find.byKey(const Key('profile-preference-input')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Genres'));
    await tester.enterText(
      find.byKey(const Key('profile-preference-input')),
      'House',
    );
    await tester.tap(find.byKey(const Key('profile-add-preference')));
    await tester.pump();
    expect(find.text('House'), findsOneWidget);
    await tester.tap(find.byKey(const Key('profile-save')));
    await tester.pumpAndSettle();

    expect(social.savedFields, {'publicDisplayName': 'Alex Martin'});
    expect(social.added, ['genre:House']);
    expect(saveButton().onPressed, isNull);
  });

  testWidgets(
    'community redacts unexpected backend failures and offers retry',
    (tester) async {
      await tester.pumpWidget(_app(CommunityScreen(api: _Social(fail: true))));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      expect(find.textContaining('database internals'), findsNothing);
      expect(find.textContaining('try again'), findsOneWidget);
    },
  );

  testWidgets(
    'Spotify setup disables connection until server credentials exist',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _app(
          MusicDevicesScreen(
            api: _Provider(provider: 'spotify', configured: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Spotify'), findsOneWidget);
      expect(find.textContaining('setup is not complete'), findsOneWidget);
      final button = find.ancestor(
        of: find.text('Connect Spotify'),
        matching: find.byType(OutlinedButton),
      );
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      expect(find.textContaining('DemoProvider'), findsNothing);
    },
  );

  testWidgets('provider settings only show the provider connection', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(MusicDevicesScreen(api: _Provider())));
    await tester.pumpAndSettle();

    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Playback devices'), findsNothing);
    expect(find.text('This app'), findsNothing);
    expect(find.text('Connect provider'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/music_devices.png'),
    );
  });

  testWidgets('Track Vote empty-state visual baseline', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _app(VoteEventsScreen(api: _voteApi(), currentUserId: 'listener')),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/track_vote.png'),
    );
  });

  testWidgets('music does not expose raw provider exceptions', (tester) async {
    await tester.pumpWidget(
      _app(MusicDevicesScreen(api: _Provider(fail: true))),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('raw provider exception'), findsNothing);
    expect(find.textContaining('try again'), findsOneWidget);
  });

  testWidgets('common connected-app states have text and actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: ListView(
            children: [
              const AppLoadingState(label: 'Loading playlists…'),
              const AppEmptyState(
                icon: Icons.queue_music,
                title: 'No playlists',
                message: 'Create one to start collaborating.',
              ),
              AppErrorState(message: 'Backend unavailable', onRetry: () {}),
              AppOfflineBanner(onRetry: () {}),
              const RealtimeStatusBanner(state: RealtimeViewState.reconnecting),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Loading playlists…'), findsOneWidget);
    expect(find.text('No playlists'), findsOneWidget);
    expect(find.text('Retry'), findsNWidgets(2));
    expect(find.text('Reconnecting…'), findsOneWidget);
  });

  testWidgets('backend candidate must pass health check before switching', (
    tester,
  ) async {
    final api = FakeAuthApi();
    final controller = await _authenticatedController(api: api);
    final health = _Health();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authControllerProvider.overrideWith((ref) => controller)],
        child: MaterialApp(
          theme: MusicRoomTheme.light(),
          home: BackendSettingsScreen(healthGateway: health),
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const Key('backend-url')),
      'http://backend-b.test:4000',
    );
    await tester.tap(find.text('Use this backend'));
    await tester.pump();
    expect(
      find.text('Check this backend successfully before applying it.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Check connection'));
    await tester.pumpAndSettle();
    expect(health.checked, Uri.parse('http://backend-b.test:4000'));
    expect(find.textContaining('music-room-api'), findsOneWidget);
    await tester.tap(find.text('Use this backend'));
    await tester.pumpAndSettle();
    expect(find.text('Change backend?'), findsOneWidget);
    await tester.tap(find.text('Change and sign out'));
    await tester.pumpAndSettle();

    expect(controller.baseUrl, Uri.parse('http://backend-b.test:4000'));
    expect(controller.user, isNull);
  });

  testWidgets('backend switch replaces one shared REST/realtime composition', (
    tester,
  ) async {
    final api = FakeAuthApi();
    final controller = await _authenticatedController(api: api);
    final oldServices = AuthenticatedServices(
      controller,
      metadata: _Metadata(),
    );
    final oldVoteRealtime = oldServices.voteRealtime();
    expect(oldVoteRealtime.baseUrl, Uri.parse('http://10.0.2.2:3000'));

    await controller.changeBackendUrl('http://backend-b.test:4000');
    oldServices.dispose();
    final newServices = AuthenticatedServices(
      controller,
      metadata: _Metadata(),
    );

    expect(oldServices.isDisposed, isTrue);
    expect(newServices.social.baseUrl, Uri.parse('http://backend-b.test:4000'));
    expect(
      newServices.voteRealtime().baseUrl,
      Uri.parse('http://backend-b.test:4000'),
    );
    newServices.dispose();
  });

  for (final viewport in <(String, Size, double)>[
    ('small phone', const Size(320, 640), 1),
    ('common Android', const Size(412, 915), 1),
    ('enlarged text', const Size(360, 800), 1.8),
    ('wide web', const Size(1280, 900), 1),
  ]) {
    testWidgets('authenticated shell fits ${viewport.$1}', (tester) async {
      tester.view.physicalSize = viewport.$2;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = await _authenticatedController();

      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(viewport.$3)),
          child: MusicRoomApp(
            authController: controller,
            showWelcome: false,
            metadata: _Metadata(),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('home-dashboard')), findsOneWidget);
      expect(find.text('Home'), findsWidgets);
      expect(find.text('Events'), findsOneWidget);
      expect(find.text('Playlists'), findsWidgets);
      expect(find.text('Devices'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (viewport.$1 != 'wide web') {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
    });
  }
}
