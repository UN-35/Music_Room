import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/health/health_client.dart';

void main() {
  test('requests and parses the backend liveness endpoint', () async {
    final client = MockClient((request) async {
      expect(request.url, Uri.parse('http://localhost:3000/v1/health'));
      expect(request.headers['Accept'], 'application/json');
      return http.Response(
        '{"status":"ok","service":"music-room-api","version":"0.1.0"}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final gateway = HttpHealthGateway(client: client);

    final result = await gateway.check(Uri.parse('http://localhost:3000'));

    expect(result.status, 'ok');
    expect(result.service, 'music-room-api');
    expect(result.version, '0.1.0');
  });

  test('reports a non-success response', () async {
    final gateway = HttpHealthGateway(
      client: MockClient((_) async => http.Response('Unavailable', 503)),
    );

    await expectLater(
      gateway.check(Uri.parse('http://localhost:3000')),
      throwsA(
        isA<HealthCheckException>().having(
          (error) => error.message,
          'message',
          'Backend returned HTTP 503.',
        ),
      ),
    );
  });
}
