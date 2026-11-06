import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/auth/application/auth_controller.dart';
import 'package:music_room/src/auth/data/session_storage.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';

import 'support/auth_fakes.dart';

class _GoogleTokenApi extends FakeAuthApi {
  String? receivedToken;
  GoogleAuthIntent? receivedIntent;
  ApiFailure? googleFailure;

  @override
  Future<AuthTokens> google(String idToken, GoogleAuthIntent intent) async {
    receivedToken = idToken;
    receivedIntent = intent;
    if (googleFailure != null) throw googleFailure!;
    return tokens;
  }
}

class _DelayedRefreshApi extends FakeAuthApi {
  final started = Completer<void>();
  final result = Completer<AuthTokens>();

  @override
  Future<AuthTokens> refresh(String refreshToken) {
    if (!started.isCompleted) started.complete();
    return result.future;
  }
}

class _DelayedLogoutApi extends FakeAuthApi {
  final started = Completer<void>();
  final result = Completer<void>();

  @override
  Future<void> logout(String accessToken, String refreshToken) {
    started.complete();
    return result.future;
  }
}

class _DelayedWriteStorage extends MemorySessionStorage {
  var delayNextWrite = false;
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> writeSession(StoredSession value) async {
    if (delayNextWrite) {
      delayNextWrite = false;
      started.complete();
      await release.future;
    }
    await super.writeSession(value);
  }
}

