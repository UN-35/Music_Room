import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';
import 'package:music_room/src/providers/provider_api.dart';

class TestMetadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {'Accept': 'application/json'};
}

void main() {
  test(
    'commands the explicit device and disconnects the explicit connection',
    () async {
      final paths = <String>[];
      final api = ProviderApi(
        Uri.parse('http://localhost:3000'),
        TestMetadata(),
        accessToken: () => 'access',
        refreshSession: () =>
            throw const ApiFailure(message: 'unexpected refresh'),
        invalidateSession: () async {},
        client: MockClient((request) async {
          paths.add(request.url.path);
          if (request.method == 'DELETE') return http.Response('', 204);
          return http.Response(
            '{"id":"device-b","playbackStatus":"paused"}',
            200,
          );
        }),
      );

      await api.command('device-b', 'pause');
      await api.disconnect('connection-b');

      expect(paths, [
        '/v1/playback-devices/device-b/commands',
        '/v1/providers/connections/connection-b',
      ]);
    },
  );
}
