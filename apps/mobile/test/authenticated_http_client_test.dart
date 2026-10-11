import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/authenticated_http_client.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';

class TestMetadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {'Accept': 'application/json'};
}

AuthTokens tokens(String access, String refresh) => AuthTokens(
  accessToken: access,
  refreshToken: refresh,
  expiresIn: 900,
  user: const UserIdentity(
    id: 'user-id',
    email: 'user@example.com',
    emailVerified: true,
    status: 'active',
    hasPassword: true,
    googleLinked: false,
  ),
);

void main() {
  test('refreshes once, persists rotation, and retries the request', () async {
    var currentAccess = 'expired-access';
    var persistedRefresh = 'old-refresh';
    var refreshCount = 0;
    var requestCount = 0;
    final client = MockClient((request) async {
      requestCount++;
      if (request.headers['authorization'] == 'Bearer expired-access') {
        return http.Response('', 401);
      }
      expect(request.headers['authorization'], 'Bearer new-access');
      return http.Response('ok', 200);
    });
    final transport = AuthenticatedHttpClient(
      Uri.parse('http://localhost:3000'),
      () => currentAccess,
      TestMetadata(),
      refreshSession: () async {
        refreshCount++;
        final rotated = tokens('new-access', 'new-refresh');
        currentAccess = rotated.accessToken;
        persistedRefresh = rotated.refreshToken;
        return rotated;
      },
      invalidateSession: () async {},
      client: client,
    );

    final response = await transport.request('GET', '/v1/profile');

    expect(response.statusCode, 200);
    expect(requestCount, 2);
    expect(refreshCount, 1);
    expect(persistedRefresh, 'new-refresh');
  });

  test('shares one refresh across simultaneous 401 responses', () async {
    var currentAccess = 'expired-access';
    var refreshCount = 0;
    final gate = Completer<AuthTokens>();
    Future<AuthTokens>? inFlight;
    Future<AuthTokens> refresh() {
      final existing = inFlight;
      if (existing != null) return existing;
      final future = gate.future.then((result) {
        currentAccess = result.accessToken;
        return result;
      });
      inFlight = future;
      future.whenComplete(() => inFlight = null);
      refreshCount++;
      return future;
    }

    final client = MockClient((request) async {
      if (request.headers['authorization'] == 'Bearer expired-access') {
        return http.Response('', 401);
      }
      return http.Response('ok', 200);
    });
    final transport = AuthenticatedHttpClient(
      Uri.parse('http://localhost:3000'),
      () => currentAccess,
      TestMetadata(),
      refreshSession: refresh,
      invalidateSession: () async {},
      client: client,
    );

    final requests = Future.wait([
      transport.request('GET', '/v1/a'),
      transport.request('GET', '/v1/b'),
      transport.request('GET', '/v1/c'),
    ]);
    await Future<void>.delayed(Duration.zero);
    gate.complete(tokens('new-access', 'new-refresh'));
    final responses = await requests;

    expect(responses.map((response) => response.statusCode), everyElement(200));
    expect(refreshCount, 1);
  });

  test('separate clients share one refresh and the rotated session', () async {
    var currentAccess = 'expired-access';
    var refreshCount = 0;
    final gate = Completer<AuthTokens>();
    Future<AuthTokens>? inFlight;
    Future<AuthTokens> refresh() {
      final existing = inFlight;
      if (existing != null) return existing;
      final future = gate.future.then((result) {
        currentAccess = result.accessToken;
        return result;
      });
      inFlight = future;
      future.whenComplete(() => inFlight = null);
      refreshCount++;
      return future;
    }

    AuthenticatedHttpClient makeClient(String path) {
      return AuthenticatedHttpClient(
        Uri.parse('http://localhost:3000'),
        () => currentAccess,
        TestMetadata(),
        refreshSession: refresh,
        invalidateSession: () async {},
        client: MockClient((request) async {
          expect(request.url.path, path);
          return request.headers['authorization'] == 'Bearer expired-access'
              ? http.Response('', 401)
              : http.Response('ok', 200);
        }),
      );
    }

    final first = makeClient('/v1/first');
    final second = makeClient('/v1/second');

    final requests = Future.wait([
      first.request('GET', '/v1/first'),
      second.request('GET', '/v1/second'),
    ]);
    await Future<void>.delayed(Duration.zero);
    gate.complete(tokens('new-access', 'new-refresh'));
    final responses = await requests;

    expect(responses.map((response) => response.statusCode), everyElement(200));
    expect(refreshCount, 1);
  });

  test(
    'a delayed stale 401 adopts the newer token without another refresh',
    () async {
      var currentAccess = 'old-access';
      var refreshCount = 0;
      final refreshGate = Completer<AuthTokens>();
      final delayed401 = Completer<http.Response>();
      Future<AuthTokens>? inFlight;
      Future<AuthTokens> refresh() {
        final existing = inFlight;
        if (existing != null) return existing;
        final future = refreshGate.future.then((result) {
          currentAccess = result.accessToken;
          return result;
        });
        inFlight = future;
        future.whenComplete(() => inFlight = null);
        refreshCount++;
        return future;
      }

      final first = AuthenticatedHttpClient(
        Uri.parse('http://localhost:3000'),
        () => currentAccess,
        TestMetadata(),
        refreshSession: refresh,
        invalidateSession: () async {},
        client: MockClient(
          (request) async =>
              request.headers['authorization'] == 'Bearer old-access'
              ? http.Response('', 401)
              : http.Response('ok', 200),
        ),
      );
      final second = AuthenticatedHttpClient(
        Uri.parse('http://localhost:3000'),
        () => currentAccess,
        TestMetadata(),
        refreshSession: refresh,
        invalidateSession: () async {},
        client: MockClient((request) async {
          if (request.headers['authorization'] == 'Bearer old-access') {
            return delayed401.future;
          }
          return http.Response('ok', 200);
        }),
      );

      final requestA = first.request('GET', '/v1/a');
      await Future<void>.delayed(Duration.zero);
      final requestB = second.request('GET', '/v1/b');
      await Future<void>.delayed(Duration.zero);
      refreshGate.complete(tokens('new-access', 'new-refresh'));
      await requestA;
      delayed401.complete(http.Response('', 401));
      expect((await requestB).statusCode, 200);
      expect(refreshCount, 1);
    },
  );

  test(
    'refresh failure invalidates the local session and never retries forever',
    () async {
      var invalidateCount = 0;
      var requestCount = 0;
      var refreshCount = 0;
      final transport = AuthenticatedHttpClient(
        Uri.parse('http://localhost:3000'),
        () => 'expired-access',
        TestMetadata(),
        refreshSession: () async {
          refreshCount++;
          throw const ApiFailure(
            code: 'REFRESH_REJECTED',
            message: 'Session revoked.',
            statusCode: 401,
          );
        },
        invalidateSession: () async {
          invalidateCount++;
        },
        client: MockClient((request) async {
          requestCount++;
          return http.Response('', 401);
        }),
      );

      await expectLater(
        transport.request('GET', '/v1/profile'),
        throwsA(isA<ApiFailure>()),
      );
      expect(requestCount, 1);
      expect(refreshCount, 1);
      expect(invalidateCount, 1);
    },
  );

  test(
    'a second 401 invalidates the session without a second refresh',
    () async {
      var refreshCount = 0;
      var requestCount = 0;
      var invalidateCount = 0;
      final transport = AuthenticatedHttpClient(
        Uri.parse('http://localhost:3000'),
        () => 'old-access',
        TestMetadata(),
        refreshSession: () async {
          refreshCount++;
          return tokens('new-access', 'new-refresh');
        },
        invalidateSession: () async {
          invalidateCount++;
        },
        client: MockClient((request) async {
          requestCount++;
          return http.Response('', 401);
        }),
      );

      final response = await transport.request('GET', '/v1/profile');

      expect(response.statusCode, 401);
      expect(requestCount, 2);
      expect(refreshCount, 1);
      expect(invalidateCount, 1);
    },
  );

  for (final code in const [
    'REFRESH_TOKEN_REUSED',
    'INVALID_SESSION',
    'INVALID_REFRESH_TOKEN',
  ]) {
    test('$code clears auth once without recursive refresh', () async {
      var refreshCount = 0;
      var invalidationCount = 0;
      var requestCount = 0;
      final transport = AuthenticatedHttpClient(
        Uri.parse('http://localhost:3000'),
        () => 'revoked-access',
        TestMetadata(),
        refreshSession: () async {
          refreshCount++;
          throw ApiFailure(
            code: code,
            message: 'The session is invalid.',
            statusCode: 401,
          );
        },
        invalidateSession: () async => invalidationCount++,
        client: MockClient((request) async {
          requestCount++;
          return http.Response(
            '{"code":"INVALID_ACCESS_TOKEN","message":"Authentication is required."}',
            401,
          );
        }),
      );

      await expectLater(
        transport.request('GET', '/v1/auth/sessions'),
        throwsA(
          isA<ApiFailure>().having((failure) => failure.code, 'code', code),
        ),
      );
      expect(requestCount, 1);
      expect(refreshCount, 1);
      expect(invalidationCount, 1);
    });
  }
}
