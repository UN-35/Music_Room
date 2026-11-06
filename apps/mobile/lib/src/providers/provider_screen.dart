import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/authenticated_scaffold.dart';
import '../auth/application/auth_controller.dart';
import '../auth/domain/auth_models.dart';
import '../ui/music_room_ui.dart';
import 'provider_api.dart';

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
  final query = TextEditingController();
  String provider = 'demo';
  bool configured = true;
  bool connecting = false;
  Timer? _connectionPoll;
  bool _polling = false;
  String get providerLabel =>
      provider == 'spotify' ? 'Spotify' : 'DemoProvider';
  List<Object?> tracks = <Object?>[];
  List<Object?> devices = <Object?>[];
  List<Object?> installations = <Object?>[];
  Map<String, Object?>? connection;
  String? selectedDevice;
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
    query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final values = await Future.wait([
        api.installation(),
        api.installations(),
        api.connections(),
        api.devices(),
        api.configuration(),
      ]);
      if (!mounted) return;
      setState(() {
        installations = values[1] as List<Object?>;
        final connections = values[2] as List<Object?>;
        final configuration = values[4] as Map<String, Object?>;
        provider = configuration['provider']! as String;
        configured = configuration['configured'] == true;
        final matching = connections
            .cast<Map<String, Object?>>()
            .where((item) => item['provider'] == provider)
            .toList();
        connection = matching.isEmpty ? null : matching.first;
        devices = values[3] as List<Object?>;
        selectedDevice ??= devices.isEmpty
            ? null
            : (devices.first as Map<String, Object?>)['id'] as String?;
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
        final authorization = await api.authorizeSpotify();
        if (!mounted) return;
        final uri = Uri.parse(authorization['authorizationUrl']! as String);
        if (uri.scheme != 'https' ||
            uri.host != 'accounts.spotify.com' ||
            !await launchUrl(
              uri,
              mode: LaunchMode.externalApplication,
              webOnlyWindowName: '_blank',
            )) {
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
      final synced = await api.syncDevices(connected['id']! as String);
      if (mounted) {
        setState(() {
          connection = connected;
          devices = synced;
          selectedDevice = devices.isEmpty
              ? null
              : (devices.first as Map<String, Object?>)['id'] as String?;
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
          devices = devices.map((item) {
            final device = item as Map<String, Object?>;
            return {...device, 'isAvailable': false};
          }).toList();
        });
      }
    } on Object catch (value) {
      if (mounted) setState(() => error = _message(value));
    }
  }

  Future<void> _search() async {
    try {
      final found = await api.searchTracks(query.text.trim());
      if (mounted) setState(() => tracks = found);
    } on Object catch (value) {
      if (mounted) setState(() => error = _message(value));
    }
  }

  Future<void> _command(
    String deviceId,
    String action, [
    String? trackId,
  ]) async {
    try {
      final updated = await api.command(deviceId, action, trackId: trackId);
      if (mounted) {
        setState(
          () => devices = devices.map((item) {
            final row = item as Map<String, Object?>;
            return row['id'] == updated['id'] ? updated : row;
          }).toList(),
        );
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
        appBar: AppBar(title: const Text('Music and devices')),
        body: body,
      );
    }
    return MusicRoomSectionScaffold(
      title: 'Music and devices',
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
        const Center(child: AppLoadingState(label: 'Loading music devices…')),
      );
    }
    return _scaffold(
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (error != null) AppErrorState(message: error!, onRetry: _load),
          Text(
            'This phone/app',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('${installations.length} registered installation(s)'),
          const Divider(),
          Text(providerLabel, style: Theme.of(context).textTheme.titleMedium),
          if (!configured)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Spotify setup is not complete yet. Please try again later.',
              ),
            ),
          AppStatusChip(
            label: connection?['status'] == 'connected'
                ? 'Connected'
                : 'Not connected',
            tone: connection?['status'] == 'connected'
                ? AppStatusTone.positive
                : AppStatusTone.warning,
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: configured && !connecting ? _connectAndSync : null,
            icon: const Icon(Icons.sync),
            label: Text(
              connecting
                  ? 'Waiting for Spotify…'
                  : provider == 'spotify' &&
                        connection?['status'] != 'connected'
                  ? 'Connect Spotify'
                  : 'Connect and sync devices',
            ),
          ),
          if (connecting && provider == 'spotify')
            TextButton(
              onPressed: _cancelConnection,
              child: const Text('Cancel'),
            ),
          if (connection != null && connection!['status'] == 'connected')
            TextButton.icon(
              onPressed: _disconnect,
              icon: const Icon(Icons.link_off),
              label: const Text('Disconnect provider'),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: query,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: 'Search $providerLabel',
              suffixIcon: IconButton(
                onPressed: _search,
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          for (final item in tracks) _trackTile(item as Map<String, Object?>),
          const Divider(),
          Text(
            'Playback devices',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (devices.isEmpty)
            AppEmptyState(
              icon: Icons.speaker_group_outlined,
              title: 'No playback devices',
              message: connection?['status'] == 'connected'
                  ? provider == 'spotify'
                        ? 'Open Spotify on your phone or computer, then sync your devices.'
                        : 'Sync DemoProvider to discover simulated devices.'
                  : 'Connect $providerLabel before syncing playback devices.',
              action: FilledButton.icon(
                onPressed: configured && !connecting ? _connectAndSync : null,
                icon: const Icon(Icons.sync),
                label: const Text('Connect and sync'),
              ),
            ),
          RadioGroup<String>(
            groupValue: selectedDevice,
            onChanged: (value) => setState(() => selectedDevice = value),
            child: Column(
              children: [
                for (final item in devices)
                  _deviceTile(item as Map<String, Object?>),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _trackTile(Map<String, Object?> track) => ListTile(
    title: Text(track['title']! as String),
    subtitle: Text((track['artists']! as List<Object?>).join(', ')),
    trailing: IconButton(
      tooltip: 'Play on selected device',
      icon: const Icon(Icons.play_arrow),
      onPressed: selectedDevice == null
          ? null
          : () => _command(selectedDevice!, 'play', track['id']! as String),
    ),
  );

  Widget _deviceTile(Map<String, Object?> device) => RadioListTile<String>(
    value: device['id']! as String,
    title: Text(device['displayName']! as String),
    subtitle: Text(
      '${device['deviceType']} · ${device['playbackStatus'] ?? 'stopped'}',
    ),
    secondary: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Pause this device',
          icon: const Icon(Icons.pause),
          onPressed: () => _command(device['id']! as String, 'pause'),
        ),
        IconButton(
          tooltip: 'Resume this device',
          icon: const Icon(Icons.play_arrow),
          onPressed: () => _command(device['id']! as String, 'resume'),
        ),
      ],
    ),
  );
}
