import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';
import 'package:music_room/src/control/control_api.dart';
import 'package:music_room/src/control/control_realtime.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => <String, String>{
    'x-installation-id': 'control-test',
    'x-client-platform': 'android',
    'x-client-device': 'test',
    'x-client-app-version': 'test',
  };
}

void main() {
  test(
    'starts playlist using play permission on the selected shared device',
    () async {
      final api = ControlApi(
        Uri.parse('https://music-room.test'),
        _Metadata(),
        accessToken: () => 'access',
        refreshSession: () => throw const ApiFailure(message: 'unexpected'),
        invalidateSession: () async {},
        client: MockClient((request) async {
          expect(
            request.url.path,
            '/v1/control/devices/selected-device/commands',
          );
          expect(jsonDecode(request.body), {
            'type': 'play',
            'playlistId': 'playlist-id',
            'clientMutationId': 'mutation-id',
            'grantId': 'grant-id',
          });
          return http.Response('{"id":"command","status":"pending"}', 202);
        }),
      );
      final result = await api.playPlaylist(
        deviceId: 'selected-device',
        playlistId: 'playlist-id',
        clientMutationId: 'mutation-id',
        grantId: 'grant-id',
      );
      expect(result['status'], 'pending');
    },
  );

  test('uses control REST routes and sends canonical track ids', () async {
    final requests = <http.Request>[];
    final api = ControlApi(
      Uri.parse('https://music-room.test'),
      _Metadata(),
      accessToken: () => 'access',
      refreshSession: () => throw const ApiFailure(message: 'unexpected'),
      invalidateSession: () async {},
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'DELETE') return http.Response('', 204);
        if (request.method == 'GET') return http.Response('[]', 200);
        return http.Response(
          jsonEncode(<String, Object?>{
            'id': 'command-id',
            'status': 'pending',
          }),
          request.url.path.endsWith('/commands') ? 202 : 200,
        );
      }),
    );

    await api.devices();
    await api.issuedGrants();
    await api.sharedGrants();
    await api.history(deviceId: '00000000-0000-4000-8000-000000000001');
    await api.createGrant(
      deviceId: 'device-id',
      granteeUserId: 'friend-id',
      permissions: const ['play', 'pause'],
      expiresAt: '2026-11-01T00:00:00.000Z',
    );
    await api.updateGrant(
      'grant-id',
      permissions: const ['pause'],
      expiresAt: null,
    );
    await api.revokeGrant('grant-id');
    await api.submitCommand(
      deviceId: 'device-id',
      type: 'play',
      clientMutationId: 'mutation-id',
      grantId: 'grant-id',
      trackId: 'canonical-track-id',
    );

    expect(
      requests.map((request) => request.url.path),
      containsAll(<String>[
        '/v1/control/devices',
        '/v1/control/grants/issued',
        '/v1/control/grants/shared',
        '/v1/control/commands',
        '/v1/control/grants',
        '/v1/control/grants/grant-id',
        '/v1/control/devices/device-id/commands',
      ]),
    );
    final command = requests.last;
    expect(jsonDecode(command.body), <String, Object?>{
      'clientMutationId': 'mutation-id',
      'type': 'play',
      'grantId': 'grant-id',
      'trackId': 'canonical-track-id',
      'value': null,
    });
    expect(command.body, isNot(contains('providerTrackId')));
  });

  test('loads now-playing metadata from the canonical track route', () async {
    final api = ControlApi(
      Uri.parse('https://music-room.test'),
      _Metadata(),
      accessToken: () => 'access',
      refreshSession: () => throw const ApiFailure(message: 'unexpected'),
      invalidateSession: () async {},
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/catalog/tracks/current-track');
        return http.Response(
          jsonEncode({
            'id': 'current-track',
            'title': 'Blue Hour',
            'artists': ['Demo Artist'],
            'durationMs': 210000,
          }),
          200,
        );
      }),
    );
    final track = await api.track('current-track');
    expect(track['title'], 'Blue Hour');
    expect(track['artists'], ['Demo Artist']);
    expect(track['durationMs'], 210000);
  });

  test('reads live playback for the selected device', () async {
    final api = ControlApi(
      Uri.parse('https://music-room.test'),
      _Metadata(),
      accessToken: () => 'access',
      refreshSession: () => throw const ApiFailure(message: 'unexpected'),
      invalidateSession: () async {},
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(
          request.url.path,
          '/v1/control/devices/selected-device/playback',
        );
        return http.Response(
          jsonEncode({
            'id': 'selected-device',
            'playbackStatus': 'playing',
            'track': {'id': 'live-track', 'title': 'Live song'},
          }),
          200,
        );
      }),
    );
    final playback = await api.playback('selected-device');
    expect(playback['playbackStatus'], 'playing');
    expect((playback['track'] as Map)['title'], 'Live song');
  });

  test(
    'authenticated transport reuses one command body after refresh',
    () async {
      var calls = 0;
      var token = 'expired';
      final bodies = <String>[];
      final api = ControlApi(
        Uri.parse('https://music-room.test'),
        _Metadata(),
        accessToken: () => token,
        refreshSession: () async {
          token = 'fresh';
          return const AuthTokens(
            accessToken: 'fresh',
            refreshToken: 'refresh',
            expiresIn: 900,
            user: UserIdentity(
              id: 'user-id',
              email: 'user@example.test',
              emailVerified: true,
              status: 'active',
              hasPassword: true,
              googleLinked: false,
            ),
          );
        },
        invalidateSession: () async {},
        client: MockClient((request) async {
          calls += 1;
          bodies.add(request.body);
          if (calls == 1) {
            return http.Response(
              '{"code":"AUTH_ACCESS_EXPIRED","message":"expired"}',
              401,
            );
          }
          return http.Response('{"id":"command-id","status":"pending"}', 202);
        }),
      );

      await api.submitCommand(
        deviceId: 'device-id',
        type: 'pause',
        clientMutationId: 'one-mutation-id',
      );

      expect(calls, 2);
      expect(bodies.toSet(), hasLength(1));
      expect(bodies.toSet().single, contains('one-mutation-id'));
    },
  );

  test('duplicate socket event ids are ignored', () {
    final deduplicator = ControlEventDeduplicator();
    const event = <String, Object?>{'eventId': 'outbox-id'};

    expect(deduplicator.accept(event), isTrue);
    expect(deduplicator.accept(event), isFalse);
    expect(deduplicator.accept(const <String, Object?>{}), isTrue);
  });
}
