import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:music_room/src/app.dart';
import 'package:music_room/src/auth/application/auth_controller.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/control/control_api.dart';
import 'package:music_room/src/control/control_screen.dart';
import 'package:music_room/src/playlists/playlist_api.dart';
import 'package:music_room/src/playlists/playlist_screen.dart';
import 'package:music_room/src/vote_events/vote_events_api.dart';
import 'package:music_room/src/vote_events/vote_events_screen.dart';

import '../test/support/auth_fakes.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {
    'x-installation-id': 'android-integration-harness',
    'x-client-platform': 'android',
    'x-client-device': 'integration device',
    'x-client-app-version': '0.1.0+1',
    'x-request-id': '00000000-0000-4000-8000-000000000010',
  };
}

class _ControlFixture implements ControlClient {
  final List<String> submitted = [];

  @override
  Future<Map<String, Object?>> track(String id) async => {
    'id': id,
    'title': 'Demo track',
    'artists': ['Demo Artist'],
  };

  @override
  Future<Map<String, Object?>> playback(String deviceId) async =>
      (await devices()).firstWhere((row) => row['id'] == deviceId);

  @override
  Future<List<Map<String, Object?>>> devices() async => [
    {
      'id': 'demo-device',
      'ownerUserId': testUser.id,
      'providerConnectionId': 'demo-connection',
      'provider': 'demo',
      'displayName': 'Demo living room',
      'deviceType': 'speaker',
      'isAvailable': true,
      'canPlay': true,
      'playbackStatus': 'paused',
      'role': 'owner',
      'permissions': const ['play', 'pause', 'resume', 'stop', 'next'],
    },
  ];

  @override
  Future<List<Map<String, Object?>>> issuedGrants() async => [];
  @override
  Future<List<Map<String, Object?>>> sharedGrants() async => [];
  @override
  Future<List<Map<String, Object?>>> history({String? deviceId}) async => [];
  @override
  Future<List<Map<String, Object?>>> searchTracks(String query) async => [];
  @override
  Future<Map<String, Object?>> submitCommand({
    required String deviceId,
    required String type,
    required String clientMutationId,
    String? grantId,
    String? trackId,
    String? playlistId,
    int? value,
  }) async {
    submitted.add(type);
    return {
      'id': 'demo-command',
      'deviceId': deviceId,
      'commandType': type,
      'sequence': 1,
      'status': 'succeeded',
    };
  }

  @override
  Future<Map<String, Object?>> createGrant({
    required String deviceId,
    required String granteeUserId,
    required List<String> permissions,
    String? expiresAt,
  }) => throw UnimplementedError();
  @override
  Future<Map<String, Object?>> updateGrant(
    String grantId, {
    required List<String> permissions,
    String? expiresAt,
  }) => throw UnimplementedError();
  @override
  Future<void> revokeGrant(String grantId) => throw UnimplementedError();
}

VoteEventsApi _voteApi() {
  var created = false;
  return VoteEventsApi(
    Uri.parse('https://fixture.music-room.test'),
    _Metadata(),
    accessToken: () => 'fixture-access-token',
    refreshSession: () async => throw StateError('unexpected refresh'),
    invalidateSession: () async {},
    client: MockClient((request) async {
      final path = request.url.path;
      if (path == '/v1/vote-events' && request.method == 'POST') {
        created = true;
        return http.Response(
          jsonEncode({
            'id': 'fixture-event',
            'hostUserId': testUser.id,
            'title': 'Open Track Vote',
            'visibility': 'public',
            'votingPolicy': 'everyone',
          }),
          201,
        );
      }
      if (path == '/v1/vote-events') {
        return http.Response(
          jsonEncode(
            created
                ? [
                    {
                      'id': 'fixture-event',
                      'hostUserId': testUser.id,
                      'title': 'Open Track Vote',
                      'visibility': 'public',
                      'votingPolicy': 'everyone',
                    },
                  ]
                : <Object?>[],
          ),
          200,
        );
      }
      if (path.endsWith('/queue')) {
        return http.Response('{"suggestions":[],"advanceId":null}', 200);
      }
      if (path.endsWith('/invitations')) return http.Response('[]', 200);
      return http.Response('[]', 200);
    }),
  );
}

