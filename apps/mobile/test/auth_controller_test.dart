import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/auth/application/auth_controller.dart';
import 'package:music_room/src/auth/data/session_storage.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';

import 'support/auth_fakes.dart';

void main() {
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
