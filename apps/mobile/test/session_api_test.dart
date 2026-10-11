import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/data/session_api.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {
    'x-installation-id': 'session-api-test',
    'x-client-platform': 'android',
    'x-client-device': 'test-device',
    'x-client-app-version': '0.1.0-test',
    'x-request-id': 'session-request',
  };
}

void main() {
  test(
    'lists typed sessions and uses shared auth/metadata transport',
    () async {
      final api = SessionApi(
        Uri.parse('https://music-room.test'),
        _Metadata(),
        accessToken: () => 'access-token',
        refreshSession: () async => throw StateError('unexpected refresh'),
        invalidateSession: () async {},
        client: MockClient((request) async {
          expect(request.url.path, '/v1/auth/sessions');
          expect(request.headers['authorization'], 'Bearer access-token');
          expect(request.headers['x-installation-id'], 'session-api-test');
          return http.Response(
            jsonEncode({
              'sessions': [
                {
                  'id': 'session-id',
                  'installationId': 'session-api-test',
                  'platform': 'android',
                  'device': 'Pixel',
                  'appVersion': '0.1.0',
                  'createdAt': '2026-10-01T10:00:00.000Z',
                  'lastUsedAt': '2026-10-02T10:00:00.000Z',
                  'expiresAt': '2026-11-01T10:00:00.000Z',
                  'revokedAt': null,
                  'current': true,
                  'status': 'active',
                },
              ],
            }),
            200,
          );
        }),
      );

      final sessions = await api.list();

      expect(sessions.single.current, isTrue);
      expect(sessions.single.status, UserSessionStatus.active);
      expect(sessions.single.device, 'Pixel');
    },
  );

  test(
    'revokes one session and all other sessions through intended endpoints',
    () async {
      final requests = <http.Request>[];
      final api = SessionApi(
        Uri.parse('https://music-room.test'),
        _Metadata(),
        accessToken: () => 'access-token',
        refreshSession: () async => throw StateError('unexpected refresh'),
        invalidateSession: () async {},
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('revoke-others')) {
            return http.Response('{"revokedCount":2}', 200);
          }
          return http.Response('', 204);
        }),
      );

      await api.revoke('remote-id');
      expect(await api.revokeOthers(), 2);

      expect(requests.map((request) => request.method), ['DELETE', 'POST']);
      expect(requests[0].url.path, '/v1/auth/sessions/remote-id');
      expect(requests[1].url.path, '/v1/auth/sessions/revoke-others');
    },
  );
}
