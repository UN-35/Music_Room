import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../auth/data/realtime_auth_lifecycle.dart';
import '../ui/music_room_ui.dart';

/// Playlist notifications are projections only. The callback always reloads
/// the authoritative REST snapshot before applying the notification.
class PlaylistRealtime {
  PlaylistRealtime({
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
  void Function(RealtimeViewState state)? onStatus;
  io.Socket? _socket;
  late final RealtimeAuthLifecycle _auth = RealtimeAuthLifecycle(
    refreshSession: refreshSession,
    invalidateSession: invalidateSession,
  );

  void connect(
    String playlistId,
    FutureOr<void> Function(Map<String, Object?>? payload) onChanged,
  ) {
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
      await onChanged(null);
      if (identical(socket, _socket) && socket.connected) {
        socket.emit('join_playlist', {'playlistId': playlistId});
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
    socket.onDisconnect((_) async {
      if (identical(socket, _socket)) {
        onStatus?.call(RealtimeViewState.reconnecting);
        await onChanged(null);
      }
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
      'playlist.metadata_changed',
      'playlist.invitation_changed',
      'playlist.item_added',
      'playlist.item_removed',
      'playlist.item_moved',
      'playlist.deleted',
    ]) {
      socket.on(topic, (value) async {
        onStatus?.call(RealtimeViewState.syncing);
        if (value is Map) {
          await onChanged(Map<String, Object?>.from(value));
        } else {
          await onChanged(null);
        }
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
