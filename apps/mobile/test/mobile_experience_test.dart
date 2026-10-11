import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/app.dart';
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

class _Provider implements ProviderClient {
  _Provider({this.fail = false});
  final bool fail;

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

Widget _app(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: MusicRoomTheme.light(),
  home: child,
);

void main() {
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

    await tester.tap(find.text('Everyone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Location and time').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create public event'));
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
    await tester.tap(find.text('Everyone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Location and time').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create public event'));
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

    expect(find.text('Demo Listener'), findsOneWidget);
    expect(find.text('No accepted friends yet'), findsOneWidget);
    expect(find.text('Add artist preference'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/community.png'),
    );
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

  testWidgets('music explains disconnected provider and empty devices', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(MusicDevicesScreen(api: _Provider())));
    await tester.pumpAndSettle();

    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('No playback devices'), findsOneWidget);
    expect(find.textContaining('Connect DemoProvider'), findsOneWidget);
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
          child: MusicRoomApp(authController: controller),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('home-track-vote')), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (viewport.$1 != 'wide web') {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
    });
  }
}
