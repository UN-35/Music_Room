import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../auth/data/realtime_auth_lifecycle.dart';
import '../ui/music_room_ui.dart';

class VoteEventsRealtime {
  VoteEventsRealtime({
    required this.baseUrl,
    required this.accessToken,
    this.refreshSession,
    this.invalidateSession,
    this.onStatus,
  });
  final Uri baseUrl;
  final String? Function() accessToken;
  final Future<void> Function()? refreshSession;
  final Future<void> Function()? invalidateSession;
  RealtimeViewStateCallback? onStatus;
  io.Socket? _socket;
  late final RealtimeAuthLifecycle _auth = RealtimeAuthLifecycle(
    refreshSession: refreshSession,
    invalidateSession: invalidateSession,
  );

  void connect(String eventId, FutureOr<void> Function() onChanged) {
    dispose();
    onStatus?.call(RealtimeViewState.connecting);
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
      onStatus?.call(RealtimeViewState.syncing);
      await onChanged();
      if (identical(socket, _socket) && socket.connected) {
        socket.emit('join_event', {'eventId': eventId});
        onStatus?.call(RealtimeViewState.connected);
      }
    });
    socket.on('reconnect_attempt', (_) {
      if (!_auth.canReconnect) {
        dispose();
        return;
      }
      socket.auth = {'accessToken': accessToken()};
      onStatus?.call(RealtimeViewState.reconnecting);
    });
    socket.on('auth.session_revoked', (_) async {
      onStatus?.call(RealtimeViewState.accessLost);
      await _auth.sessionRevoked(dispose);
    });
    socket.on('connect_error', (error) async {
      final code = _authErrorCode(error);
      onStatus?.call(
        code == 'AUTH_SESSION_INVALID'
            ? RealtimeViewState.accessLost
            : RealtimeViewState.reconnecting,
      );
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
    for (final topic in const [
      'vote.suggestion_added',
      'vote.ranking_changed',
      'vote.queue_advanced',
      'vote.playback_status_changed',
      'vote.autoplay_changed',
      'vote.access_changed',
    ]) {
      socket.on(topic, (_) async {
        onStatus?.call(RealtimeViewState.syncing);
        await onChanged();
        if (identical(socket, _socket)) {
          onStatus?.call(RealtimeViewState.connected);
        }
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

  void dispose() {
    final socket = _socket;
    _socket = null;
    socket?.dispose();
  }
}

typedef RealtimeViewStateCallback = void Function(RealtimeViewState state);
