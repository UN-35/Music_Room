import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/auth_api.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/data/session_api.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';
import 'package:music_room/src/control/control_api.dart';
import 'package:music_room/src/playlists/playlist_api.dart';
import 'package:music_room/src/providers/provider_api.dart';
import 'package:music_room/src/social/social_api.dart';
import 'package:music_room/src/vote_events/vote_events_api.dart';

const expectedMetadata = <String, String>{
  'x-installation-id': 'metadata-coverage-installation',
  'x-client-platform': 'web',
  'x-client-device': 'test-browser',
  'x-client-app-version': '0.1.0+1',
  'x-request-id': 'metadata-coverage-request',
};

class CoverageMetadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    ...expectedMetadata,
  };
}

void main() {
  test(
    'every first-party feature transport attaches shared client metadata',
    () async {
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        for (final entry in expectedMetadata.entries) {
          expect(request.headers[entry.key], entry.value);
        }
        if (request.url.path == '/v1/auth/password/request-reset') {
          return http.Response(
            jsonEncode({'message': 'accepted'}),
            202,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path == '/v1/auth/sessions') {
          return http.Response(
            jsonEncode({'sessions': <Object?>[]}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final baseUrl = Uri.parse('http://localhost:3000');
      final metadata = CoverageMetadata();
      String? accessToken() => 'access-token';
      Future<AuthTokens> unexpectedRefresh() =>
          throw StateError('refresh was not expected');
      Future<void> invalidate() async {}

      await HttpAuthApi(
        baseUrl,
        metadata,
        client: client,
      ).requestPasswordReset('listener@example.com');
      await SocialApi(
        baseUrl,
        metadata,
        accessToken: accessToken,
        refreshSession: unexpectedRefresh,
        invalidateSession: invalidate,
        client: client,
      ).friends();
      await ProviderApi(
        baseUrl,
        metadata,
        accessToken: accessToken,
        refreshSession: unexpectedRefresh,
        invalidateSession: invalidate,
        client: client,
      ).devices();
      await VoteEventsApi(
        baseUrl,
        metadata,
        accessToken: accessToken,
        refreshSession: unexpectedRefresh,
        invalidateSession: invalidate,
        client: client,
      ).events();
      await PlaylistApi(
        baseUrl,
        metadata,
        accessToken: accessToken,
        refreshSession: unexpectedRefresh,
        invalidateSession: invalidate,
        client: client,
      ).mine();
      await ControlApi(
        baseUrl,
        metadata,
        accessToken: accessToken,
        refreshSession: unexpectedRefresh,
        invalidateSession: invalidate,
        client: client,
      ).devices();
      await SessionApi(
        baseUrl,
        metadata,
        accessToken: accessToken,
        refreshSession: unexpectedRefresh,
        invalidateSession: invalidate,
        client: client,
      ).list();

      expect(paths, [
        '/v1/auth/password/request-reset',
        '/v1/friends',
        '/v1/playback-devices',
        '/v1/vote-events',
        '/v1/playlists/mine',
        '/v1/control/devices',
        '/v1/auth/sessions',
      ]);
    },
  );
}
