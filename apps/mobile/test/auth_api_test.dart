import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/auth_api.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';

class FixedMetadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {
    'x-installation-id': 'installation-under-test',
    'x-client-platform': 'android',
    'x-client-device': 'emulator',
    'x-client-app-version': '0.1.0+1',
    'x-request-id': 'request-under-test',
    'Content-Type': 'application/json',
  };
}

void main() {
  test(
    'logout falls back to refresh-backed revocation after access expiry',
    () async {
      var calls = 0;
      final api = HttpAuthApi(
        Uri.parse('http://localhost:3000'),
        FixedMetadata(),
        client: MockClient((request) async {
          calls += 1;
          if (calls == 1) return http.Response('{"message":"expired"}', 401);
          expect(request.url.path, '/v1/auth/logout/refresh');
          expect(request.body, contains('refresh-secret'));
          return http.Response('', 204);
        }),
      );

      await api.logout(
        'expired-access',
        'refresh-secret-token-value-long-enough',
      );
      expect(calls, 2);
    },
  );

  test('login sends client metadata and parses a typed session', () async {
    final client = MockClient((request) async {
      expect(request.url, Uri.parse('http://localhost:3000/v1/auth/login'));
      expect(request.headers['x-installation-id'], 'installation-under-test');
      expect(request.headers['authorization'], isNull);
      expect(request.body, contains('"password":"secret-password"'));
      return http.Response(
        '''{"accessToken":"access","refreshToken":"refresh","expiresIn":900,"user":{"id":"id","email":"listener@example.com","emailVerified":true,"status":"active","hasPassword":true,"googleLinked":false}}''',
        200,
      );
    });
    final api = HttpAuthApi(
      Uri.parse('http://localhost:3000'),
      FixedMetadata(),
      client: client,
    );

    final result = await api.login('listener@example.com', 'secret-password');

    expect(result.refreshToken, 'refresh');
    expect(result.user.emailVerified, isTrue);
  });

  test(
    'surfaces stable backend error codes without exposing request data',
    () async {
      final api = HttpAuthApi(
        Uri.parse('http://localhost:3000'),
        FixedMetadata(),
        client: MockClient(
          (_) async => http.Response(
            '{"statusCode":401,"code":"INVALID_CREDENTIALS","message":"Email or password is incorrect."}',
            401,
          ),
        ),
      );

      await expectLater(
        api.login('missing@example.com', 'not-the-password'),
        throwsA(
          isA<ApiFailure>()
              .having((failure) => failure.code, 'code', 'INVALID_CREDENTIALS')
              .having((failure) => failure.statusCode, 'status', 401),
        ),
      );
    },
  );
}
