import '../domain/auth_models.dart';

typedef RealtimeRefresh = Future<void> Function();
typedef RealtimeInvalidator = Future<void> Function();

/// Prevents a revoked Socket.IO session from refreshing or reconnecting again.
/// Credential ownership remains entirely in AuthController.
class RealtimeAuthLifecycle {
  RealtimeAuthLifecycle({this.refreshSession, this.invalidateSession});

  final RealtimeRefresh? refreshSession;
  final RealtimeInvalidator? invalidateSession;
  bool _refreshAttempted = false;
  bool _invalidated = false;

  bool get canReconnect => !_invalidated;

  void connected() {
    if (!_invalidated) _refreshAttempted = false;
  }

  Future<void> sessionRevoked(void Function() dispose) => _invalidate(dispose);

  Future<void> connectionError(
    String? code, {
    required Future<void> Function() reconnect,
    required void Function() dispose,
  }) async {
    if (_invalidated) return;
    if (code == 'AUTH_SESSION_INVALID') {
      await _invalidate(dispose);
      return;
    }
    if (code != 'AUTH_ACCESS_EXPIRED' ||
        _refreshAttempted ||
        refreshSession == null) {
      return;
    }
    _refreshAttempted = true;
    try {
      await refreshSession!();
      if (!_invalidated) await reconnect();
    } on Object catch (error) {
      if (error is ApiFailure && error.statusCode == 401) {
        await _invalidate(dispose);
      } else {
        // A later socket reconnect may retry after network/server recovery.
        _refreshAttempted = false;
      }
    }
  }

  Future<void> _invalidate(void Function() dispose) async {
    if (_invalidated) return;
    _invalidated = true;
    dispose();
    await invalidateSession?.call();
  }
}
