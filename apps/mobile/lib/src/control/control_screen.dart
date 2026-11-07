import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../auth/domain/auth_models.dart';
import '../ui/app_colors.dart';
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
    this.selectedDevice,
    this.restoreSelection,
    this.onOpenDevices,
    this.loadPlaylists,
    this.showAppBar = true,
    this.playbackOnly = false,
    super.key,
  });

  final ValueNotifier<String?>? selectedDevice;
  final Future<void>? restoreSelection;
  final ControlClient api;
  final String currentUserId;
  final AcceptedFriendsLoader loadFriends;
  final ControlRealtimeClient? realtime;
  final bool showAppBar;
  final bool playbackOnly;
  final VoidCallback? onOpenDevices;
  final AcceptedFriendsLoader? loadPlaylists;

  @override
  State<ControlScreen> createState() => ControlScreenState();
}

class ControlScreenState extends State<ControlScreen> {
  Future<void> refresh() {
    if (!widget.playbackOnly) setState(() => loading = true);
    return _load();
  }

  List<Map<String, Object?>> devices = <Map<String, Object?>>[];
  List<Map<String, Object?>> issued = <Map<String, Object?>>[];
  List<Map<String, Object?>> shared = <Map<String, Object?>>[];
  List<Map<String, Object?>> friends = <Map<String, Object?>>[];
  List<Map<String, Object?>> commands = <Map<String, Object?>>[];
  String? selectedDeviceId;
  String? error;
  bool loading = true;
  bool _playbackUnavailable = false;
  String? _failedPlaybackDevice;
  int _loadGeneration = 0;
  int _activeLoads = 0;
  Timer? _expiryTimer;
  _RetryCommand? _retryCommand;
  RealtimeViewState? _realtimeState;
  final Map<String, _PendingCommand> _pendingCommands = {};
  final Map<String, Map<String, Object?>> _tracks = {};
  final Set<String> _loadingTracks = {};
  final Map<String, bool> _shuffleEnabled = {};
  final Map<String, int> _repeatMode = {};
  final Map<String, double> _volumeLevels = {};
  final Map<String, double> _seekPositions = {};
  final Set<String> _changingVolume = {};

  @override
  void initState() {
    super.initState();
    selectedDeviceId = widget.selectedDevice?.value;
    widget.selectedDevice?.addListener(_selectionChanged);
    unawaited(_load());
    widget.realtime?.connect(
      (_) => _load(),
      onStatus: (state) {
        if (mounted) setState(() => _realtimeState = state);
      },
    );
    _expiryTimer = Timer.periodic(
      Duration(seconds: widget.playbackOnly ? 5 : 30),
      (_) {
        if (_activeLoads == 0) unawaited(_load());
      },
    );
  }

  @override
  void dispose() {
    widget.selectedDevice?.removeListener(_selectionChanged);
    _expiryTimer?.cancel();
    widget.realtime?.dispose();
    super.dispose();
  }

  void _selectionChanged() {
    if (!mounted) return;
    setState(() => selectedDeviceId = widget.selectedDevice?.value);
    unawaited(_load());
  }

  void _selectDevice(String? id) {
    setState(() => selectedDeviceId = id);
    widget.selectedDevice?.value = id;
  }

