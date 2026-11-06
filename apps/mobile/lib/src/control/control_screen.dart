import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../auth/domain/auth_models.dart';
import '../ui/music_room_ui.dart';
import 'control_api.dart';
import 'control_realtime.dart';

typedef AcceptedFriendsLoader = Future<List<Map<String, Object?>>> Function();

class ControlScreen extends StatefulWidget {
  const ControlScreen({
    required this.api,
    required this.currentUserId,
    required this.loadFriends,
    this.realtime,
    this.showAppBar = true,
    super.key,
  });

  final ControlClient api;
  final String currentUserId;
  final AcceptedFriendsLoader loadFriends;
  final ControlRealtimeClient? realtime;
  final bool showAppBar;

  @override
  State<ControlScreen> createState() => _ControlScreenState();
}

class _ControlScreenState extends State<ControlScreen> {
  List<Map<String, Object?>> devices = <Map<String, Object?>>[];
  List<Map<String, Object?>> issued = <Map<String, Object?>>[];
  List<Map<String, Object?>> shared = <Map<String, Object?>>[];
  List<Map<String, Object?>> friends = <Map<String, Object?>>[];
  List<Map<String, Object?>> commands = <Map<String, Object?>>[];
  String? selectedDeviceId;
  String? error;
  bool loading = true;
  int _loadGeneration = 0;
  Timer? _expiryTimer;
  _RetryCommand? _retryCommand;
  RealtimeViewState? _realtimeState;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    widget.realtime?.connect(
      (_) => _load(),
      onStatus: (state) {
        if (mounted) setState(() => _realtimeState = state);
      },
    );
    _expiryTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_load()),
    );
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    widget.realtime?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    try {
      final values = await Future.wait<Object>([
        widget.api.devices(),
        widget.api.issuedGrants(),
        widget.api.sharedGrants(),
        widget.api.history(),
        widget.loadFriends(),
      ]);
      if (!mounted || generation != _loadGeneration) return;
      final nextDevices = values[0] as List<Map<String, Object?>>;
      setState(() {
        devices = nextDevices;
        issued = values[1] as List<Map<String, Object?>>;
        shared = values[2] as List<Map<String, Object?>>;
        commands = values[3] as List<Map<String, Object?>>;
        friends = values[4] as List<Map<String, Object?>>;
        if (!nextDevices.any((row) => row['id'] == selectedDeviceId)) {
          selectedDeviceId = nextDevices.isEmpty
              ? null
              : nextDevices.first['id'] as String?;
        }
        error = null;
        loading = false;
      });
    } on Object catch (value) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        error = _message(value);
        loading = false;
      });
    }
  }

  Map<String, Object?>? get _selected {
    for (final device in devices) {
      if (device['id'] == selectedDeviceId) return device;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(
              title: const Text('Control / Device Sharing'),
              actions: [
                IconButton(
                  tooltip: 'Refresh control state',
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const Key('control-screen'),
          padding: const EdgeInsets.all(16),
          children: [
            if (_realtimeState != null)
              RealtimeStatusBanner(state: _realtimeState!),
            if (loading) const LinearProgressIndicator(),
            if (error != null)
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(error!, key: const Key('control-error')),
                ),
              ),
            if (_retryCommand != null)
              OutlinedButton.icon(
                key: const Key('retry-command'),
                onPressed: () => _submitRetry(_retryCommand!),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry the same command'),
              ),
            _deviceSection('My playback devices', 'owner'),
            const SizedBox(height: 16),
            _deviceSection('Shared with me', 'grantee'),
            const SizedBox(height: 20),
            if (_selected case final device?) _deviceDetails(device),
            if (!loading && devices.isEmpty) ...[
              const Icon(Icons.speaker_group_outlined, size: 40),
              const Text(
                'No controllable devices are currently available.',
                textAlign: TextAlign.center,
              ),
              if (shared.any((grant) => grant['active'] != true))
                const Text(
                  'A shared device is unavailable because its grant was revoked, expired, or access changed.',
                  key: Key('shared-access-unavailable'),
                  textAlign: TextAlign.center,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _deviceSection(String title, String role) {
    final rows = devices.where((row) => row['role'] == role).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        if (rows.isEmpty)
          Text(
            role == 'owner' ? 'No owned devices.' : 'No active shared devices.',
          ),
        for (final device in rows)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Card(
              child: ListTile(
                key: Key('control-device-${device['id']}'),
                selected: selectedDeviceId == device['id'],
                leading: Icon(role == 'owner' ? Icons.speaker : Icons.people),
                title: Text(
                  device['displayName'] as String? ?? 'Playback device',
                ),
                subtitle: Text(
                  '${device['playbackStatus'] ?? 'stopped'} · ${device['provider'] ?? 'provider'}${role == 'grantee' ? ' · owner ${device['ownerUserId']}' : ''}',
                ),
                onTap: () =>
                    setState(() => selectedDeviceId = device['id'] as String?),
              ),
            ),
          ),
      ],
    );
  }

  Widget _deviceDetails(Map<String, Object?> device) {
    final id = device['id']! as String;
    final role = device['role'] as String? ?? 'grantee';
    final permissions = (device['permissions'] as List<Object?>? ?? const [])
        .whereType<String>()
        .toSet();
    final deviceCommands = commands
        .where((command) => command['deviceId'] == id)
        .toList();
    return Column(
      key: Key('control-detail-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          device['displayName'] as String? ?? 'Playback device',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Text(
          'State: ${device['playbackStatus'] ?? 'stopped'} · Track: ${device['canonicalTrackId'] ?? 'none'} · Position: ${device['positionMs'] ?? 0} ms',
          key: const Key('live-device-state'),
        ),
        if (role == 'grantee') Text('Granted: ${permissions.join(', ')}'),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _commandButton(device, 'pause', Icons.pause_rounded),
              const SizedBox(width: 20),
              _commandButton(
                device,
                device['playbackStatus'] == 'paused' ? 'resume' : 'play',
                device['playbackStatus'] == 'paused'
                    ? Icons.play_arrow_rounded
                    : Icons.play_arrow_rounded,
                prominent: true,
              ),
              const SizedBox(width: 20),
              _commandButton(device, 'next', Icons.skip_next_rounded),
            ],
          ),
        ),
        if (role == 'owner') ...[
          const Divider(height: 32),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Device grants',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              FilledButton.icon(
                key: const Key('create-grant'),
                onPressed: friends.isEmpty ? null : () => _editGrant(device),
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Share'),
              ),
            ],
          ),
          if (friends.isEmpty)
            const Text('Add an accepted friend before sharing a device.'),
          for (final grant in issued.where((row) => row['deviceId'] == id))
            _grantTile(device, grant),
        ],
        const Divider(height: 32),
        Text('Command activity', style: Theme.of(context).textTheme.titleLarge),
        if (deviceCommands.isEmpty) const Text('No commands yet.'),
        for (final command in deviceCommands) _commandTile(command),
      ],
    );
  }

  Widget _commandButton(
    Map<String, Object?> device,
    String permission,
    IconData icon, {
    bool prominent = false,
  }) {
    final permissions = (device['permissions'] as List<Object?>? ?? const [])
        .whereType<String>();
    final allowed = permissions.contains(permission);
    return IconButton.filledTonal(
      key: Key('control-$permission-${device['id']}'),
      tooltip: switch (permission) {
        'play' => 'Choose and play a track',
        'pause' => 'Pause playback',
        'resume' => 'Resume playback',
        'next' => 'Skip to next track',
        _ => permission,
      },
      icon: Icon(icon),
      iconSize: prominent ? 32 : 24,
      style: prominent
          ? IconButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
              fixedSize: const Size(64, 64),
            )
          : null,
      onPressed: !allowed
          ? null
          : () => permission == 'play'
                ? _chooseTrack(device)
                : _submit(device, permission),
    );
  }

  Widget _grantTile(Map<String, Object?> device, Map<String, Object?> grant) {
    final active = grant['active'] == true;
    return Card(
      child: ListTile(
        key: Key('grant-${grant['id']}'),
        title: Text(_friendName(grant['granteeUserId'] as String?)),
        subtitle: Text(
          '${(grant['permissions'] as List<Object?>? ?? const []).join(', ')}\n'
          '${active ? 'Active' : 'Unavailable/revoked'} · Expires ${grant['expiresAt'] ?? 'never'}',
        ),
        isThreeLine: true,
        trailing: active
            ? Wrap(
                children: [
                  IconButton(
                    tooltip: 'Update grant',
                    onPressed: () => _editGrant(device, grant: grant),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    key: Key('revoke-${grant['id']}'),
                    tooltip: 'Revoke grant',
                    onPressed: () => _revoke(grant['id']! as String),
                    icon: const Icon(Icons.person_remove_outlined),
                  ),
                ],
              )
            : null,
      ),
    );
  }

  Widget _commandTile(Map<String, Object?> command) {
    final status = command['status'] as String? ?? 'pending';
    final label = switch (status) {
      'pending' => 'Queued',
      'processing' => 'Processing',
      'succeeded' => 'Succeeded',
      _ => 'Failed',
    };
    final failure = command['providerErrorCode'] as String?;
    return ListTile(
      key: Key('command-${command['id']}'),
      leading: Icon(
        status == 'failed'
            ? Icons.error_outline
            : status == 'succeeded'
            ? Icons.check_circle_outline
            : Icons.schedule,
      ),
      title: Text('${command['commandType']} · $label'),
      subtitle: Text(
        'Sequence ${command['sequence']}${failure == null ? '' : ' · ${_failureMessage(failure)}'}',
      ),
    );
  }

  Future<void> _editGrant(
    Map<String, Object?> device, {
    Map<String, Object?>? grant,
  }) async {
    final selected = <String>{
      ...((grant?['permissions'] as List<Object?>?) ?? const <Object?>[])
          .whereType<String>(),
    };
    if (selected.isEmpty) selected.add('pause');
    String? friendId = grant?['granteeUserId'] as String?;
    DateTime? expiry = DateTime.tryParse(grant?['expiresAt'] as String? ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(grant == null ? 'Share device' : 'Update grant'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (grant == null)
                  DropdownButtonFormField<String>(
                    key: const Key('grant-friend'),
                    initialValue: friendId,
                    decoration: const InputDecoration(labelText: 'Friend'),
                    items: [
                      for (final friend in friends)
                        DropdownMenuItem(
                          value: friend['otherUserId'] as String?,
                          child: Text(
                            _friendName(friend['otherUserId'] as String?),
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => friendId = value),
                  ),
                const SizedBox(height: 12),
                for (final permission in controlPermissions)
                  CheckboxListTile(
                    key: Key('permission-$permission'),
                    dense: true,
                    value: selected.contains(permission),
                    title: Text(permission),
                    onChanged: (enabled) => setDialogState(() {
                      if (enabled == true) {
                        selected.add(permission);
                      } else if (selected.length > 1) {
                        selected.remove(permission);
                      }
                    }),
                  ),
                ListTile(
                  key: const Key('grant-expiry'),
                  title: Text(
                    expiry == null
                        ? 'No expiry'
                        : 'Expires ${expiry!.toLocal().toString().split(' ').first}',
                  ),
                  trailing: Wrap(
                    children: [
                      if (expiry != null)
                        IconButton(
                          tooltip: 'Clear expiry',
                          onPressed: () => setDialogState(() => expiry = null),
                          icon: const Icon(Icons.clear),
                        ),
                      IconButton(
                        tooltip: 'Choose expiry',
                        onPressed: () async {
                          final value = await showDatePicker(
                            context: dialogContext,
                            initialDate:
                                expiry ??
                                DateTime.now().add(const Duration(days: 1)),
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365),
                            ),
                          );
                          if (value != null) {
                            setDialogState(
                              () => expiry = DateTime(
                                value.year,
                                value.month,
                                value.day,
                                23,
                                59,
                              ).toUtc(),
                            );
                          }
                        },
                        icon: const Icon(Icons.event),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('save-grant'),
              onPressed: grant == null && friendId == null
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    try {
      if (grant == null) {
        await widget.api.createGrant(
          deviceId: device['id']! as String,
          granteeUserId: friendId!,
          permissions: selected.toList(),
          expiresAt: expiry?.toIso8601String(),
        );
      } else {
        await widget.api.updateGrant(
          grant['id']! as String,
          permissions: selected.toList(),
          expiresAt: expiry?.toIso8601String(),
        );
      }
      await _load();
    } on Object catch (value) {
      if (mounted) setState(() => error = _message(value));
    }
  }

  Future<void> _revoke(String grantId) async {
    try {
      await widget.api.revokeGrant(grantId);
      await _load();
    } on Object catch (value) {
      if (mounted) setState(() => error = _message(value));
    }
  }

  Future<void> _chooseTrack(Map<String, Object?> device) async {
    final trackId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => _TrackSearchSheet(
        api: widget.api,
        deviceName: device['displayName'] as String? ?? 'your device',
      ),
    );
    if (trackId != null) await _submit(device, 'play', trackId: trackId);
  }

  Future<void> _submit(
    Map<String, Object?> device,
    String type, {
    String? trackId,
  }) {
    final retry = _RetryCommand(
      deviceId: device['id']! as String,
      type: type,
      clientMutationId: const Uuid().v4(),
      grantId: device['grantId'] as String?,
      trackId: trackId,
    );
    return _submitRetry(retry);
  }

  Future<void> _submitRetry(_RetryCommand command) async {
    setState(() {
      _retryCommand = null;
      commands = [
        {
          'id': 'optimistic-${command.clientMutationId}',
          'deviceId': command.deviceId,
          'commandType': command.type,
          'sequence': '…',
          'status': 'pending',
        },
        ...commands,
      ];
    });
    try {
      await widget.api.submitCommand(
        deviceId: command.deviceId,
        type: command.type,
        clientMutationId: command.clientMutationId,
        grantId: command.grantId,
        trackId: command.trackId,
      );
      await _load();
    } on ApiFailure catch (value) {
      if (!mounted) return;
      setState(() {
        error = _message(value);
        _retryCommand = value.statusCode == null ? command : null;
      });
      await _load();
    } on Object catch (value) {
      if (!mounted) return;
      setState(() {
        error = _message(value);
        _retryCommand = command;
      });
      await _load();
    }
  }

  String _friendName(String? id) {
    for (final friend in friends) {
      if (friend['otherUserId'] != id) continue;
      final user = friend['user'] as Map<String, Object?>?;
      final public = user?['public'] as Map<String, Object?>?;
      return public?['displayName'] as String? ?? id ?? 'Friend';
    }
    return id ?? 'Friend';
  }

  String _message(Object value) => value is ApiFailure
      ? _failureMessage(value.code)
      : 'The control service is unavailable. You can retry safely.';

  String _failureMessage(String code) => switch (code) {
    'CONTROL_COMMAND_DENIED' =>
      'Control access changed. Refreshing this device and grant.',
    _ => providerFailureMessage(code),
  };
}

class _TrackSearchSheet extends StatefulWidget {
  const _TrackSearchSheet({required this.api, required this.deviceName});

  final ControlClient api;
  final String deviceName;

  @override
  State<_TrackSearchSheet> createState() => _TrackSearchSheetState();
}

class _TrackSearchSheetState extends State<_TrackSearchSheet> {
  final _query = TextEditingController();
  Timer? _debounce;
  List<Map<String, Object?>> _tracks = const [];
  bool _searching = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        _tracks = const [];
        _searching = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(query));
  }

  Future<void> _search(String query) async {
    try {
      final results = await widget.api.searchTracks(query);
      if (!mounted || _query.text.trim() != query) return;
      setState(() {
        _tracks = results;
        _searching = false;
      });
    } on Object catch (value) {
      if (!mounted || _query.text.trim() != query) return;
      setState(() {
        _searching = false;
        _error = value is ApiFailure
            ? providerFailureMessage(value.code)
            : 'Search is unavailable. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final availableHeight = MediaQuery.sizeOf(context).height - keyboard;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 12,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SizedBox(
        height: (availableHeight * 0.82).clamp(280.0, 640.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Play on ${widget.deviceName}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Search for a song or artist',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('control-track-query'),
              controller: _query,
              autofocus: true,
              onChanged: _onQueryChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'What do you want to play?',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _query.clear();
                          _onQueryChanged('');
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
                filled: true,
                fillColor: colors.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_searching) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!, style: TextStyle(color: colors.error)),
              ),
            Expanded(
              child: _tracks.isEmpty && !_searching && _error == null
                  ? Center(
                      child: Text(
                        _query.text.isEmpty
                            ? 'Start typing to find music'
                            : 'No tracks found',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: _tracks.length,
                      itemBuilder: (context, index) {
                        final track = _tracks[index];
                        final artists =
                            (track['artists'] as List<Object?>? ?? const [])
                                .whereType<String>()
                                .join(', ');
                        return ListTile(
                          key: Key('control-track-${track['id']}'),
                          leading: CircleAvatar(
                            backgroundColor: colors.primaryContainer,
                            foregroundColor: colors.onPrimaryContainer,
                            child: const Icon(Icons.music_note_rounded),
                          ),
                          title: Text(track['title'] as String? ?? 'Track'),
                          subtitle: Text(artists),
                          trailing: const Icon(Icons.play_circle_outline),
                          onTap: () =>
                              Navigator.pop(context, track['id'] as String?),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RetryCommand {
  const _RetryCommand({
    required this.deviceId,
    required this.type,
    required this.clientMutationId,
    this.grantId,
    this.trackId,
  });

  final String deviceId;
  final String type;
  final String clientMutationId;
  final String? grantId;
  final String? trackId;
}
