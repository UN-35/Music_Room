import 'package:socket_io_client/socket_io_client.dart' as io;

class VoteEventsRealtime {
  VoteEventsRealtime({required this.baseUrl, required this.accessToken});
  final Uri baseUrl;
  final String? Function() accessToken;
  io.Socket? _socket;

  void connect(String eventId, void Function() onChanged) {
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
    socket.onConnect((_) => socket.emit('join_event', {'eventId': eventId}));
    for (final topic in const [
      'vote.suggestion_added',
      'vote.ranking_changed',
      'vote.queue_advanced',
      'vote.playback_status_changed',
      'vote.access_changed',
    ]) {
      socket.on(topic, (_) => onChanged());
    }
    socket.onReconnect((_) => onChanged());
  }

  void dispose() {
    _socket?.dispose();
    _socket = null;
  }
}
