import 'dart:async';

import 'package:flutter/material.dart';

import '../app/authenticated_scaffold.dart';
import '../auth/application/auth_controller.dart';
import '../auth/domain/auth_models.dart';
import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';
import 'provider_api.dart';
import 'spotify_auth_launcher.dart';

class MusicDevicesScreen extends StatefulWidget {
  const MusicDevicesScreen({
    required this.api,
    this.auth,
    this.navigator,
    this.embedded = false,
    super.key,
  });

  final ProviderClient api;
  final AuthController? auth;
  final MusicRoomSectionNavigator? navigator;
  final bool embedded;

  @override
  State<MusicDevicesScreen> createState() => _MusicDevicesScreenState();
}

class _MusicDevicesScreenState extends State<MusicDevicesScreen> {
  late final ProviderClient api;
  String provider = 'demo';
  bool configured = true;
  bool connecting = false;
  Timer? _connectionPoll;
  bool _polling = false;
  String get providerLabel =>
      provider == 'spotify' ? 'Spotify' : 'DemoProvider';
  Map<String, Object?>? connection;
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    api = widget.api;
    _load();
  }

  @override
  void dispose() {
    _connectionPoll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final values = await Future.wait([
        api.connections(),
        api.configuration(),
      ]);
      if (!mounted) return;
      setState(() {
        final connections = values[0] as List<Object?>;
        final configuration = values[1] as Map<String, Object?>;
        provider = configuration['provider']! as String;
        configured = configuration['configured'] == true;
        final matching = connections
            .cast<Map<String, Object?>>()
            .where((item) => item['provider'] == provider)
            .toList();
        connection = matching.isEmpty ? null : matching.first;
        loading = false;
        error = null;
      });
    } on Object catch (value) {
      if (mounted) {
        setState(() {
          error = _message(value);
          loading = false;
        });
      }
    }
  }

  Future<void> _connectAndSync() async {
    if (connecting) return;
    setState(() {
      connecting = true;
      error = null;
    });
    try {
      if (provider == 'spotify' && connection?['status'] != 'connected') {
        final opened = await launchSpotifyAuthorization(() async {
          final authorization = await api.authorizeSpotify();
          final uri = Uri.parse(authorization['authorizationUrl']! as String);
          if (uri.scheme != 'https' || uri.host != 'accounts.spotify.com') {
            throw const ApiFailure(
              message: 'Invalid Spotify authorization URL.',
            );
          }
          return uri;
        });
        if (!mounted) return;
        if (!opened) {
          throw const ApiFailure(
            message:
                'Could not open Spotify. Allow the browser tab and try again.',
          );
        }
        if (!mounted) return;
        _connectionPoll?.cancel();
        _connectionPoll = Timer.periodic(
          const Duration(seconds: 3),
          (timer) => _checkSpotifyConnection(timer),
        );
        return;
      }
      final connected =
          connection == null || connection!['status'] != 'connected'
          ? await api.connectDemo()
          : connection!;
      await api.syncDevices(connected['id']! as String);
      if (mounted) {
        setState(() {
          connection = connected;
          connecting = false;
        });
      }
    } on Object catch (value) {
      if (mounted) {
        setState(() {
          error = _message(value);
          connecting = false;
        });
      }
    }
  }

  Future<void> _checkSpotifyConnection(Timer timer) async {
    if (_polling || !mounted) return;
    if (timer.tick > 200) {
      _cancelConnection();
      setState(() => error = 'Spotify connection expired. Please try again.');
      return;
    }
    _polling = true;
    try {
      final connections = await api.connections();
      if (!mounted || !timer.isActive) return;
      final matching = connections.cast<Map<String, Object?>>().where(
        (row) => row['provider'] == 'spotify' && row['status'] == 'connected',
      );
      if (matching.isNotEmpty) {
        timer.cancel();
        setState(() {
          connection = matching.first;
          connecting = false;
        });
        await _connectAndSync();
      }
    } on Object catch (value) {
      timer.cancel();
      if (mounted) {
        setState(() {
          error = _message(value);
          connecting = false;
        });
      }
    } finally {
      _polling = false;
    }
  }

  void _cancelConnection() {
    _connectionPoll?.cancel();
    setState(() => connecting = false);
  }

  Future<void> _disconnect() async {
    final current = connection;
    if (current == null) return;
    try {
      await api.disconnect(current['id']! as String);
      if (mounted) {
        setState(() {
          connection = {...current, 'status': 'disconnected'};
        });
      }
    } on Object catch (value) {
      if (mounted) setState(() => error = _message(value));
    }
  }

  String _message(Object value) {
    if (value is ApiFailure) {
      if (value.code == 'REQUEST_FAILED') return value.message;
      return providerFailureMessage(value.code);
    }
    return safeFailureMessage(value);
  }

  Widget _scaffold(Widget body) {
    if (widget.embedded) return body;
    final auth = widget.auth;
    final navigator = widget.navigator;
    if (auth == null || navigator == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Provider')),
        body: body,
      );
    }
    return MusicRoomSectionScaffold(
      title: 'Provider',
      auth: auth,
      section: MusicRoomSection.settings,
      navigator: navigator,
      embedded: widget.embedded,
      body: body,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return _scaffold(
        const Center(child: AppLoadingState(label: 'Loading provider…')),
      );
    }
    return _scaffold(
      ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          if (error != null) AppErrorState(message: error!, onRetry: _load),
          Text(
            'Bring your music into the room',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          Text(
            'Connect a music provider to search tracks and play them on your devices.',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.textMuted),
          ),
          const SizedBox(height: 20),
          _providerCard(context),
          if (connecting && provider == 'spotify')
            TextButton(
              onPressed: _cancelConnection,
              child: const Text('Cancel connection'),
            ),
          if (connection != null && connection!['status'] == 'connected')
            TextButton.icon(
              onPressed: _disconnect,
              icon: const Icon(Icons.link_off),
              label: const Text('Disconnect provider'),
            ),
        ],
      ),
    );
  }

  Widget _providerCard(BuildContext context) {
    final connected = connection?['status'] == 'connected';
    final isSpotify = provider == 'spotify';
    final label = connecting
        ? 'Waiting for Spotify…'
        : connected
        ? 'Refresh connection'
        : isSpotify
        ? 'Connect Spotify'
        : 'Connect provider';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isSpotify
                        ? const Color(0xFF1DB954).withValues(alpha: 0.14)
                        : AppColors.surfaceHighlight,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  alignment: Alignment.center,
                  child: isSpotify
                      ? const _SpotifyLogo(size: 28)
                      : Icon(
                          Icons.graphic_eq_rounded,
                          color: AppColors.accent,
                          size: 27,
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        providerLabel,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        connected ? 'Ready to play' : 'Music provider',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
                AppStatusChip(
                  label: connected ? 'Connected' : 'Not connected',
                  tone: connected
                      ? AppStatusTone.positive
                      : AppStatusTone.warning,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              connected
                  ? 'Your account is linked. Open Devices to choose where music plays.'
                  : 'Link your account to search tracks and use your playback devices in Music Room.',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: AppColors.textMuted),
            ),
            if (!configured) ...[
              const SizedBox(height: 12),
              Text(
                'Spotify setup is not complete yet. Please try again later.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.surfaceRaised,
                  foregroundColor: AppColors.textPrimary,
                  side: BorderSide(color: AppColors.divider),
                ),
                onPressed: configured && !connecting ? _connectAndSync : null,
                icon: connecting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : isSpotify && !connected
                    ? const _SpotifyLogo(size: 22)
                    : Icon(
                        connected ? Icons.sync_rounded : Icons.link_rounded,
                        size: 21,
                      ),
                label: Text(label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotifyLogo extends StatelessWidget {
  const _SpotifyLogo({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _SpotifyLogoPainter()),
  );
}

class _SpotifyLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final circle = Paint()..color = const Color(0xFF1DB954);
    canvas.drawCircle(size.center(Offset.zero), size.width / 2, circle);

    final line = Paint()
      ..color = const Color(0xFF101012)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.075
      ..strokeCap = StrokeCap.round;
    final arcs = [
      (0.23, 0.34, 0.77, 0.43),
      (0.27, 0.49, 0.74, 0.56),
      (0.31, 0.63, 0.70, 0.68),
    ];
    for (final (left, top, right, bottom) in arcs) {
      final path = Path()
        ..moveTo(size.width * left, size.height * top)
        ..quadraticBezierTo(
          size.width * 0.52,
          size.height * (top - 0.12),
          size.width * right,
          size.height * bottom,
        );
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(covariant _SpotifyLogoPainter oldDelegate) => false;
}