  Future<void> _load() async {
    _activeLoads++;
    final generation = ++_loadGeneration;
    try {
      if (widget.restoreSelection != null) await widget.restoreSelection;
      if (!mounted || generation != _loadGeneration) return;
      final values = await Future.wait<Object>([
        widget.api.devices(),
        widget.playbackOnly
            ? Future.value(<Map<String, Object?>>[])
            : widget.api.issuedGrants(),
        widget.playbackOnly
            ? Future.value(<Map<String, Object?>>[])
            : widget.api.sharedGrants(),
        widget.api.history(),
        widget.loadFriends(),
      ]);
      if (!mounted || generation != _loadGeneration) return;
      final nextDevices = [...values[0] as List<Map<String, Object?>>];
      var nextSelectedId = widget.selectedDevice?.value ?? selectedDeviceId;
      if (!nextDevices.any((row) => row['id'] == nextSelectedId)) {
        nextSelectedId = nextDevices.isEmpty
            ? null
            : (nextDevices.where(_deviceAvailable).firstOrNull ??
                      nextDevices.first)['id']
                  as String?;
      }
      Object? playbackError;
      if (widget.playbackOnly && nextSelectedId != null) {
        try {
          final playback = await widget.api.playback(nextSelectedId);
          if (!mounted || generation != _loadGeneration) return;
          final index = nextDevices.indexWhere(
            (row) => row['id'] == nextSelectedId,
          );
          nextDevices[index] = playback;
          if (playback['volumePercent'] is num &&
              !_changingVolume.contains(nextSelectedId)) {
            _volumeLevels[nextSelectedId] = (playback['volumePercent'] as num)
                .toDouble()
                .clamp(0, 100);
          }
          if (playback['shuffleEnabled'] is bool &&
              !_pendingCommands.containsKey(
                _actionKey(nextSelectedId, 'shuffle'),
              )) {
            _shuffleEnabled[nextSelectedId] =
                playback['shuffleEnabled'] as bool;
          }
          if (playback['repeatMode'] is String &&
              !_pendingCommands.containsKey(
                _actionKey(nextSelectedId, 'repeat'),
              )) {
            _repeatMode[nextSelectedId] = [
              'off',
              'track',
              'context',
            ].indexOf(playback['repeatMode'] as String).clamp(0, 2);
          }
          final track = playback['track'];
          if (track is Map<String, Object?> && track['id'] is String) {
            _tracks[track['id'] as String] = track;
          }
        } catch (value) {
          playbackError = value;
        }
      }
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        selectedDeviceId = nextSelectedId;
        devices = nextDevices;
        issued = values[1] as List<Map<String, Object?>>;
        shared = values[2] as List<Map<String, Object?>>;
        commands = values[3] as List<Map<String, Object?>>;
        friends = values[4] as List<Map<String, Object?>>;
        // Only commands submitted by this view can produce a new command error.
        // Historical failures do not describe the current live provider state.
        if (widget.playbackOnly && playbackError == null) {
          _failedPlaybackDevice = null;
        }
        final commandError = _reconcilePendingCommands();
        final updating =
            _pendingCommands.isNotEmpty &&
            playbackError is ApiFailure &&
            playbackError.code == 'CONTROL_PLAYBACK_UNAVAILABLE';
        _playbackUnavailable = playbackError != null && !updating;
        error = playbackError == null || updating
            ? commandError
            : _message(playbackError);
        loading = false;
      });
      if (widget.playbackOnly && !_playbackUnavailable) {
        unawaited(_loadTrack(_selected));
      }
      if (widget.selectedDevice?.value != selectedDeviceId) {
        widget.selectedDevice?.value = selectedDeviceId;
      }
    } on Object catch (value) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        error = _message(value);
        _playbackUnavailable = widget.playbackOnly;
        if (!widget.playbackOnly) devices = [];
        loading = false;
      });
    } finally {
      _activeLoads--;
    }
  }

  String _actionKey(String deviceId, String type) =>
      '$deviceId:${const {'play', 'pause', 'resume', 'stop'}.contains(type) ? 'playback' : type}';

  String? _reconcilePendingCommands() {
    String? failure;
    _pendingCommands.removeWhere((_, pending) {
      if (!devices.any((device) => device['id'] == pending.command.deviceId)) {
        return true;
      }
      final result = commands
          .where(
            (row) =>
                row['id'] == pending.id ||
                row['clientMutationId'] == pending.command.clientMutationId,
          )
          .firstOrNull;
      if (result?['status'] == 'failed') {
        if (pending.command.deviceId == selectedDeviceId) {
          _failedPlaybackDevice = selectedDeviceId;
        }
        failure = providerFailureMessage(
          result?['providerErrorCode'] as String?,
        );
      }
      if (result?['status'] == 'succeeded' &&
          pending.command.deviceId == _failedPlaybackDevice) {
        _failedPlaybackDevice = null;
      }
      return result?['status'] == 'succeeded' || result?['status'] == 'failed';
    });
    return failure;
  }

  Widget _controlIcon(
    String deviceId,
    String type,
    IconData icon, {
    double size = 24,
    Color? color,
  }) => _pendingCommands.containsKey(_actionKey(deviceId, type))
      ? SizedBox.square(
          dimension: size,
          child: CircularProgressIndicator(
            key: Key('control-loading-$type-$deviceId'),
            strokeWidth: 2.5,
            color: color ?? Theme.of(context).colorScheme.primary,
            semanticsLabel: 'Updating playback',
          ),
        )
      : Icon(icon);

  Future<void> _loadTrack(Map<String, Object?>? device) async {
    final id = device?['canonicalTrackId'] as String?;
    if (id == null || _tracks.containsKey(id) || !_loadingTracks.add(id)) {
      return;
    }
    try {
      final track = await widget.api.track(id);
      if (mounted) setState(() => _tracks[id] = track);
    } catch (_) {
      // Keep playback available even when catalog details cannot be loaded.
    } finally {
      if (mounted) setState(() => _loadingTracks.remove(id));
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
    final selected = _selected;
    return Scaffold(
      backgroundColor:
          widget.playbackOnly && Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF0D0D0F)
          : null,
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
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: widget.playbackOnly ? 480 : double.infinity,
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              key: const Key('control-screen'),
              padding: EdgeInsets.fromLTRB(
                widget.playbackOnly ? 20 : 16,
                8,
                widget.playbackOnly ? 20 : 16,
                16,
              ),
              children: [
                if (_realtimeState != null &&
                    (!widget.playbackOnly ||
                        _realtimeState == RealtimeViewState.reconnecting ||
                        _realtimeState == RealtimeViewState.accessLost))
                  RealtimeStatusBanner(state: _realtimeState!),
                if (loading)
                  MusicRoomSkeleton(
                    key: Key(
                      widget.playbackOnly
                          ? 'home-skeleton'
                          : 'devices-skeleton',
                    ),
                    player: widget.playbackOnly,
                  ),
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
                if (!loading && widget.playbackOnly) ...[
                  _trackSearchBar(selected),
                  const SizedBox(height: 16),
                ],
                if (!loading && selected != null && widget.playbackOnly) ...[
                  _nowPlayingCard(selected),
                  const SizedBox(height: 10),
                  _volumeControl(selected),
                  const SizedBox(height: 10),
                  _upNextCard(selected),
                ],
                if (!loading && !widget.playbackOnly) ...[
                  _deviceSection('Playback devices', 'owner'),
                  const SizedBox(height: 16),
                  _deviceSection('Shared with me', 'grantee'),
                  const SizedBox(height: 20),
                ],
                if (!loading && !widget.playbackOnly && selected != null) ...[
                  _deviceGrants(selected),
                ],
                if (!loading && error == null && devices.isEmpty) ...[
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
        ),
      ),
    );
  }

  bool _deviceAvailable(Map<String, Object?> device) =>
      device['isAvailable'] == true && device['canPlay'] == true;

  Widget _availabilityIcon(Map<String, Object?> device, {double size = 24}) {
    final available = _deviceAvailable(device);
    return Icon(
      available ? Icons.speaker_rounded : Icons.speaker_notes_off_rounded,
      size: size,
      color: available ? null : Theme.of(context).colorScheme.error,
    );
  }

  Widget _trackSearchBar(Map<String, Object?>? device) => SizedBox(
    height: 50,
    child: TextField(
      key: const Key('search-playback-track'),
      readOnly: true,
      showCursor: false,
      onTap: () => _chooseTrack(device),
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(
        fillColor: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF18181B)
            : AppColors.surface,
        hintText: 'Search songs or artists',
        prefixIcon: const Icon(Icons.search_rounded, size: 22),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: AppColors.divider.withValues(alpha: 0.7),
          ),
        ),
      ),
    ),
  );

  Map<String, Object?>? _currentTrack(Map<String, Object?> device) =>
      _playbackUnavailable ? null : _tracks[device['canonicalTrackId']];

  String _trackTitle(Map<String, Object?> device) {
    if (_playbackUnavailable) return 'Playback unavailable';
    final trackId = device['canonicalTrackId'];
    return _currentTrack(device)?['title'] as String? ??
        (_loadingTracks.contains(trackId)
            ? 'Loading track…'
            : trackId != null || device['playbackStatus'] == 'playing'
            ? 'Track details unavailable'
            : 'No track playing');
  }

  Widget _nowPlayingCard(Map<String, Object?> device) {
    final playing =
        !_playbackUnavailable &&
        _failedPlaybackDevice != device['id'] &&
        device['playbackStatus'] == 'playing';
    final artists = (_currentTrack(device)?['artists'] as List? ?? []).join(
      ', ',
    );
    final permissions = (device['permissions'] as List? ?? [])
        .whereType<String>()
        .toSet();
    final id = device['id']! as String;
    return Card(
      key: const Key('selected-playback-device'),
      color: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF18181B)
          : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: AppColors.divider.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: playing ? AppColors.accent : AppColors.textMuted,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${_playbackUnavailable
                        ? 'Unavailable'
                        : playing
                        ? 'Playing'
                        : 'Paused'} in ${device['displayName'] ?? 'selected device'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
                IconButton(
                  key: Key('control-queue-$id'),
                  tooltip: 'Add songs or a playlist to the queue',
                  visualDensity: VisualDensity.compact,
                  onPressed:
                      _deviceAvailable(device) &&
                          permissions.contains('queue') &&
                          !_pendingCommands.containsKey(_actionKey(id, 'queue'))
                      ? () => _chooseTrack(device, command: 'queue')
                      : null,
                  icon: _controlIcon(
                    id,
                    'queue',
                    Icons.queue_music_rounded,
                    size: 20,
                  ),
                  color: AppColors.textMuted,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Container(
              key: const Key('home-player-artwork'),
              height: 176,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: playing
                      ? const [Color(0xFF202809), Color(0xFFA6DC1B)]
                      : [AppColors.surfaceHighlight, AppColors.surfaceRaised],
                ),
              ),
              alignment: Alignment.center,
              child: _PlaybackWave(playing: playing, artwork: true),
            ),
            const SizedBox(height: 14),
            Text(
              _trackTitle(device),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 24,
                height: 1.15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              _playbackUnavailable
                  ? 'Pull down to retry'
                  : artists.isNotEmpty
                  ? artists
                  : 'Search for a song to get started',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.25,
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 10),
            _trackProgress(device),
            const SizedBox(height: 10),
            _deviceDetails(device),
          ],
        ),
      ),
    );
  }

  String _formatTime(num milliseconds) {
    final seconds = milliseconds.toInt() ~/ 1000;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _trackProgress(Map<String, Object?> device) {
    final duration =
        (_currentTrack(device)?['durationMs'] as num?)?.toDouble() ?? 0;
    final id = device['id']! as String;
    final seekKey = '$id:${device['canonicalTrackId']}';
    final position =
        (_seekPositions[seekKey] ??
                (device['positionMs'] as num?)?.toDouble() ??
                0)
            .clamp(0.0, duration);
    final canSeek =
        _deviceAvailable(device) &&
        (device['permissions'] as List? ?? []).contains('seek') &&
        duration > 0;
    Future<void> seek(double value) async {
      await _submit(device, 'seek', value: value.round());
      if (mounted) setState(() => _seekPositions.remove(seekKey));
    }

    Widget jump(String label, int delta) => TextButton(
      key: Key('control-seek-$delta-$id'),
      onPressed: canSeek
          ? () => seek((position + delta * 1000).clamp(0.0, duration))
          : null,
      style: TextButton.styleFrom(
        minimumSize: const Size(46, 28),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: AppColors.textPrimary,
        backgroundColor: AppColors.surfaceRaised,
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      child: Text(label),
    );
    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            padding: EdgeInsets.zero,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            activeTrackColor: AppColors.accent,
            inactiveTrackColor: AppColors.surfaceHighlight,
            thumbColor: AppColors.accent,
          ),
          child: SizedBox(
            height: 14,
            child: Slider(
              key: Key('control-progress-$id'),
              min: 0,
              max: duration > 0 ? duration : 1,
              value: position,
              onChanged: canSeek
                  ? (value) => setState(() => _seekPositions[seekKey] = value)
                  : null,
              onChangeEnd: canSeek ? seek : null,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                _formatTime(position),
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
            jump('−10s', -10),
            const SizedBox(width: 8),
            jump('+10s', 10),
            Expanded(
              child: Text(
                _formatTime(duration),
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _volumeControl(Map<String, Object?> device) {
    final id = device['id']! as String;
    final value = _volumeLevels.putIfAbsent(id, () => 50);
    final allowed =
        _deviceAvailable(device) &&
        (device['permissions'] as List? ?? []).contains('volume');
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          Icon(Icons.volume_down_rounded, size: 20, color: AppColors.textMuted),
          const SizedBox(width: 12),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                padding: EdgeInsets.zero,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                activeTrackColor: AppColors.accent,
                inactiveTrackColor: AppColors.surfaceHighlight,
                thumbColor: AppColors.accent,
              ),
              child: Slider(
                key: Key('control-volume-$id'),
                value: value,
                min: 0,
                max: 100,
                label: '${value.round()}%',
                onChangeStart: allowed ? (_) => _changingVolume.add(id) : null,
                onChanged: allowed
                    ? (value) => setState(() => _volumeLevels[id] = value)
                    : null,
                onChangeEnd: allowed
                    ? (value) async {
                        await _submit(device, 'volume', value: value.round());
                        _changingVolume.remove(id);
                      }
                    : null,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Icon(Icons.volume_up_rounded, size: 20, color: AppColors.textMuted),
        ],
      ),
    );
  }

  Widget _upNextCard(Map<String, Object?> device) {
    final next = device['nextTrack'] as Map<String, Object?>?;
    final fromEvent = device['nextFromEvent'] as Map<String, Object?>?;
    final action = next == null ? 'queue' : 'next';
    final allowed =
        _deviceAvailable(device) &&
        (device['permissions'] as List? ?? []).contains(action) &&
        !_pendingCommands.containsKey(
          _actionKey(device['id'] as String, action),
        );
    final artists = (next?['artists'] as List? ?? []).join(', ');
    final subtitle = next == null
        ? fromEvent != null
              ? 'Suggest a track in ${fromEvent['title']}'
              : 'Add a track to the queue'
        : '${next['title']}${artists.isEmpty ? '' : ' · $artists'}';
    return Card(
      key: const Key('home-up-next'),
      color: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF18181B)
          : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AppColors.divider.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.surfaceRaised,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.queue_music_rounded,
                color: AppColors.accent,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fromEvent == null
                        ? 'UP NEXT'
                        : 'UP NEXT · ${fromEvent['title']}'.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const Key('home-up-next-action'),
              tooltip: next == null
                  ? 'Add a track to the queue'
                  : 'Play next track',
              onPressed: !allowed
                  ? null
                  : next == null
                  ? () => _chooseTrack(device, command: 'queue')
                  : () => _submit(device, 'next'),
              icon: Icon(
                next == null ? Icons.add_rounded : Icons.skip_next_outlined,
                size: 22,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _deviceSection(String title, String role) {
    final rows = devices.where((row) => row['role'] == role).toList()
      ..sort((a, b) {
        final availableOrder =
            (_deviceAvailable(b) ? 1 : 0) - (_deviceAvailable(a) ? 1 : 0);
        return availableOrder != 0
            ? availableOrder
            : (a['displayName'] as String? ?? '').compareTo(
                b['displayName'] as String? ?? '',
              );
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            if (role == 'owner')
              IconButton(
                key: const Key('refresh-devices'),
                tooltip: 'Refresh devices',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: refresh,
              ),
          ],
        ),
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
                leading: role == 'owner'
                    ? _availabilityIcon(device)
                    : Icon(
                        Icons.people_alt_rounded,
                        color: _deviceAvailable(device)
                            ? null
                            : Theme.of(context).colorScheme.error,
                      ),
                title: Text(
                  device['displayName'] as String? ?? 'Playback device',
                ),
                subtitle: Text(
                  '${_deviceAvailable(device) ? device['playbackStatus'] ?? 'stopped' : 'Unavailable'} · ${device['provider'] ?? 'provider'}${role == 'grantee' ? ' · owner ${device['ownerUserId']}' : ''}',
                ),
                onTap: () => _selectDevice(device['id'] as String?),
              ),
            ),
          ),
      ],
    );
  }

  Widget _deviceDetails(Map<String, Object?> device) {
    final id = device['id']! as String;
    final disabledPlayback =
        _playbackUnavailable || _failedPlaybackDevice == id;
    final action =
        _pendingCommands[_actionKey(id, 'pause')]?.command.type ??
        (_playbackUnavailable || _failedPlaybackDevice == id
            ? 'resume'
            : device['playbackStatus'] == 'playing'
            ? 'pause'
            : 'resume');
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: math.max(280, constraints.maxWidth),
          child: Row(
            key: Key('control-detail-$id'),
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _commandButton(
                device,
                'shuffle',
                Icons.shuffle_rounded,
                compact: true,
              ),
              _commandButton(device, 'previous', Icons.skip_previous_rounded),
              _commandButton(
                device,
                action,
                disabledPlayback || action == 'pause'
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                prominent: true,
              ),
              _commandButton(device, 'next', Icons.skip_next_rounded),
              _commandButton(
                device,
                'repeat',
                Icons.repeat_rounded,
                compact: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _deviceGrants(Map<String, Object?> device) {
    final id = device['id']! as String;
    final role = device['role'] as String? ?? 'grantee';
    if (role != 'owner') return const SizedBox.shrink();
    return Column(
      key: Key('control-grants-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
    );
  }

  Widget _commandButton(
    Map<String, Object?> device,
    String permission,
    IconData icon, {
    bool prominent = false,
    bool compact = false,
  }) {
    final permissions = (device['permissions'] as List<Object?>? ?? const [])
        .whereType<String>();
    final deviceId = device['id']! as String;
    final busy = _pendingCommands.containsKey(_actionKey(deviceId, permission));
    final playbackDisabled =
        prominent &&
        (_playbackUnavailable || _failedPlaybackDevice == deviceId);
    final allowed =
        permissions.contains(permission) &&
        _deviceAvailable(device) &&
        !busy &&
        !playbackDisabled;
    final active = permission == 'shuffle'
        ? _shuffleEnabled[deviceId] == true
        : permission == 'repeat' && (_repeatMode[deviceId] ?? 0) != 0;
    final diameter = prominent
        ? 72.0
        : compact
        ? 40.0
        : 52.0;
    final button = IconButton.filledTonal(
      key: Key('control-$permission-${device['id']}'),
      tooltip: switch (permission) {
        'play' => 'Choose and play a track',
        'pause' => 'Pause playback',
        'resume' => 'Resume playback',
        'next' => 'Skip to next track',
        'previous' => 'Previous track',
        'shuffle' => 'Toggle shuffle',
        'repeat' => 'Change repeat mode',
        _ => permission,
      },
      icon: _controlIcon(
        deviceId,
        permission,
        icon,
        size: prominent ? 32 : 24,
        color: prominent ? AppColors.onAccent : null,
      ),
      iconSize: prominent
          ? 32
          : compact
          ? 22
          : 28,
      style: IconButton.styleFrom(
        backgroundColor: prominent
            ? AppColors.accent
            : compact
            ? Colors.transparent
            : AppColors.surfaceRaised,
        foregroundColor: prominent
            ? AppColors.onAccent
            : active
            ? AppColors.accent
            : compact
            ? AppColors.textMuted
            : AppColors.textPrimary,
        disabledBackgroundColor: prominent
            ? AppColors.surfaceHighlight
            : compact
            ? Colors.transparent
            : AppColors.surfaceRaised,
        disabledForegroundColor: AppColors.textMuted,
        fixedSize: Size.square(diameter),
        minimumSize: Size.square(diameter),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
      ),
      onPressed: !allowed
          ? null
          : () {
              if (permission == 'play' || permission == 'queue') {
                _chooseTrack(device, command: permission);
              } else if (permission == 'shuffle') {
                final id = device['id']! as String;
                final enabled = !(_shuffleEnabled[id] ?? false);
                setState(() => _shuffleEnabled[id] = enabled);
                _submit(device, permission, value: enabled ? 1 : 0);
              } else if (permission == 'repeat') {
                final id = device['id']! as String;
                final mode = ((_repeatMode[id] ?? 0) + 1) % 3;
                setState(() => _repeatMode[id] = mode);
                _submit(device, permission, value: mode);
              } else {
                _submit(device, permission);
              }
            },
    );
    return prominent && !playbackDisabled
        ? DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppColors.accent.withValues(alpha: 0.16),
                  blurRadius: 24,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: button,
          )
        : button;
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

  Future<void> _chooseTrack(
    Map<String, Object?>? device, {
    String command = 'play',
  }) async {
    final selection = await showModalBottomSheet<({String id, bool playlist})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => _TrackSearchSheet(
        api: widget.api,
        deviceName: device?['displayName'] as String? ?? 'your device',
        queue: command == 'queue',
        deviceAvailable: device != null && _deviceAvailable(device),
        loadPlaylists: widget.loadPlaylists,
        onSelectDevice: () {
          Navigator.pop(context);
          widget.onOpenDevices?.call();
        },
      ),
    );
    if (!mounted || selection == null) return;
    if (device == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Select a playback device in Devices to play this track.',
          ),
        ),
      );
      return;
    }
    await _submit(
      device,
      command,
      trackId: selection.playlist ? null : selection.id,
      playlistId: selection.playlist ? selection.id : null,
    );
  }

  Future<void> _submit(
    Map<String, Object?> device,
    String type, {
    String? trackId,
    String? playlistId,
    int? value,
  }) {
    final retry = _RetryCommand(
      deviceId: device['id']! as String,
      type: type,
      clientMutationId: const Uuid().v4(),
      grantId: device['grantId'] as String?,
      trackId: trackId,
      playlistId: playlistId,
      value: value,
    );
    return _submitRetry(retry);
  }

  Future<void> _submitRetry(_RetryCommand command) async {
    final actionKey = _actionKey(command.deviceId, command.type);
    final showLoading = command.type != 'volume' && command.type != 'seek';
    if (showLoading && _pendingCommands.containsKey(actionKey)) return;
    final pending = _PendingCommand(command);
    setState(() {
      if (showLoading) _pendingCommands[actionKey] = pending;
      error = null;
      _failedPlaybackDevice = null;
      _retryCommand = null;
      commands = [
        {
          'id': 'optimistic-${command.clientMutationId}',
          'clientMutationId': command.clientMutationId,
          'deviceId': command.deviceId,
          'commandType': command.type,
          'sequence': '…',
          'status': 'pending',
        },
        ...commands,
      ];
    });
    try {
      final accepted = await widget.api.submitCommand(
        deviceId: command.deviceId,
        type: command.type,
        clientMutationId: command.clientMutationId,
        grantId: command.grantId,
        trackId: command.trackId,
        playlistId: command.playlistId,
        value: command.value,
      );
      if (!mounted) return;
      setState(() {
        pending.id = accepted['id'] as String?;
        if (accepted['status'] == 'failed') {
          _failedPlaybackDevice = command.deviceId;
        }
        if (accepted['status'] == 'succeeded') _failedPlaybackDevice = null;
        if (accepted['status'] == 'succeeded' ||
            accepted['status'] == 'failed') {
          _pendingCommands.remove(actionKey);
        }
      });
      await _load();
      if (mounted && accepted['status'] == 'failed') {
        setState(() {
          _failedPlaybackDevice = command.deviceId;
          error = providerFailureMessage(
            accepted['providerErrorCode'] as String?,
          );
        });
      }
    } on ApiFailure catch (value) {
      if (!mounted) return;
      setState(() => _pendingCommands.remove(actionKey));
      await _load();
      if (!mounted) return;
      setState(() {
        error = _message(value);
        _failedPlaybackDevice = command.deviceId;
        _retryCommand = value.statusCode == null ? command : null;
      });
    } on Object catch (value) {
      if (!mounted) return;
      setState(() => _pendingCommands.remove(actionKey));
      await _load();
      if (!mounted) return;
      setState(() {
        error = _message(value);
        _failedPlaybackDevice = command.deviceId;
        _retryCommand = command;
      });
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
    'CONTROL_PLAYLIST_SIZE' => 'Choose a playlist with 1 to 100 songs.',
    'PLAYLIST_NOT_FOUND' => 'This playlist is no longer available to you.',
    'CONTROL_PLAYBACK_UNAVAILABLE' =>
      'Playback status could not be refreshed. Try refreshing again.',
    'CONTROL_COMMAND_DENIED' =>
      'Control access changed. Refreshing this device and grant.',
    _ => providerFailureMessage(code),
  };
}