void main() {
  for (final intent in GoogleAuthIntent.values) {
    test(
      'browser Google token is verified by the backend for $intent',
      () async {
        final api = _GoogleTokenApi();
        final storage = MemorySessionStorage();
        final controller = AuthController(
          api,
          storage,
          FakeGoogleIdentityGateway(),
        );
        final success = await controller.googleAuthenticateWithToken(
          intent,
          'browser-id-token',
        );
        expect(success, isTrue);
        expect(api.receivedToken, 'browser-id-token');
        expect(api.receivedIntent, intent);
        expect(controller.phase, AuthPhase.authenticated);
        expect(await storage.readSession(), isNotNull);
      },
    );
  }

  test('an empty Google token cannot create a session', () async {
    final api = _GoogleTokenApi();
    final storage = MemorySessionStorage();
    final controller = AuthController(
      api,
      storage,
      FakeGoogleIdentityGateway(),
    );
    await controller.restore();
    expect(
      await controller.googleAuthenticateWithToken(GoogleAuthIntent.signIn, ''),
      isFalse,
    );
    expect(api.receivedToken, isNull);
    expect(controller.phase, AuthPhase.signedOut);
    expect(await storage.readSession(), isNull);
  });

  test('a rejected Google token cannot create a session', () async {
    final api = _GoogleTokenApi()
      ..googleFailure = const ApiFailure(
        code: 'INVALID_GOOGLE_CREDENTIAL',
        message: 'Google authentication failed.',
      );
    final storage = MemorySessionStorage();
    final controller = AuthController(
      api,
      storage,
      FakeGoogleIdentityGateway(),
    );
    await controller.restore();
    expect(
      await controller.googleAuthenticateWithToken(
        GoogleAuthIntent.signIn,
        'rejected-token',
      ),
      isFalse,
    );
    expect(controller.phase, AuthPhase.signedOut);
    expect(await storage.readSession(), isNull);
  });

  test(
    'failed reauthentication cannot preserve a revoked storage write',
    () async {
      final storage = _DelayedWriteStorage();
      final api = FakeAuthApi();
      final controller = AuthController(
        api,
        storage,
        FakeGoogleIdentityGateway(),
      );
      await controller.login(testUser.email, 'test-password');
      storage.delayNextWrite = true;
      final refresh = controller.refreshForAuthenticatedRequest();
      await storage.started.future;
      final rejected = expectLater(
        refresh,
        throwsA(
          isA<ApiFailure>().having((e) => e.code, 'code', 'SESSION_CHANGED'),
        ),
      );
      final revocation = controller.invalidateFromTransport();
      api.loginFailure = const ApiFailure(
        message: 'Login rejected.',
        statusCode: 401,
      );
      expect(await controller.login(testUser.email, 'wrong-password'), isFalse);
      storage.release.complete();
      await rejected;
      await revocation;
      expect(controller.phase, AuthPhase.signedOut);
      expect(controller.accessToken, isNull);
      expect(storage.session, isNull);
    },
  );

  test('revocation clears a refresh write already in secure storage', () async {
    final storage = _DelayedWriteStorage();
    final controller = AuthController(
      FakeAuthApi(),
      storage,
      FakeGoogleIdentityGateway(),
    );
    await controller.login(testUser.email, 'test-password');
    storage.delayNextWrite = true;
    final refresh = controller.refreshForAuthenticatedRequest();
    await storage.started.future;
    final rejected = expectLater(
      refresh,
      throwsA(
        isA<ApiFailure>().having((e) => e.code, 'code', 'SESSION_CHANGED'),
      ),
    );
    final revocation = controller.invalidateFromTransport();
    storage.release.complete();
    await rejected;
    await revocation;
    expect(controller.phase, AuthPhase.signedOut);
    expect(controller.accessToken, isNull);
    expect(storage.session, isNull);
  });

  test('late logout cannot sign out a newer login', () async {
    final api = _DelayedLogoutApi();
    final storage = MemorySessionStorage();
    final controller = AuthController(
      api,
      storage,
      FakeGoogleIdentityGateway(),
    );
    await controller.login(testUser.email, 'test-password');
    final logout = controller.logout();
    await api.started.future;
    await controller.login(testUser.email, 'test-password');
    api.result.complete();
    await logout;
    expect(controller.phase, AuthPhase.authenticated);
    expect(controller.accessToken, testTokens.accessToken);
    expect(storage.session?.refreshToken, testTokens.refreshToken);
  });

  for (final transition in ['sign out', 'revocation', 'backend switch']) {
    test('late refresh cannot restore auth after $transition', () async {
      final api = _DelayedRefreshApi();
      final storage = MemorySessionStorage();
      final controller = AuthController(
        api,
        storage,
        FakeGoogleIdentityGateway(),
      );
      await controller.login(testUser.email, 'test-password');
      final refresh = controller.refreshForAuthenticatedRequest();
      await api.started.future;

      if (transition == 'sign out') {
        await controller.logout();
      } else if (transition == 'revocation') {
        await controller.invalidateFromTransport();
      } else {
        await controller.changeBackendUrl('https://other.music-room.test');
      }
      final rejected = expectLater(
        refresh,
        throwsA(
          isA<ApiFailure>().having((e) => e.code, 'code', 'SESSION_CHANGED'),
        ),
      );
      api.result.complete(testTokens);
      await rejected;

      expect(controller.phase, AuthPhase.signedOut);
      expect(controller.accessToken, isNull);
      expect(controller.user, isNull);
      expect(storage.session, isNull);
    });
  }

  test('stale refresh rejection cannot invalidate a newer login', () async {
    final api = _DelayedRefreshApi();
    final storage = MemorySessionStorage();
    final controller = AuthController(
      api,
      storage,
      FakeGoogleIdentityGateway(),
    );
    await controller.login(testUser.email, 'test-password');
    final refresh = controller.refreshForAuthenticatedRequest();
    await api.started.future;
    await controller.logout();
    await controller.login(testUser.email, 'test-password');
    final rejected = expectLater(
      refresh,
      throwsA(
        isA<ApiFailure>()
            .having((e) => e.code, 'code', 'SESSION_CHANGED')
            .having((e) => e.statusCode, 'status', isNull),
      ),
    );
    api.result.completeError(
      const ApiFailure(message: 'Previous session revoked.', statusCode: 401),
    );
    await rejected;
    expect(controller.phase, AuthPhase.authenticated);
    expect(controller.accessToken, testTokens.accessToken);
    expect(storage.session?.refreshToken, testTokens.refreshToken);
  });

  test('restores pending registration proof after app restart', () async {
    final storage = MemorySessionStorage()
      ..registration = const StoredRegistration(
        email: 'pending@example.com',
        proof: 'pending-registration-proof',
        baseUrl: 'http://10.0.2.2:3000',
      );
    final controller = AuthController(
      FakeAuthApi(),
      storage,
      FakeGoogleIdentityGateway(),
    );

    await controller.restore();

    expect(controller.phase, AuthPhase.verificationRequired);
    expect(controller.pendingEmail, 'pending@example.com');
    expect(await storage.readRegistration(), isNotNull);
  });

  test('clears pending registration when cancelled or authenticated', () async {
    final storage = MemorySessionStorage()
      ..registration = const StoredRegistration(
        email: 'pending@example.com',
        proof: 'pending-registration-proof',
        baseUrl: 'http://10.0.2.2:3000',
      );
    final controller = AuthController(
      FakeAuthApi(),
      storage,
      FakeGoogleIdentityGateway(),
    );

    await controller.restore();
    await controller.cancelVerification();
    expect(storage.registration, isNull);

    await storage.writeRegistration(
      const StoredRegistration(
        email: 'pending@example.com',
        proof: 'pending-registration-proof',
        baseUrl: 'http://10.0.2.2:3000',
      ),
    );
    await controller.login('listener@example.com', 'password');
    expect(storage.registration, isNull);
  });

  test('restores a session by rotating the secure refresh token', () async {
    final storage = MemorySessionStorage()
      ..session = const StoredSession(
        refreshToken: 'old-refresh-token',
        baseUrl: 'http://10.0.2.2:3000',
      );
    final api = FakeAuthApi();
    final controller = AuthController(
      api,
      storage,
      FakeGoogleIdentityGateway(),
    );

    await controller.restore();

    expect(controller.phase, AuthPhase.authenticated);
    expect(controller.user?.email, testUser.email);
    expect(api.refreshCount, 1);
    expect(storage.session?.refreshToken, testTokens.refreshToken);
  });

  test('clears environment-bound credentials when backend changes', () async {
    final storage = MemorySessionStorage()
      ..session = const StoredSession(
        refreshToken: 'old-refresh-token',
        baseUrl: 'http://10.0.2.2:3000',
      );
    final api = FakeAuthApi();
    final controller = AuthController(
      api,
      storage,
      FakeGoogleIdentityGateway(),
    );
    await controller.restore();

    await controller.changeBackendUrl('http://127.0.0.1:4100');

    expect(controller.phase, AuthPhase.signedOut);
    expect(controller.baseUrl, Uri.parse('http://127.0.0.1:4100'));
    expect(storage.session, isNull);
  });

  test('failed restoration removes unusable secure session material', () async {
    final storage = MemorySessionStorage()
      ..session = const StoredSession(
        refreshToken: 'expired-refresh-token',
        baseUrl: 'http://10.0.2.2:3000',
      );
    final api = FakeAuthApi()
      ..refreshFailure = const ApiFailure(
        code: 'INVALID_REFRESH_TOKEN',
        message: 'The session is invalid or expired.',
        statusCode: 401,
      );
    final controller = AuthController(
      api,
      storage,
      FakeGoogleIdentityGateway(),
    );

    await controller.restore();

    expect(controller.phase, AuthPhase.signedOut);
    expect(storage.session, isNull);
  });

  test(
    'transport invalidation is idempotent and clears secure storage',
    () async {
      final storage = MemorySessionStorage();
      final controller = AuthController(
        FakeAuthApi(),
        storage,
        FakeGoogleIdentityGateway(),
      );
      await controller.login('listener@example.com', 'password');

      await Future.wait([
        controller.invalidateFromTransport(),
        controller.invalidateFromTransport(),
        controller.invalidateFromTransport(),
      ]);

      expect(controller.phase, AuthPhase.signedOut);
      expect(controller.accessToken, isNull);
      expect(controller.user, isNull);
      expect(storage.session, isNull);
      expect(storage.clearCount, 1);
    },
  );
}
