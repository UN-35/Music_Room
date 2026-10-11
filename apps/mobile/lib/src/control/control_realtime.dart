import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../auth/data/realtime_auth_lifecycle.dart';

abstract interface class ControlRealtimeClient {
  void connect(FutureOr<void> Function(Map<String, Object?>? event) onChanged);
  void dispose();
}

class ControlEventDeduplicator {
  final Set<String> _seen = <String>{};

  bool accept(Map<String, Object?> event) {
    final eventId = event['eventId'] as String?;
    if (eventId != null && !_seen.add(eventId)) return false;
    if (_seen.length > 512) _seen.clear();
    return true;
  }
}

/// Control notifications are hints only. Consumers refetch REST state for
/// every event and reconnect so sockets never become an authority.
class ControlRealtime implements ControlRealtimeClient {
  ControlRealtime({
    required this.baseUrl,
    required this.accessToken,
    this.refreshSession,
    this.invalidateSession,
  });

  final Uri baseUrl;
  final String? Function() accessToken;
  final Future<void> Function()? refreshSession;
  final Future<void> Function()? invalidateSession;
  final ControlEventDeduplicator _deduplicator = ControlEventDeduplicator();
  io.Socket? _socket;
  late final RealtimeAuthLifecycle _auth = RealtimeAuthLifecycle(
    refreshSession: refreshSession,
    invalidateSession: invalidateSession,
  );

  static const topics = <String>[
    'control.grant_created',
    'control.grant_updated',
    'control.grant_revoked',
    'control.access_changed',
    'control.command_accepted',
    'control.command_processing',
    'control.command_succeeded',
    'control.command_failed',
    'control.device_state_changed',
  ];

  @override
  void connect(FutureOr<void> Function(Map<String, Object?>? event) onChanged) {
    dispose();
    final socket = io.io(
      '${baseUrl.scheme}://${baseUrl.authority}/events',
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'accessToken': accessToken()})
          .enableReconnection()
          .build(),
    );
    _socket = socket;
    socket.onConnect((_) async {
      _auth.connected();
      await onChanged(null);
    });
    socket.on('reconnect_attempt', (_) {
      if (!_auth.canReconnect) {
        dispose();
        return;
      }
      socket.auth = {'accessToken': accessToken()};
    });
    socket.onDisconnect((_) async {
      if (identical(socket, _socket)) await onChanged(null);
    });
    socket.on('auth.session_revoked', (_) async {
      await _auth.sessionRevoked(dispose);
    });
    socket.on('connect_error', (error) async {
      final code = _authErrorCode(error);
      await _auth.connectionError(
        code,
        reconnect: () async {
          if (identical(socket, _socket) && _auth.canReconnect) {
            socket.auth = {'accessToken': accessToken()};
            socket.connect();
          }
        },
        dispose: dispose,
      );
    });
    for (final topic in topics) {
      socket.on(topic, (value) {
        if (value is! Map) {
          onChanged(null);
          return;
        }
        final event = Map<String, Object?>.from(value);
        if (!_deduplicator.accept(event)) return;
        onChanged(event);
      });
    }
  }

  String? _authErrorCode(Object? error) {
    if (error is Map) {
      final data = error['data'];
      if (data is Map && data['code'] is String) return data['code'] as String;
    }
    return null;
  }

  @override
  void dispose() {
    final socket = _socket;
    _socket = null;
    socket?.dispose();
  }
}
