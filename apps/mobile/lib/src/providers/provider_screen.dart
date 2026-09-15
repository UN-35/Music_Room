import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/application/auth_providers.dart';
import '../auth/data/client_metadata.dart';
import '../auth/data/session_storage.dart';
import 'provider_api.dart';

class MusicDevicesScreen extends ConsumerStatefulWidget {
  const MusicDevicesScreen({super.key});

  @override
  ConsumerState<MusicDevicesScreen> createState() => _MusicDevicesScreenState();
}

class _MusicDevicesScreenState extends ConsumerState<MusicDevicesScreen> {
  late final ProviderApi api;
  final query = TextEditingController(text: 'blue');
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
    final auth = ref.read(authControllerProvider);
    api = ProviderApi(
      auth.baseUrl,
      PlatformClientMetadataProvider(SecureSessionStorage()),
      accessToken: () => auth.accessToken,
      refreshSession: auth.refreshForAuthenticatedRequest,
      invalidateSession: auth.invalidateFromTransport,
    );
    _load();
  }

  @override
  void dispose() {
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
      ]);
      if (!mounted) return;
      setState(() {
        installations = values[1] as List<Object?>;
        final connections = values[2] as List<Object?>;
        connection = connections.isEmpty
            ? null
            : connections.first as Map<String, Object?>;
        devices = values[3] as List<Object?>;
        selectedDevice ??= devices.isEmpty
            ? null
            : (devices.first as Map<String, Object?>)['id'] as String?;
        loading = false;
      });
    } on Object catch (value) {
      if (mounted) {
        setState(() {
          error = value.toString();
          loading = false;
        });
      }
    }
  }

  Future<void> _connectAndSync() async {
    try {
      final connected =
          connection == null || connection!['status'] != 'connected'
          ? await api.connectDemo()
          : connection!;
      final synced = await api.syncDevices(connected['id']! as String);
      if (mounted) {
        setState(() {
          connection = connected;
          devices = synced;
        });
      }
    } on Object catch (value) {
      if (mounted) setState(() => error = value.toString());
    }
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
      if (mounted) setState(() => error = value.toString());
    }
  }

  Future<void> _search() async {
    try {
      final found = await api.searchTracks(query.text.trim());
      if (mounted) setState(() => tracks = found);
    } on Object catch (value) {
      if (mounted) setState(() => error = value.toString());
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
      if (mounted) setState(() => error = value.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Music and devices')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          Text(
            'This phone/app',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('${installations.length} registered installation(s)'),
          const Divider(),
          Text('DemoProvider', style: Theme.of(context).textTheme.titleMedium),
          Text(connection?['status'] as String? ?? 'Not connected'),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _connectAndSync,
            icon: const Icon(Icons.sync),
            label: const Text('Connect and sync devices'),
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
              labelText: 'Search DemoProvider',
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
