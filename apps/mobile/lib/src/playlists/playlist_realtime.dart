import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../auth/data/realtime_auth_lifecycle.dart';

/// Playlist notifications are projections only. The callback always reloads
/// the authoritative REST snapshot before applying the notification.
class PlaylistRealtime {
  PlaylistRealtime({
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
  late final RealtimeAuthLifecycle _auth = RealtimeAuthLifecycle(
    refreshSession: refreshSession,
    invalidateSession: invalidateSession,
  );

  void connect(
    String playlistId,
    FutureOr<void> Function(Map<String, Object?>? payload) onChanged,
  ) {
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
      if (identical(socket, _socket) && socket.connected) {
        socket.emit('join_playlist', {'playlistId': playlistId});
      }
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
    for (final topic in const [
      'playlist.metadata_changed',
      'playlist.invitation_changed',
      'playlist.item_added',
      'playlist.item_removed',
      'playlist.item_moved',
      'playlist.deleted',
    ]) {
      socket.on(topic, (value) {
        if (value is Map) {
          onChanged(Map<String, Object?>.from(value));
        } else {
          onChanged(null);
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
