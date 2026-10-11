import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/auth/data/realtime_auth_lifecycle.dart';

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
          throw StateError('REFRESH_TOKEN_REUSED');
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
}
