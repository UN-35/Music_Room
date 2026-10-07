import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';
import 'package:music_room/src/playlists/playlist_api.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => <String, String>{
    'x-installation-id': 'playlist-test',
    'x-client-platform': 'android',
    'x-client-device': 'test',
    'x-client-app-version': 'test',
  };
}

void main() {
  test(
    'maps playlist mutations and deletion onto the authenticated API',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST' && request.url.path == '/v1/playlists') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'id': 'playlist-id',
              'title': 'Road trip',
              'currentRevision': 0,
            }),
            201,
          );
        }
        if (request.method == 'PATCH') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'revision': 1,
              'clientMutationId': 'mutation-id',
            }),
            200,
          );
        }
        if (request.method == 'DELETE') return http.Response('', 204);
        return http.Response('Not found', 404);
      });
      final api = PlaylistApi(
        Uri.parse('https://music-room.test'),
        _Metadata(),
        accessToken: () => 'access-token',
        refreshSession: () async => throw StateError('Unexpected refresh'),
        invalidateSession: () async {},
        client: client,
      );

      final created = await api.create('Road trip');
      final updated = await api.update(
        'playlist-id',
        baseRevision: 0,
        clientMutationId: 'mutation-id',
        title: 'Night drive',
      );
      await api.delete('playlist-id');

      expect(created['id'], 'playlist-id');
      expect(updated['revision'], 1);
      expect(requests, hasLength(3));
      expect(requests.first.headers['authorization'], 'Bearer access-token');
      expect(jsonDecode(requests.first.body), <String, Object?>{
        'title': 'Road trip',
        'visibility': 'public',
        'editPolicy': 'everyone',
      });
      expect(jsonDecode(requests[1].body), <String, Object?>{
        'baseRevision': 0,
        'clientMutationId': 'mutation-id',
        'title': 'Night drive',
      });
      expect(requests.last.method, 'DELETE');
    },
  );

  test('surfaces revision conflicts with the backend error code', () async {
    final api = PlaylistApi(
      Uri.parse('https://music-room.test'),
      _Metadata(),
      accessToken: () => 'access-token',
      refreshSession: () async => throw StateError('Unexpected refresh'),
      invalidateSession: () async {},
      client: MockClient(
        (_) async => http.Response(
          jsonEncode(<String, Object?>{
            'code': 'PLAYLIST_REVISION_CONFLICT',
            'message': 'Playlist revision is stale.',
          }),
          409,
        ),
      ),
    );

    await expectLater(
      api.moveItem(
        'playlist-id',
        'item-id',
        1,
        baseRevision: 4,
        clientMutationId: 'mutation-id',
      ),
      throwsA(
        isA<ApiFailure>()
            .having((failure) => failure.statusCode, 'statusCode', 409)
            .having(
              (failure) => failure.code,
              'code',
              'PLAYLIST_REVISION_CONFLICT',
            ),
      ),
    );
  });
}
