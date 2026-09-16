import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

class VoteEventsRealtime {
  VoteEventsRealtime({
    required this.baseUrl,
    required this.accessToken,
    this.refreshSession,
    this.invalidateSession,
  });
  final Uri baseUrl;
  final String? Function() accessToken;
  final Future<void> Function()? refreshSession;
  final Future<void> Function()? invalidateSession;
  io.Socket? _socket;
  bool _refreshAttempted = false;

  void connect(String eventId, FutureOr<void> Function() onChanged) {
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
      _refreshAttempted = false;
      await onChanged();
      if (identical(socket, _socket) && socket.connected) {
        socket.emit('join_event', {'eventId': eventId});
      }
    });
    socket.on('reconnect_attempt', (_) {
      socket.auth = {'accessToken': accessToken()};
    });
    socket.on('connect_error', (error) async {
      final code = _authErrorCode(error);
      if (code == 'AUTH_SESSION_INVALID') {
        await invalidateSession?.call();
        dispose();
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
        if (identical(socket, _socket)) {
          socket.auth = {'accessToken': accessToken()};
          socket.connect();
        }
      } catch (_) {
        await invalidateSession?.call();
        dispose();
      }
    });
    for (final topic in const [
      'vote.suggestion_added',
      'vote.ranking_changed',
      'vote.queue_advanced',
      'vote.playback_status_changed',
      'vote.access_changed',
    ]) {
      socket.on(topic, (_) => onChanged());
    }
  }

  String? _authErrorCode(Object? error) {
    if (error is Map) {
      final data = error['data'];
      if (data is Map && data['code'] is String) return data['code'] as String;
    }
    return null;
  }

  void dispose() {
    _socket?.dispose();
    _socket = null;
  }
}
