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

class _DelayedMetadata implements ClientMetadataProvider {
  final started = Completer<void>();
  final result = Completer<Map<String, String>>();

  @override
  Future<Map<String, String>> headers() {
    started.complete();
    return result.future;
  }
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
  test(
    'a delayed retry rejection cannot invalidate a replacement session',
    () async {
      var current = true;
      var sends = 0;
      var invalidations = 0;
      final retryStarted = Completer<void>();
      final retryResponse = Completer<http.Response>();
      final transport = AuthenticatedHttpClient(
        Uri.parse('https://old.music-room.test'),
        () => 'old-access',
        TestMetadata(),
        isSessionCurrent: () => current,
        refreshSession: () async => tokens('rotated-access', 'rotated-refresh'),
        invalidateSession: () async => invalidations++,
        client: MockClient((request) {
          if (++sends == 1) return Future.value(http.Response('', 401));
          expect(request.headers['authorization'], 'Bearer rotated-access');
          retryStarted.complete();
          return retryResponse.future;
        }),
      );
      final request = transport.request('GET', '/v1/profile');
      await retryStarted.future;
      current = false;
      final rejected = expectLater(
        request,
        throwsA(
          isA<ApiFailure>().having((e) => e.code, 'code', 'SESSION_CHANGED'),
        ),
      );
      retryResponse.complete(http.Response('', 401));
      await rejected;
      expect(sends, 2);
      expect(invalidations, 0);
    },
  );

  test('an anonymous request never borrows a later access token', () async {
    final metadata = _DelayedMetadata();
    String? access;
    final transport = AuthenticatedHttpClient(
      Uri.parse('https://old.music-room.test'),
      () => access,
      metadata,
      refreshSession: () async => tokens('unexpected', 'unexpected'),
      invalidateSession: () async {},
      client: MockClient((request) async {
        expect(request.headers.containsKey('authorization'), isFalse);
        return http.Response('', 200);
      }),
    );
    final request = transport.request('GET', '/v1/profile');
    await metadata.started.future;
    access = 'new-login-token';
    metadata.result.complete({});
    expect((await request).statusCode, 200);
  });

  for (final change in ['session', 'backend']) {
    test(
      '$change change during metadata setup prevents sending credentials',
      () async {
        final metadata = _DelayedMetadata();
        var current = true;
        var sends = 0;
        final transport = AuthenticatedHttpClient(
          Uri.parse('https://old.music-room.test'),
          () => 'access-token',
          metadata,
          isSessionCurrent: () => current,
          refreshSession: () async => tokens('unexpected', 'unexpected'),
          invalidateSession: () async {},
          client: MockClient((request) async {
            sends++;
            return http.Response('', 200);
          }),
        );
        final request = transport.request('GET', '/v1/profile');
        await metadata.started.future;
        if (change == 'session') {
          current = false;
        } else {
          transport.baseUrl = Uri.parse('https://new.music-room.test');
        }
        final rejected = expectLater(
          request,
          throwsA(
            isA<ApiFailure>().having((e) => e.code, 'code', 'SESSION_CHANGED'),
          ),
        );
        metadata.result.complete({});
        await rejected;
        expect(sends, 0);
      },
    );
  }

  for (final status in [200, 401]) {
    test(
      'delayed $status from the previous session cannot affect a new login',
      () async {
        final response = Completer<http.Response>();
        final started = Completer<void>();
        var current = true;
        var access = 'old-access';
        var sends = 0;
        var refreshes = 0;
        var invalidations = 0;
        final transport = AuthenticatedHttpClient(
          Uri.parse('https://old.music-room.test'),
          () => access,
          TestMetadata(),
          isSessionCurrent: () => current,
          refreshSession: () async {
            refreshes++;
            return tokens('unexpected', 'unexpected');
          },
          invalidateSession: () async => invalidations++,
          client: MockClient((request) {
            sends++;
            expect(request.headers['authorization'], 'Bearer old-access');
            started.complete();
            return response.future;
          }),
        );
        final request = transport.request('GET', '/v1/profile');
        await started.future;
        current = false;
        access = 'new-login-access';
        final rejected = expectLater(
          request,
          throwsA(
            isA<ApiFailure>().having((e) => e.code, 'code', 'SESSION_CHANGED'),
          ),
        );
        response.complete(http.Response('old response', status));
        await rejected;
        expect(sends, 1);
        expect(refreshes, 0);
        expect(invalidations, 0);
      },
    );
  }

  for (final rejectedRefresh in [false, true]) {
    test(
      'session change during refresh suppresses stale result $rejectedRefresh',
      () async {
        final refresh = Completer<AuthTokens>();
        final started = Completer<void>();
        var current = true;
        var sends = 0;
        var invalidations = 0;
        final transport = AuthenticatedHttpClient(
          Uri.parse('https://old.music-room.test'),
          () => 'old-access',
          TestMetadata(),
          isSessionCurrent: () => current,
          refreshSession: () {
            started.complete();
            return refresh.future;
          },
          invalidateSession: () async => invalidations++,
          client: MockClient((request) async {
            sends++;
            return http.Response('', 401);
          }),
        );
        final request = transport.request('GET', '/v1/profile');
        await started.future;
        current = false;
        final rejected = expectLater(
          request,
          throwsA(
            isA<ApiFailure>().having((e) => e.code, 'code', 'SESSION_CHANGED'),
          ),
        );
        if (rejectedRefresh) {
          refresh.completeError(
            const ApiFailure(message: 'Old session revoked.', statusCode: 401),
          );
        } else {
          refresh.complete(tokens('stale-access', 'stale-refresh'));
        }
        await rejected;
        expect(sends, 1);
        expect(invalidations, 0);
      },
    );
  }

  for (final status in <int?>[null, 429, 503]) {
    test(
      'refresh failure $status preserves the session for recovery',
      () async {
        var currentAccess = 'expired-access';
        var refreshes = 0;
        var invalidations = 0;
        var requests = 0;
        final transport = AuthenticatedHttpClient(
          Uri.parse('http://localhost:3000'),
          () => currentAccess,
          TestMetadata(),
          refreshSession: () async {
            if (++refreshes == 1) {
              throw ApiFailure(
                message: 'Temporarily unavailable.',
                statusCode: status,
              );
            }
            currentAccess = 'new-access';
            return tokens(currentAccess, 'rotated-refresh');
          },
          invalidateSession: () async => invalidations++,
          client: MockClient((request) async {
            requests++;
            return request.headers['authorization'] == 'Bearer expired-access'
                ? http.Response('', 401)
                : http.Response('ok', 200);
          }),
        );

        await expectLater(
          transport.request('GET', '/v1/profile'),
          throwsA(isA<ApiFailure>()),
        );
        expect(invalidations, 0);
        expect(requests, 1);
        expect(currentAccess, 'expired-access');

        expect((await transport.request('GET', '/v1/profile')).statusCode, 200);
        expect(refreshes, 2);
        expect(requests, 3);
        expect(invalidations, 0);
      },
    );
  }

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