PlaylistApi _playlistApi() {
  const playlist = {
    'id': 'fixture-playlist',
    'ownerUserId': 'owner',
    'title': 'Demo collaboration',
    'description': 'A deterministic shared playlist',
    'visibility': 'public',
    'editPolicy': 'everyone',
    'canEdit': true,
    'currentRevision': 1,
    'items': [
      {
        'id': 'stable-item',
        'canonicalTrackId': 'canonical-blue-hour',
        'title': 'Blue Hour',
        'artists': ['Demo Artist'],
      },
    ],
  };
  return PlaylistApi(
    Uri.parse('https://fixture.music-room.test'),
    _Metadata(),
    accessToken: () => 'fixture-access-token',
    refreshSession: () async => throw StateError('unexpected refresh'),
    invalidateSession: () async {},
    client: MockClient((request) async {
      if (request.url.path == '/v1/playlists/mine') {
        return http.Response(jsonEncode([playlist]), 200);
      }
      if (request.url.path == '/v1/playlists/discover') {
        return http.Response('[]', 200);
      }
      if (request.url.path == '/v1/playlists/fixture-playlist') {
        return http.Response(jsonEncode(playlist), 200);
      }
      if (request.url.path.endsWith('/invitations')) {
        return http.Response('[]', 200);
      }
      return http.Response('Not found', 404);
    }),
  );
}

Future<AuthController> _controller() async {
  final controller = AuthController(
    FakeAuthApi(),
    MemorySessionStorage(),
    FakeGoogleIdentityGateway(),
  );
  await controller.restore();
  await controller.login('listener@example.com', 'fixture-password');
  return controller;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('A: Track Vote creates an evaluator-safe event', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: VoteEventsScreen(api: _voteApi(), currentUserId: testUser.id),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create-event-open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Event name'),
      'Public music room',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('create-event-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Your listening events'), findsOneWidget);
    expect(find.text('New event'), findsNothing);
  });

  testWidgets('B: Playlist opens the same stable ordered item state', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PlaylistScreen(api: _playlistApi(), currentUserId: 'owner'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demo collaboration'));
    await tester.pumpAndSettle();
    expect(find.text('Blue Hour'), findsOneWidget);
  });

  testWidgets('C: Control Delegation submits a DemoProvider command', (
    tester,
  ) async {
    final api = _ControlFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: ControlScreen(
          api: api,
          currentUserId: testUser.id,
          loadFriends: () async => [],
          playbackOnly: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('control-resume-demo-device')));
    await tester.pumpAndSettle();
    expect(api.submitted, ['resume']);
  });

  testWidgets('D: session invalidation returns the app to sign-in', (
    tester,
  ) async {
    final controller = await _controller();
    await tester.pumpWidget(
      MusicRoomApp(
        authController: controller,
        showWelcome: false,
        metadata: _Metadata(),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('home-dashboard')), findsOneWidget);
    await controller.invalidateFromTransport();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sign-in-screen')), findsOneWidget);
  });

  testWidgets('E: backend switching signs out the previous environment', (
    tester,
  ) async {
    final controller = await _controller();
    await tester.pumpWidget(
      MusicRoomApp(
        authController: controller,
        showWelcome: false,
        metadata: _Metadata(),
      ),
    );
    await tester.pump();
    await controller.changeBackendUrl('http://backend-b.test:4000');
    await tester.pumpAndSettle();
    expect(controller.baseUrl, Uri.parse('http://backend-b.test:4000'));
    expect(find.byKey(const Key('sign-in-screen')), findsOneWidget);
  });
}
