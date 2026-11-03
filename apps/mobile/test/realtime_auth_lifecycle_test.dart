import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/auth/data/realtime_auth_lifecycle.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';

void main() {
  test(
    'remote socket revocation invalidates once and permanently stops reconnect',
    () async {
      var invalidations = 0;
      var disposals = 0;
      var refreshes = 0;
      var reconnects = 0;
      final lifecycle = RealtimeAuthLifecycle(
        refreshSession: () async => refreshes++,
        invalidateSession: () async => invalidations++,
      );

      await Future.wait([
        lifecycle.sessionRevoked(() => disposals++),
        lifecycle.sessionRevoked(() => disposals++),
      ]);
      await lifecycle.connectionError(
        'AUTH_ACCESS_EXPIRED',
        reconnect: () async => reconnects++,
        dispose: () => disposals++,
      );

      expect(invalidations, 1);
      expect(disposals, 1);
      expect(refreshes, 0);
      expect(reconnects, 0);
      expect(lifecycle.canReconnect, isFalse);
    },
  );

  test(
    'refresh replay failure converges to invalidation without a loop',
    () async {
      var refreshes = 0;
      var invalidations = 0;
      var reconnects = 0;
      final lifecycle = RealtimeAuthLifecycle(
        refreshSession: () async {
          refreshes++;
          throw const ApiFailure(
            code: 'REFRESH_TOKEN_REUSED',
            message: 'The session is invalid.',
            statusCode: 401,
          );
        },
        invalidateSession: () async => invalidations++,
      );

      await lifecycle.connectionError(
        'AUTH_ACCESS_EXPIRED',
        reconnect: () async => reconnects++,
        dispose: () {},
      );
      await lifecycle.connectionError(
        'AUTH_ACCESS_EXPIRED',
        reconnect: () async => reconnects++,
        dispose: () {},
      );

      expect(refreshes, 1);
      expect(invalidations, 1);
      expect(reconnects, 0);
      expect(lifecycle.canReconnect, isFalse);
    },
  );

  for (final status in <int?>[null, 429, 503]) {
    test('refresh failure $status preserves auth and can recover', () async {
      var refreshes = 0;
      var invalidations = 0;
      var disposals = 0;
      var reconnects = 0;
      final lifecycle = RealtimeAuthLifecycle(
        refreshSession: () async {
          if (++refreshes == 1) {
            throw ApiFailure(
              message: 'Temporarily unavailable.',
              statusCode: status,
            );
          }
        },
        invalidateSession: () async => invalidations++,
      );
      Future<void> attempt() => lifecycle.connectionError(
        'AUTH_ACCESS_EXPIRED',
        reconnect: () async => reconnects++,
        dispose: () => disposals++,
      );

      await attempt();
      expect(lifecycle.canReconnect, isTrue);
      expect(invalidations, 0);
      expect(disposals, 0);
      expect(reconnects, 0);

      await attempt();
      expect(refreshes, 2);
      expect(reconnects, 1);
      expect(invalidations, 0);
    });
  }

  test('revocation during an in-flight refresh prevents reconnect', () async {
    final refresh = Completer<void>();
    var invalidations = 0;
    var reconnects = 0;
    final lifecycle = RealtimeAuthLifecycle(
      refreshSession: () => refresh.future,
      invalidateSession: () async => invalidations++,
    );
    final attempt = lifecycle.connectionError(
      'AUTH_ACCESS_EXPIRED',
      reconnect: () async => reconnects++,
      dispose: () {},
    );
    await lifecycle.sessionRevoked(() {});
    refresh.complete();
    await attempt;
    expect(invalidations, 1);
    expect(reconnects, 0);
    expect(lifecycle.canReconnect, isFalse);
  });
}
