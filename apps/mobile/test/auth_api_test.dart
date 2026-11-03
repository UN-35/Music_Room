import 'dart:async';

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

class FailingMetadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => throw UnsupportedError(
    'secure storage requires a secure browser context',
  );
}

class _DelayedMetadata implements ClientMetadataProvider {
  final started = Completer<void>();
  final result = Completer<Map<String, String>>();

  @override
  Future<Map<String, String>> headers() {
    started.complete();
    return result.future;
  }
}

void main() {
  test(
    'backend change during metadata setup never forwards login credentials',
    () async {
      final metadata = _DelayedMetadata();
      var sends = 0;
      final api = HttpAuthApi(
        Uri.parse('https://old.music-room.test'),
        metadata,
        client: MockClient((request) async {
          sends++;
          return http.Response('', 500);
        }),
      );
      final login = api.login('listener@example.com', 'private-password');
      await metadata.started.future;
      api.baseUrl = Uri.parse('https://new.music-room.test');
      final rejected = expectLater(
        login,
        throwsA(
          isA<ApiFailure>().having((e) => e.code, 'code', 'SESSION_CHANGED'),
        ),
      );
      metadata.result.complete({});
      await rejected;
      expect(sends, 0);
    },
  );

  for (final status in [200, 401]) {
    test(
      'late auth response $status from a previous backend is discarded',
      () async {
        final started = Completer<void>();
        final response = Completer<http.Response>();
        final api = HttpAuthApi(
          Uri.parse('https://old.music-room.test'),
          FixedMetadata(),
          client: MockClient((request) {
            expect(request.url.host, 'old.music-room.test');
            started.complete();
            return response.future;
          }),
        );
        final registration = api.register(
          'listener@example.com',
          'private-password',
        );
        await started.future;
        api.baseUrl = Uri.parse('https://new.music-room.test');
        final rejected = expectLater(
          registration,
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.code, 'code', 'SESSION_CHANGED')
                .having((e) => e.statusCode, 'status', isNull),
          ),
        );
        response.complete(
          http.Response('{"registrationProof":"old-backend-proof"}', status),
        );
        await rejected;
      },
    );
  }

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

  test(
    'classifies client setup failures separately from backend outages',
    () async {
      final api = HttpAuthApi(
        Uri.parse('http://localhost:3000'),
        FailingMetadata(),
        client: MockClient((_) async {
          fail('The HTTP request must not be sent if metadata setup fails.');
        }),
      );

      await expectLater(
        api.register('listener@example.com', 'a-long-test-password'),
        throwsA(
          isA<ApiFailure>()
              .having((failure) => failure.code, 'code', 'CLIENT_SETUP_FAILED')
              .having(
                (failure) => failure.message,
                'message',
                contains('secure storage requires a secure browser context'),
              ),
        ),
      );
    },
  );

  test(
    'preserves transport exception in debug registration failures',
    () async {
      final api = HttpAuthApi(
        Uri.parse('http://localhost:3000'),
        FixedMetadata(),
        client: MockClient((_) async {
          throw http.ClientException('browser fetch blocked');
        }),
      );

      await expectLater(
        api.register('listener@example.com', 'a-long-test-password'),
        throwsA(
          isA<ApiFailure>()
              .having((failure) => failure.code, 'code', 'BACKEND_UNAVAILABLE')
              .having(
                (failure) => failure.message,
                'message',
                contains('browser fetch blocked'),
              ),
        ),
      );
    },
  );
}