class _TrackSearchSheet extends StatefulWidget {
  const _TrackSearchSheet({
    required this.api,
    required this.deviceName,
    required this.queue,
    required this.deviceAvailable,
    required this.onSelectDevice,
    this.loadPlaylists,
  });

  final ControlClient api;
  final String deviceName;
  final bool queue;
  final bool deviceAvailable;
  final VoidCallback onSelectDevice;
  final AcceptedFriendsLoader? loadPlaylists;

  @override
  State<_TrackSearchSheet> createState() => _TrackSearchSheetState();
}

class _TrackSearchSheetState extends State<_TrackSearchSheet> {
  final _query = TextEditingController();
  Timer? _debounce;
  List<Map<String, Object?>> _tracks = const [];
  bool _searching = false;
  String? _error;
  bool _showPlaylists = false;
  List<Map<String, Object?>> _playlists = const [];

  Future<void> _selectMode(bool playlists) async {
    _debounce?.cancel();
    _query.clear();
    setState(() {
      _showPlaylists = playlists;
      _error = null;
      _searching = playlists;
      _tracks = const [];
    });
    if (!playlists) return;
    try {
      final rows = await widget.loadPlaylists!();
      if (!mounted || !_showPlaylists) return;
      setState(() {
        _playlists = rows;
        _searching = false;
      });
    } catch (_) {
      if (!mounted || !_showPlaylists) return;
      setState(() {
        _searching = false;
        _error = 'Could not load playlists. Try again.';
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    if (!widget.deviceAvailable) return;
    _debounce?.cancel();
    if (_showPlaylists) {
      setState(() {});
      return;
    }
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
      if (!mounted || _showPlaylists || _query.text.trim() != query) return;
      setState(() {
        _tracks = results;
        _searching = false;
      });
    } on Object catch (value) {
      if (!mounted || _showPlaylists || _query.text.trim() != query) return;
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
    final playlistRows = _playlists
        .where(
          (row) => (row['title'] as String? ?? '').toLowerCase().contains(
            _query.text.trim().toLowerCase(),
          ),
        )
        .toList();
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
              '${widget.queue ? 'Add to queue on' : 'Play on'} ${widget.deviceName}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              _showPlaylists
                  ? 'Choose one of your playlists'
                  : 'Search for a song or artist',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            if (widget.queue && widget.loadPlaylists != null) ...[
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Songs'),
                    icon: Icon(Icons.music_note_rounded),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Playlists'),
                    icon: Icon(Icons.playlist_play_rounded),
                  ),
                ],
                selected: {_showPlaylists},
                onSelectionChanged: widget.deviceAvailable
                    ? (selection) => _selectMode(selection.first)
                    : null,
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              key: const Key('control-track-query'),
              controller: _query,
              enabled: widget.deviceAvailable,
              autofocus: widget.deviceAvailable,
              onChanged: _onQueryChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: _showPlaylists
                    ? 'Find a playlist to queue'
                    : widget.queue
                    ? 'Find a track to queue'
                    : 'What do you want to play?',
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
              child: !widget.deviceAvailable
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.speaker_notes_off_rounded,
                            size: 48,
                            color: colors.error,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Current device unavailable',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(color: colors.error),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Select an available device to search and play music.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            key: const Key('search-select-device'),
                            onPressed: widget.onSelectDevice,
                            icon: const Icon(Icons.devices_rounded),
                            label: const Text('Go to Devices'),
                          ),
                        ],
                      ),
                    )
                  : _showPlaylists
                  ? _searching
                        ? const Center(child: CircularProgressIndicator())
                        : _error != null
                        ? Center(
                            child: TextButton(
                              onPressed: () => _selectMode(true),
                              child: const Text('Retry loading playlists'),
                            ),
                          )
                        : playlistRows.isEmpty
                        ? const Center(child: Text('No playlists found'))
                        : ListView.builder(
                            itemCount: playlistRows.length,
                            itemBuilder: (context, index) {
                              final playlist = playlistRows[index];
                              return ListTile(
                                key: Key('queue-playlist-${playlist['id']}'),
                                leading: const Icon(
                                  Icons.playlist_play_rounded,
                                ),
                                title: Text(
                                  playlist['title'] as String? ?? 'Playlist',
                                ),
                                subtitle: const Text(
                                  'Add all songs to the queue',
                                ),
                                onTap: () => Navigator.pop(context, (
                                  id: playlist['id']! as String,
                                  playlist: true,
                                )),
                              );
                            },
                          )
                  : _tracks.isEmpty && !_searching && _error == null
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
                          trailing: widget.queue
                              ? const Icon(Icons.queue_music_rounded)
                              : null,
                          onTap: () => Navigator.pop(context, (
                            id: track['id']! as String,
                            playlist: false,
                          )),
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

