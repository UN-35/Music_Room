import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/social/social_api.dart';

class FixedMetadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    'x-client-platform': 'test',
  };
}

void main() {
  test(
    'profile transport sends auth and client metadata and preserves sections',
    () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(
          request.url,
          Uri.parse('http://localhost:3000/v1/users/me/profile'),
        );
        expect(request.headers['authorization'], 'Bearer access-token');
        expect(request.headers['x-client-platform'], 'test');
        return http.Response(
          jsonEncode({
            'id': 'user-id',
            'public': {'displayName': 'Alice', 'bio': 'Hello'},
            'friends': {'note': 'Friends'},
            'private': {'note': 'Private', 'email': 'alice@example.com'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = SocialApi(
        Uri.parse('http://localhost:3000'),
        FixedMetadata(),
        accessToken: () => 'access-token',
        refreshSession: () async => throw StateError('not expected'),
        invalidateSession: () async {},
        client: client,
      );

      final profile = await api.myProfile();

      expect((profile['public'] as Map)['displayName'], 'Alice');
      expect(profile['friends'], isNotNull);
      expect(profile['private'], isNotNull);
    },
  );

  test('search encodes query and parses public summaries', () async {
    final client = MockClient((request) async {
      expect(request.url.queryParameters['q'], 'Alice & Bob');
      return http.Response(
        '[{"id":"user-id","public":{"displayName":"Alice"}}]',
        200,
      );
    });
    final api = SocialApi(
      Uri.parse('http://localhost:3000'),
      FixedMetadata(),
      accessToken: () => 'access-token',
      refreshSession: () async => throw StateError('not expected'),
      invalidateSession: () async {},
      client: client,
    );

    final results = await api.searchUsers('Alice & Bob');

    expect(results, hasLength(1));
    expect((results.single as Map)['id'], 'user-id');
  });

  test('relationship actions use the other user ID contract', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(
        request.url,
        Uri.parse(
          'http://localhost:3000/v1/friends/requests/other-user-id/accept',
        ),
      );
      return http.Response('', 204);
    });
    final api = SocialApi(
      Uri.parse('http://localhost:3000'),
      FixedMetadata(),
      accessToken: () => 'access-token',
      refreshSession: () async => throw StateError('not expected'),
      invalidateSession: () async {},
      client: client,
    );

    await api.acceptFriend('other-user-id');
  });
}