class _PendingCommand {
  _PendingCommand(this.command);
  final _RetryCommand command;
  String? id;
}

class _RetryCommand {
  const _RetryCommand({
    required this.deviceId,
    required this.type,
    required this.clientMutationId,
    this.grantId,
    this.trackId,
    this.playlistId,
    this.value,
  });

  final String deviceId;
  final String type;
  final String clientMutationId;
  final String? grantId;
  final String? trackId;
  final String? playlistId;
  final int? value;
}

class _PlaybackWave extends StatefulWidget {
  const _PlaybackWave({required this.playing, this.artwork = false});
  final bool playing;
  final bool artwork;

  @override
  State<_PlaybackWave> createState() => _PlaybackWaveState();
}

class _PlaybackWaveState extends State<_PlaybackWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void initState() {
    super.initState();
    if (widget.playing) _animation.repeat();
  }

  @override
  void didUpdateWidget(covariant _PlaybackWave oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_animation.isAnimating) {
      _animation.repeat();
    } else if (!widget.playing) {
      _animation.stop();
      _animation.value = 0;
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.playing ? 'Playing' : 'Playback stopped',
    child: SizedBox(
      width: widget.artwork ? 132 : 32,
      height: widget.artwork ? 116 : 32,
      child: AnimatedBuilder(
        animation: _animation,
        builder: (context, _) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: List.generate(
            widget.artwork ? 11 : 5,
            (index) => Container(
              width: widget.artwork ? 6 : 4,
              height: widget.artwork
                  ? (const [
                          28.0,
                          56.0,
                          40.0,
                          80.0,
                          104.0,
                          72.0,
                          48.0,
                          88.0,
                          36.0,
                          60.0,
                          24.0,
                        ][index]) *
                        (widget.playing
                            ? 0.85 +
                                  0.15 *
                                      math.sin(
                                        _animation.value * 2 * math.pi +
                                            index * 0.7,
                                      )
                            : 0.45)
                  : widget.playing
                  ? 8 +
                        20 *
                            (0.5 +
                                0.5 *
                                    math.sin(
                                      _animation.value * 2 * math.pi +
                                          index * 1.2,
                                    ))
                  : 6,
              decoration: BoxDecoration(
                color: widget.playing
                    ? (widget.artwork
                          ? const Color(0xFFE1FF8A)
                          : AppColors.accent)
                    : AppColors.textMuted,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
