import 'dart:async';

import 'package:flutter/material.dart';

import '../auth/domain/auth_models.dart';
import '../playlists/playlist_api.dart';
import '../providers/provider_api.dart';
import '../social/listener_profile_screen.dart';
import '../social/social_api.dart';
import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';
import 'location_provider.dart';
import 'vote_events_api.dart';
import 'vote_events_realtime.dart';

class VoteEventsScreen extends StatefulWidget {
  const VoteEventsScreen({
    required this.api,
    required this.currentUserId,
    this.locationProvider,
    this.realtime,
    this.providerApi,
    this.playlistApi,
    this.socialApi,
    this.onCreateViewChanged,
    this.onEventViewChanged,
    this.showAppBar = true,
    super.key,
  });
  final VoteEventsApi api;
  final String currentUserId;
  final CurrentLocationProvider? locationProvider;
  final VoteEventsRealtime? realtime;
  final PlaylistApi? playlistApi;
  final ProviderClient? providerApi;
  final SocialClient? socialApi;
  final ValueChanged<bool>? onCreateViewChanged;
  final ValueChanged<bool>? onEventViewChanged;
  final bool showAppBar;
  @override
  State<VoteEventsScreen> createState() => VoteEventsScreenState();
}

class VoteEventsScreenState extends State<VoteEventsScreen> {
  final _createFormScrollController = ScrollController(keepScrollOffset: false);
  final _title = TextEditingController();
  final _radius = TextEditingController();
  final _starts = TextEditingController();
  final _ends = TextEditingController();
  TimeOfDay? _startsTime;
  TimeOfDay? _endsTime;
  List<Object?> _events = <Object?>[];
  List<Object?> _queue = <Object?>[];
  String? _eventId;
  String? _hostUserId;
  String? _error;
  bool _loading = true;
  String _visibility = 'public';
  String _policy = 'everyone';
  String _eventPolicy = 'everyone';
  String _eventVisibility = 'public';
  String? _advanceId;
  List<Object?> _devices = <Object?>[];
  String? _selectedDeviceId;
  List<Map<String, Object?>> _playlists = [];
  String? _selectedPlaylistId;
  bool _startingPlaylist = false;
  bool _advancing = false;
  bool _togglingAutoplay = false;
  String? _eventPlaybackDeviceId;
  List<Object?> _invitations = <Object?>[];
  bool _locationRationaleShown = false;
  LocationAccessProblem? _locationProblem;
  RealtimeViewState? _realtimeState;
  bool _creatingEvent = false;
  bool _eventDetailView = false;

  String get selectedEventTitle {
    for (final event in _events.whereType<Map<String, Object?>>()) {
      if (event['id'] == _eventId) return '${event['title']}';
    }
    return 'Event';
  }

  bool get isCurrentUserEventHost => _hostUserId == widget.currentUserId;
  Future<void> editSelectedEvent() => _editEvent();
  Future<void> deleteSelectedEvent() => _deleteEvent();

  void _setState(VoidCallback update) {
    if (!mounted) return;
    setState(update);
  }

  void closeEventView() {
    if (!_eventDetailView) return;
    _setState(() => _eventDetailView = false);
    widget.onEventViewChanged?.call(false);
  }

  Widget _eventDetailContents(BuildContext context) => Scaffold(
    appBar: widget.showAppBar
        ? AppBar(
            title: Text(selectedEventTitle),
            leading: BackButton(onPressed: closeEventView),
            actions: [
              if (isCurrentUserEventHost)
                PopupMenuButton<String>(
                  color: AppColors.surface,
                  tooltip: 'Event options',
                  onSelected: (value) {
                    if (value == 'edit') _editEvent();
                    if (value == 'delete') _deleteEvent();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit event')),
                    PopupMenuItem(value: 'delete', child: Text('Delete event')),
                  ],
                ),
            ],
          )
        : null,
    backgroundColor: AppColors.background,
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            if (_error != null)
              AppErrorState(
                title: 'Track Vote is unavailable',
                message: _error!,
                onRetry: _refreshQueue,
              ),
            _eventOverview(context),
            if (_hostUserId == widget.currentUserId && widget.socialApi != null)
              _inviteSection(context),
            _playerCard(),
            _queueHeader(),
            if (!_hasTracks) _suggestTrackSection(context),
            ..._queueWidgets(),
          ],
        ),
      ),
    ),
  );

  Future<void> _editEvent() async {
    final title = TextEditingController(text: selectedEventTitle);
    var visibility = _eventVisibility;
    var policy = _eventPolicy;
    await _loadDevices();
    if (!mounted) {
      title.dispose();
      return;
    }
    final originalDevice = _eventPlaybackDeviceId;
    var device = originalDevice;
    // Available devices, plus the current one even if it is offline right now
    // (so opening the editor never silently drops it).
    final deviceOptions = <String, String>{
      for (final item in _devices.whereType<Map<String, Object?>>())
        if (item['id'] is String &&
            (item['isAvailable'] == true || item['id'] == originalDevice))
          item['id'] as String:
              '${item['displayName'] ?? 'Playback device'}'
              '${item['isAvailable'] == true ? '' : ' (offline)'}',
      if (originalDevice != null &&
          !_devices.whereType<Map<String, Object?>>().any(
            (item) => item['id'] == originalDevice,
          ))
        originalDevice: 'Current device',
    };
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Edit event',
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close editor',
                      onPressed: () => Navigator.pop(sheetContext, false),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: title,
                  onChanged: (_) => update(() {}),
                  decoration: const InputDecoration(labelText: 'Event name'),
                ),
                const SizedBox(height: 20),
                _sectionLabel('VISIBILITY'),
                _editOptions(
                  update,
                  {'public': 'Public', 'private': 'Private'},
                  visibility,
                  (v) => visibility = v,
                ),
                const SizedBox(height: 18),
                _sectionLabel('WHO CAN VOTE'),
                _editOptions(
                  update,
                  {
                    'everyone': 'Everyone',
                    'invited_only': 'Invited',
                    if (policy == 'location_and_time')
                      'location_and_time': 'Place & time',
                  },
                  policy,
                  (v) => policy = v,
                ),
                const SizedBox(height: 18),
                _sectionLabel('PLAYBACK DEVICE'),
                const SizedBox(height: 8),
                DropdownButtonFormField<String?>(
                  key: const Key('edit-event-device'),
                  initialValue: device,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.speaker_group_outlined),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('No playback device'),
                    ),
                    for (final entry in deviceOptions.entries)
                      DropdownMenuItem<String?>(
                        value: entry.key,
                        child: Text(
                          entry.value,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) => update(() => device = value),
                ),
                if (_autoplayEnabled && device != originalDevice)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Changing the device stops live playback. Press Play again afterwards.',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: title.text.trim().isEmpty
                      ? null
                      : () => Navigator.pop(sheetContext, true),
                  child: const Text('Save changes'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved != true || title.text.trim().isEmpty) {
      title.dispose();
      return;
    }
    try {
      final updated = await widget.api.updateEvent(_eventId!, {
        'title': title.text.trim(),
        'visibility': visibility,
        'votingPolicy': policy,
        if (device != originalDevice) 'playbackDeviceId': device,
      });
      _eventVisibility = visibility;
      _eventPolicy = policy;
      _setState(
        () => _events = _events
            .map(
              (event) =>
                  event is Map<String, Object?> && event['id'] == _eventId
                  ? updated
                  : event,
            )
            .toList(),
      );
      await _selectEvent(_eventId);
    } catch (error) {
      _setState(() => _error = _message(error));
    } finally {
      title.dispose();
    }
  }

  Widget _editOptions(
    StateSetter update,
    Map<String, String> options,
    String selected,
    ValueChanged<String> onSelected,
  ) => _segmentedOptions(
    options: options,
    selected: selected,
    onSelected: (value) => update(() => onSelected(value)),
  );

  Future<void> _deleteEvent() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete event?'),
        content: const Text(
          'This removes the event, its invitations, suggestions, and votes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.deleteEvent(_eventId!);
      widget.realtime?.dispose();
      _setState(() {
        _events = _events
            .where(
              (event) =>
                  event is! Map<String, Object?> || event['id'] != _eventId,
            )
            .toList();
        _eventId = null;
        _eventDetailView = false;
        _queue = [];
      });
      widget.onEventViewChanged?.call(false);
    } catch (error) {
      _setState(() => _error = _message(error));
    }
  }

  void _openCreateView() {
    if (_creatingEvent) return;
    _setState(() => _creatingEvent = true);
    widget.onCreateViewChanged?.call(true);
  }

  void closeCreateView() {
    if (!_creatingEvent) return;
    _setState(() => _creatingEvent = false);
    widget.onCreateViewChanged?.call(false);
  }

  void _updateCreateForm(VoidCallback update) {
    if (!mounted) return;
    _setState(update);
    if (_creatingEvent) widget.onCreateViewChanged?.call(true);
  }

  Future<Map<String, Object?>?> _locationForAction() async {
    if (!_locationRationaleShown) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Use your location?'),
          content: const SingleChildScrollView(
            child: Text(
              'This event limits participation by distance and time. Music Room uses your current location only when you create, suggest, or vote in this constrained event.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (proceed != true) {
        _setState(() {
          _error = 'Location was not requested. You can continue using non-location features.';
          _locationProblem = LocationAccessProblem.denied;
        });
        return null;
      }
      _locationRationaleShown = true;
    }
    try {
      final location =
          await (widget.locationProvider ?? GeolocatorLocationProvider())
              .current();
      if (mounted) _updateCreateForm(() => _locationProblem = null);
      return location;
    } on LocationAccessException catch (error) {
      if (mounted) {
        _setState(() {
          _locationProblem = error.problem;
          _error = locationAccessMessage(error.problem);
        });
      }
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    widget.realtime?.onStatus = (state) {
      if (mounted) _setState(() => _realtimeState = state);
    };
    _loadEvents();
    _loadDevices();
    _loadPlaylists();
  }

  @override
  void dispose() {
    _createFormScrollController.dispose();
    _title.dispose();
    _radius.dispose();
    _starts.dispose();
    _ends.dispose();
    widget.realtime?.dispose();
    super.dispose();
  }

  Future<void> _loadPlaylists() async {
    final api = widget.playlistApi;
    if (api == null) return;
    try {
      final playlists = await api.mine();
      if (mounted) _updateCreateForm(() => _playlists = playlists);
    } catch (error) {
      if (mounted) _setState(() => _error = _message(error));
    }
  }

  Map<String, Object?>? get _queueState =>
      _queue.isNotEmpty && _queue.first is Map<String, Object?>
      ? _queue.first as Map<String, Object?>
      : null;

  /// Suggestions still waiting to play, in live ranking order. Tracks that
  /// were already played stay out of "Up next".
  List<Map<String, Object?>> get _queuedSuggestions =>
      (_queueState?['suggestions'] as List? ?? const [])
          .whereType<Map<String, Object?>>()
          .where((item) => item['status'] == null || item['status'] == 'queued')
          .toList();

  bool get _hasTracks => _queuedSuggestions.isNotEmpty;

  bool get _autoplayEnabled => _queueState?['autoplayEnabled'] == true;

  Future<void> _startWithPlaylist() async {
    await _loadPlaylists();
    if (!mounted) return;
    final playlistId = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            Text(
              'Start with playlist',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            if (_playlists.isEmpty)
              const Text(
                'No playlists yet. Create a playlist in Playlists to get started.',
              ),
            for (final playlist in _playlists)
              ListTile(
                leading: const Icon(Icons.queue_music_rounded),
                title: Text('${playlist['title']}'),
                onTap: () => Navigator.pop(context, playlist['id'] as String),
              ),
          ],
        ),
      ),
    );
    if (playlistId != null) await _seedPlaylist(playlistId);
  }

  Future<void> _seedPlaylist(String playlistId) async {
    if (_startingPlaylist || _eventId == null || widget.playlistApi == null) {
      return;
    }
    _setState(() => _startingPlaylist = true);
    try {
      final playlist = await widget.playlistApi!.get(playlistId);
      final items = (playlist['items'] as List? ?? [])
          .whereType<Map<String, Object?>>()
          .toList();
      if (items.isEmpty) {
        throw const ApiFailure(
          message: 'This playlist is empty. Add tracks to it first.',
        );
      }
      final location = _eventPolicy == 'location_and_time'
          ? await _locationForAction()
          : null;
      if (_eventPolicy == 'location_and_time' && location == null) return;
      final existing = _queue.isEmpty
          ? <Object?>[]
          : ((_queue.first as Map<String, Object?>)['suggestions'] as List? ??
                []);
      final trackIds = existing
          .whereType<Map<String, Object?>>()
          .map((item) => item['canonicalTrackId'])
          .toSet();
      for (final item in items) {
        final trackId = item['canonicalTrackId'] as String;
        if (trackIds.add(trackId)) {
          await widget.api.suggest(_eventId!, trackId, location: location);
        }
      }
    } catch (error) {
      if (mounted) _setState(() => _error = _message(error));
    } finally {
      await _refreshQueue();
      if (mounted) _setState(() => _startingPlaylist = false);
    }
  }

  Future<void> _loadDevices() async {
    if (widget.providerApi == null) return;
    try {
      _devices = await widget.providerApi!.devices();
      if (mounted) _setState(() {});
    } catch (_) {}
  }

  Future<void> _loadEvents() async {
    try {
      _events = await widget.api.events();
    } catch (error) {
      _error = _message(error);
    }
    if (mounted) _setState(() => _loading = false);
  }

  Future<void> _create() async {
    try {
      Map<String, Object?>? location;
      if (_policy == 'location_and_time') {
        final position = await _locationForAction();
        if (position == null) return;
        final now = DateTime.now();
        final startsAt = _startsTime == null ? now : _todayAt(_startsTime!);
        var endsAt = _endsTime == null
            ? startsAt.add(const Duration(hours: 1))
            : _todayAt(_endsTime!);
        if (_endsTime != null && !endsAt.isAfter(startsAt)) {
          endsAt = endsAt.add(const Duration(days: 1));
        }
        location = {
          'centerLatitude': position['latitude'],
          'centerLongitude': position['longitude'],
          'radiusMeters': double.tryParse(_radius.text) ?? 1000,
          'startsAt': startsAt.toUtc().toIso8601String(),
          'endsAt': endsAt.toUtc().toIso8601String(),
        };
      }
      final event = await widget.api.create(
        _title.text,
        visibility: _visibility,
        votingPolicy: _policy,
        location: location,
        playbackDeviceId: _selectedDeviceId,
      );
      _eventId = event['id'] as String?;
      _queue = [];
      _hostUserId = event['hostUserId'] as String?;
      _eventPolicy = event['votingPolicy'] as String? ?? _policy;
      _eventVisibility = event['visibility'] as String? ?? _visibility;
      if (mounted) {
        closeCreateView();
        _setState(() => _eventDetailView = true);
        widget.onEventViewChanged?.call(true);
      }
      widget.realtime?.connect(_eventId!, _refreshQueue);
      await _loadEvents();
      await _refreshQueue();
      await _loadInvitations();
      if (_selectedPlaylistId != null) {
        await _seedPlaylist(_selectedPlaylistId!);
      }
    } catch (error) {
      if (mounted) _updateCreateForm(() => _error = _message(error));
    }
  }

  DateTime _todayAt(TimeOfDay time) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, time.hour, time.minute);
  }

  Future<void> _pickTime({required bool start}) async {
    final initial = (start ? _startsTime : _endsTime) ?? TimeOfDay.now();
    final selected = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (selected == null || !mounted) return;
    _updateCreateForm(() {
      if (start) {
        _startsTime = selected;
        _starts.text = selected.format(context);
      } else {
        _endsTime = selected;
        _ends.text = selected.format(context);
      }
    });
  }

  Future<void> _refreshQueue() async {
    final id = _eventId;
    if (id == null) return;
    try {
      final result = await widget.api.queue(id);
      _queue = [result];
      _advanceId = result['advanceId'] as String? ?? _advanceId;
      if (mounted) _setState(() {});
    } catch (error) {
      if (mounted) _setState(() => _error = _message(error));
    }
  }

  Future<void> _loadInvitations() async {
    if (_eventId == null || widget.socialApi == null) return;
    try {
      _invitations = await widget.api.invitations(_eventId!);
      if (mounted) _setState(() {});
    } catch (_) {}
  }

  Future<void> _inviteListener(String id) async {
    if (_eventId == null) return;
    await widget.api.invite(_eventId!, id);
    await _loadInvitations();
  }

  Future<void> _suggest(String id) async {
    if (_eventId == null) return;
    try {
      final location = _eventPolicy == 'location_and_time'
          ? await _locationForAction()
          : null;
      if (_eventPolicy == 'location_and_time' && location == null) return;
      await widget.api.suggest(_eventId!, id, location: location);
      await _refreshQueue();
    } catch (error) {
      if (mounted) _setState(() => _error = _message(error));
    }
  }

  Future<void> _vote(String id) async {
    if (_eventId == null) return;
    try {
      final location = _eventPolicy == 'location_and_time'
          ? await _locationForAction()
          : null;
      if (_eventPolicy == 'location_and_time' && location == null) return;
      await widget.api.vote(_eventId!, id, location: location);
      await _refreshQueue();
    } catch (error) {
      if (mounted) _setState(() => _error = _message(error));
    }
  }

  Future<void> _advance() async {
    if (_eventId == null || _advancing) return;
    _setState(() => _advancing = true);
    try {
      final result = await widget.api.advance(_eventId!);
      _advanceId = result['advanceId'] as String?;
      await _refreshQueue();
    } catch (error) {
      if (mounted) _setState(() => _error = _message(error));
    } finally {
      if (mounted) _setState(() => _advancing = false);
    }
  }

  Future<void> _toggleAutoplay() async {
    final id = _eventId;
    if (id == null || _togglingAutoplay) return;
    _setState(() => _togglingAutoplay = true);
    try {
      if (_autoplayEnabled) {
        _queue = [await widget.api.stopAutoplay(id)];
      } else {
        final result = await widget.api.startAutoplay(id);
        _advanceId = result['advanceId'] as String? ?? _advanceId;
        await _refreshQueue();
      }
    } catch (error) {
      if (mounted) _setState(() => _error = _message(error));
    } finally {
      if (mounted) _setState(() => _togglingAutoplay = false);
    }
  }

  Future<void> _retryPlayback() async {
    if (_eventId == null || _advanceId == null) return;
    try {
      await widget.api.retryPlayback(_eventId!, _advanceId!);
      await _refreshQueue();
    } catch (error) {
      if (mounted) _setState(() => _error = _message(error));
    }
  }

  Widget createEventPage() => Scaffold(
    body: Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            key: const Key('event-create-view'),
            builder: (context, constraints) => SingleChildScrollView(
              controller: _createFormScrollController,
              primary: false,
              key: const PageStorageKey<String>('create-event-form-scroll'),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_error != null)
                            AppErrorState(
                              title: _locationProblem == null
                                  ? 'Track Vote is unavailable'
                                  : 'Location is unavailable',
                              message: _error!,
                              onRetry: _locationProblem == null
                                  ? _loadEvents
                                  : null,
                            ),
                          if (_locationProblem ==
                                  LocationAccessProblem.permanentlyDenied ||
                              _locationProblem ==
                                  LocationAccessProblem.servicesDisabled)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () =>
                                    openLocationSettings(_locationProblem!),
                                icon: const Icon(Icons.settings_outlined),
                                label: const Text('Open settings'),
                              ),
                            ),
                          _createEventForm(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            decoration: BoxDecoration(
              color: AppColors.background,
              border: Border(top: BorderSide(color: AppColors.divider)),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('create-event-submit'),
                    onPressed: !_loading && _title.text.trim().isNotEmpty
                        ? _create
                        : null,
                    child: const Text('Create event'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_eventDetailView) return _eventDetailContents(context);
    if (_creatingEvent && widget.showAppBar) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('New event'),
          leading: BackButton(onPressed: closeCreateView),
        ),
        body: createEventPage(),
      );
    }
    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(
              title: Text(_creatingEvent ? 'New event' : 'Track Vote'),
              actions: [
                if (!_creatingEvent)
                  IconButton(
                    key: const Key('create-event-open'),
                    onPressed: _openCreateView,
                    tooltip: 'Create event',
                    icon: const Icon(Icons.add),
                  ),
              ],
            )
          : null,
      floatingActionButton: !widget.showAppBar && !_creatingEvent
          ? FloatingActionButton(
              key: const Key('create-event-open'),
              onPressed: _openCreateView,
              tooltip: 'Create event',
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.onAccent,
              child: const Icon(Icons.add),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            children: [
              if (_realtimeState != null)
                RealtimeStatusBanner(state: _realtimeState!),
              if (_error != null)
                AppErrorState(
                  title: _locationProblem == null
                      ? 'Track Vote is unavailable'
                      : 'Location is unavailable',
                  message: _error!,
                  onRetry: _locationProblem == null ? _loadEvents : null,
                ),
              if (_locationProblem == LocationAccessProblem.permanentlyDenied ||
                  _locationProblem == LocationAccessProblem.servicesDisabled)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => openLocationSettings(_locationProblem!),
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('Open settings'),
                  ),
                ),
              if (_loading)
                const MusicRoomSkeleton(key: Key('events-skeleton')),
              _eventsHeader(context),
              if (_events.isEmpty && !_loading) _emptyEventsState(context),
              ..._events.whereType<Map<String, Object?>>().map(_eventTile),
            ],
          ),
        ),
      ),
    );
  }

  Widget _eventsHeader(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your listening events',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Join a room or start one of your own.',
                style: TextStyle(color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _emptyEventsState(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 48),
    child: Center(
      child: Column(
        children: [
          Icon(Icons.queue_music_rounded, size: 44, color: AppColors.accent),
          const SizedBox(height: 12),
          Text('No events yet', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Create a listening room and invite people in.',
            style: TextStyle(color: AppColors.textMuted),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );

  Widget _createEventForm() => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _title,
          onChanged: (_) => _updateCreateForm(() {}),
          decoration: const InputDecoration(labelText: 'Event name'),
        ),
        const SizedBox(height: 24),
        _sectionLabel('VISIBILITY'),
        _visibilitySelector(),
        const SizedBox(height: 22),
        _sectionLabel('WHO CAN VOTE'),
        _segmentedOptions(
          options: const {
            'everyone': 'Everyone',
            'invited_only': 'Invited',
            'location_and_time': 'Place & time',
          },
          selected: _policy,
          onSelected: (value) => _updateCreateForm(() => _policy = value),
        ),
        if (_policy == 'location_and_time') ...[
          const SizedBox(height: 20),
          TextField(
            controller: _radius,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Radius',
              suffixText: 'Meters',
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _starts,
                  readOnly: true,
                  onTap: () => _pickTime(start: true),
                  decoration: const InputDecoration(
                    labelText: 'From',
                    hintText: 'Select time',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _ends,
                  readOnly: true,
                  onTap: () => _pickTime(start: false),
                  decoration: const InputDecoration(
                    labelText: 'To',
                    hintText: 'Select time',
                  ),
                ),
              ),
            ],
          ),
        ],
        if (widget.playlistApi != null) ...[
          const SizedBox(height: 28),
          _startWithPlaylistField(),
        ],
        if (widget.providerApi != null) ...[
          const SizedBox(height: 28),
          _playbackDeviceField(),
        ],
      ],
    ),
  );

  Widget _visibilitySelector() => _segmentedOptions(
    options: const {'public': 'Public', 'private': 'Private'},
    selected: _visibility,
    onSelected: (value) => _updateCreateForm(() => _visibility = value),
  );

  Widget _playbackDeviceField() => LayoutBuilder(
    builder: (context, constraints) {
      final availableDevices = _devices
          .whereType<Map<String, Object?>>()
          .where((device) => device['isAvailable'] == true)
          .toList();
      final selectedDevice = availableDevices.where(
        (device) => device['id'] == _selectedDeviceId,
      );
      final selectedName = selectedDevice.isEmpty
          ? 'No playback device'
          : '${selectedDevice.first['displayName'] ?? 'Playback device'}';

      return MenuAnchor(
        alignmentOffset: const Offset(0, 48),
        style: MenuStyle(
          alignment: AlignmentDirectional.topStart,
          backgroundColor: WidgetStatePropertyAll(AppColors.surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
          ),
        ),
        menuChildren: [
          SizedBox(
            width: constraints.maxWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final device in availableDevices)
                  MenuItemButton(
                    onPressed: () => _updateCreateForm(
                      () => _selectedDeviceId = device['id'] as String?,
                    ),
                    child: Text(
                      '${device['displayName'] ?? 'Playback device'}',
                    ),
                  ),
              ],
            ),
          ),
        ],
        builder: (context, menuController, _) => InkWell(
          onTap: () => menuController.isOpen
              ? menuController.close()
              : menuController.open(),
          borderRadius: BorderRadius.circular(AppRadii.control),
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Playback device',
              prefixIcon: Icon(Icons.speaker_group_outlined),
            ),
            isEmpty: false,
            child: Row(
              children: [
                Expanded(child: Text(selectedName)),
                const Icon(Icons.arrow_drop_down_rounded),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _startWithPlaylistField() => LayoutBuilder(
    builder: (context, constraints) {
      final availableDevices = _playlists;
      final selectedDevice = availableDevices.where(
        (device) => device['id'] == _selectedPlaylistId,
      );
      final selectedName = selectedDevice.isEmpty
          ? 'Empty queue'
          : '${selectedDevice.first['title'] ?? 'Playlist'}';

      return MenuAnchor(
        alignmentOffset: const Offset(0, 48),
        style: MenuStyle(
          alignment: AlignmentDirectional.topStart,
          backgroundColor: WidgetStatePropertyAll(AppColors.surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.control),
            ),
          ),
        ),
        menuChildren: [
          SizedBox(
            width: constraints.maxWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MenuItemButton(
                  onPressed: () =>
                      _updateCreateForm(() => _selectedPlaylistId = null),
                  child: const Text('Empty queue'),
                ),
                for (final device in availableDevices)
                  MenuItemButton(
                    onPressed: () => _updateCreateForm(
                      () => _selectedPlaylistId = device['id'] as String?,
                    ),
                    child: Text('${device['title'] ?? 'Playlist'}'),
                  ),
              ],
            ),
          ),
        ],
        builder: (context, menuController, _) => InkWell(
          onTap: () => menuController.isOpen
              ? menuController.close()
              : menuController.open(),
          borderRadius: BorderRadius.circular(AppRadii.control),
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Start with',
              prefixIcon: Icon(Icons.queue_music_rounded),
            ),
            isEmpty: false,
            child: Row(
              children: [
                Expanded(child: Text(selectedName)),
                const Icon(Icons.arrow_drop_down_rounded),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _eventOverview(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _eventTag(
                    _eventVisibility == 'private' ? 'Private' : 'Public',
                    Icons.public_rounded,
                  ),
                  _eventTag(switch (_eventPolicy) {
                    'invited_only' => 'Invited listeners',
                    'location_and_time' => 'Place & time',
                    _ => 'Everyone can vote',
                  }, Icons.how_to_vote_rounded),
                ],
              ),
            ),
            if (isCurrentUserEventHost)
              PopupMenuButton<String>(
                color: AppColors.surface,
                tooltip: 'Event options',
                onSelected: (value) {
                  if (value == 'edit') _editEvent();
                  if (value == 'delete') _deleteEvent();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit event')),
                  PopupMenuItem(value: 'delete', child: Text('Delete event')),
                ],
              ),
          ],
        ),
      ],
    ),
  );

  Widget _inviteSection(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _sectionLabel('INVITED FRIENDS')),
            IconButton(
              key: const Key('event-find-listeners'),
              tooltip: 'Find listeners',
              onPressed: () => _openEventSearch(_EventSearchKind.listeners),
              icon: const Icon(Icons.person_add_outlined),
            ),
          ],
        ),
        if (_invitations.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No listeners invited yet.',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
        for (final invitation in _invitations.whereType<Map<String, Object?>>())
          Builder(
            builder: (context) {
              final user = invitation['user'] as Map? ?? {};
              final public = user['public'] as Map? ?? {};
              final name =
                  '${public['displayName'] ?? user['displayName'] ?? 'Listener'}';
              return ListTile(
                onTap: widget.socialApi == null || user['id'] == null
                    ? null
                    : () => openListenerProfile(
                        context,
                        widget.socialApi!,
                        user['id'] as String,
                      ),
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  child: Text(name.substring(0, 1).toUpperCase()),
                ),
                title: Text(name),
                trailing: IconButton(
                  tooltip: 'Remove invitation',
                  onPressed: user['id'] == null
                      ? null
                      : () => _removeInvitation(user['id'] as String),
                  icon: const Icon(Icons.close_rounded),
                ),
              );
            },
          ),
      ],
    ),
  );

  Widget _suggestTrackSection(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          key: Key(_hasTracks ? 'event-suggest-track' : 'event-start-playlist'),
          style: _eventActionButtonStyle,
          onPressed: _startingPlaylist
              ? null
              : _hasTracks
              ? () => _openEventSearch(_EventSearchKind.tracks)
              : _startWithPlaylist,
          icon: Icon(
            _hasTracks ? Icons.music_note_rounded : Icons.queue_music_rounded,
          ),
          label: Text(
            _startingPlaylist
                ? 'Adding tracks…'
                : _hasTracks
                ? 'Suggest a track'
                : 'Start with playlist',
          ),
        ),
      ],
    ),
  );

  ButtonStyle get _eventActionButtonStyle => ButtonStyle(
    backgroundColor: WidgetStatePropertyAll(AppColors.surface),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
  );

  Future<void> _openEventSearch(_EventSearchKind kind) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      constraints: const BoxConstraints(maxWidth: 760),
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: _EventSearchDialog(
          kind: kind,
          socialApi: widget.socialApi,
          voteEventsApi: widget.api,
          invitations: _invitations,
          onInvite: _inviteListener,
          onRemoveInvitation: _removeInvitation,
          onSuggest: _suggest,
        ),
      ),
    );
  }

  Future<void> _removeInvitation(String id) async {
    if (_eventId == null) return;
    await widget.api.removeInvitation(_eventId!, id);
    await _loadInvitations();
  }

  Widget _sectionLabel(String value) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      value,
      style: TextStyle(
        color: AppColors.textMuted,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _segmentedOptions({
    required Map<String, String> options,
    required String selected,
    required ValueChanged<String> onSelected,
  }) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: AppColors.surfaceHighlight,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        for (final entry in options.entries) ...[
          if (entry.key != options.keys.first) const SizedBox(width: 4),
          Expanded(
            child: Material(
              color: selected == entry.key
                  ? AppColors.accent
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onSelected(entry.key),
                child: SizedBox(
                  height: 40,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        entry.value,
                        maxLines: 1,
                        style: TextStyle(
                          color: selected == entry.key
                              ? AppColors.onAccent
                              : AppColors.textMuted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _eventTag(String label, IconData icon) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: AppColors.surfaceHighlight,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.accent),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: AppColors.accent,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );

  /// Now playing + the host's Play / Stop control. Play starts the #1 track;
  /// the server then plays whatever is #1 each time a song ends.
  Widget _playerCard() {
    final nowPlaying = _queueState?['nowPlaying'];
    final playing = nowPlaying is Map<String, Object?> ? nowPlaying : null;
    final live = _autoplayEnabled;
    final paused = _queueState?['nowPlayingStatus'] == 'paused';
    final hasDevice = _eventPlaybackDeviceId != null;
    final String hint;
    if (live && playing == null) {
      hint = 'Live · the next suggested track will start playing';
    } else if (live) {
      hint = paused
          ? 'Paused on the device'
          : 'Live · the top-voted track plays next';
    } else if (!isCurrentUserEventHost) {
      hint = playing == null
          ? 'Waiting for the host to press play'
          : paused
          ? 'Paused on the device'
          : 'Playing on the event device';
    } else if (!hasDevice) {
      hint = 'No playback device: pick one when creating the event';
    } else if (!_hasTracks) {
      hint = 'Add a track to start playing';
    } else {
      hint = 'Plays the queue in vote order, live';
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        key: const Key('event-player'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.surfaceHighlight,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                live ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    playing == null
                        ? 'NOTHING PLAYING'
                        : paused
                        ? 'PAUSED'
                        : 'NOW PLAYING',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                  if (playing != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      '${playing['title'] ?? 'Unknown track'}',
                      key: const Key('event-now-playing'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      _artistLine(playing['artists']),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 3),
                  Text(
                    hint,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: live ? AppColors.accent : AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (isCurrentUserEventHost) ...[
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const Key('event-autoplay'),
                onPressed:
                    _togglingAutoplay || (!live && (!hasDevice || !_hasTracks))
                    ? null
                    : _toggleAutoplay,
                icon: _togglingAutoplay
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        live ? Icons.stop_rounded : Icons.play_arrow_rounded,
                      ),
                label: Text(live ? 'Stop' : 'Play'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _artistLine(Object? artists) =>
      artists is List ? artists.join(', ') : '${artists ?? ''}';

  Widget _queueHeader() => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            'UP NEXT · LIVE RANKING',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.3,
            ),
          ),
        ),
        IconButton(
          key: const Key('event-suggest-track'),
          tooltip: 'Suggest a track',
          onPressed: () => _openEventSearch(_EventSearchKind.tracks),
          icon: const Icon(Icons.music_note_rounded),
        ),
        if (isCurrentUserEventHost)
          IconButton(
            key: const Key('event-advance'),
            tooltip: 'Skip to the top-voted track',
            onPressed: _hasTracks && !_advancing ? _advance : null,
            icon: _advancing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.skip_next_rounded),
          ),
      ],
    ),
  );

  Widget _eventTile(Map<String, Object?> event) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: Key('vote-event-${event['id']}'),
        borderRadius: BorderRadius.circular(18),
        onTap: () => _selectEvent(event['id'] as String?),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.surfaceHighlight,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.graphic_eq_rounded, color: AppColors.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${event['title']}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${event['visibility']} · ${event['votingPolicy']} · ${event['status']}',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    ),
  );
  Future<void> _selectEvent(String? id) async {
    if (id == null) return;
    try {
      final event = await widget.api.event(id);
      _setState(() {
        _eventId = id;
        _hostUserId = event['hostUserId'] as String?;
        _eventPlaybackDeviceId = event['playbackDeviceId'] as String?;
        _eventPolicy = event['votingPolicy'] as String? ?? 'everyone';
        _eventVisibility = event['visibility'] as String? ?? 'public';
        _eventDetailView = true;
      });
      widget.onEventViewChanged?.call(true);
      await _refreshQueue();
      await _loadInvitations();
      widget.realtime?.connect(id, _refreshQueue);
    } catch (error) {
      if (mounted) _setState(() => _error = _message(error));
    }
  }

  List<Widget> _queueWidgets() {
    if (_queue.isEmpty || _queue.first is! Map<String, Object?>) {
      return [_emptyQueueState()];
    }
    final values = _queuedSuggestions;
    if (values.isEmpty) return [_emptyQueueState()];
    final queue = _queue.first as Map<String, Object?>;
    final rows = <Widget>[
      if (queue['playbackStatus'] == 'failed')
        ListTile(
          title: Text('Playback: ${queue['playbackStatus']}'),
          subtitle: Text('${queue['playbackError'] ?? ''}'),
          trailing:
              queue['playbackStatus'] == 'failed' &&
                  _hostUserId == widget.currentUserId
              ? TextButton(
                  onPressed: _retryPlayback,
                  child: const Text('Retry playback'),
                )
              : null,
        ),
      ...values.asMap().entries.map((entry) {
        final rank = entry.key + 1;
        final item = entry.value;
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: SizedBox(
            width: 36,
            child: Center(
              child: Text(
                '$rank',
                style: TextStyle(
                  color: rank == 1 ? AppColors.accent : AppColors.textMuted,
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
            ),
          ),
          title: Text(
            '${item['title'] ?? item['canonicalTrackId']}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            '${item['artists'] ?? ''} · ${item['voteCount']} votes',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: IconButton(
            tooltip: item['hasVoted'] == true
                ? 'Voted'
                : 'Vote for this suggestion',
            onPressed: () => _vote('${item['id']}'),
            icon: Icon(
              item['hasVoted'] == true
                  ? Icons.keyboard_double_arrow_up_rounded
                  : Icons.keyboard_arrow_up_rounded,
              color: item['hasVoted'] == true
                  ? AppColors.accent
                  : AppColors.textMuted,
            ),
          ),
        );
      }),
    ];
    return rows;
  }

  Widget _emptyQueueState() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: AppColors.surfaceHighlight,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Icon(
            Icons.queue_music_rounded,
            color: AppColors.accent,
            size: 32,
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'The queue is catching its breath',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        const SizedBox(height: 5),
        Text(
          'Find a track and add the first song to set the mood.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted),
        ),
      ],
    ),
  );

  String _message(Object value) {
    if (value is ApiFailure) {
      const providerCodes = {
        'unavailable',
        'timeout',
        'auth_expired',
        'rate_limited',
        'device_unavailable',
        'unsupported_command',
      };
      return providerCodes.contains(value.code)
          ? providerFailureMessage(value.code)
          : value.message;
    }
    return safeFailureMessage(value);
  }
}

enum _EventSearchKind { listeners, tracks }

class _EventSearchDialog extends StatefulWidget {
  const _EventSearchDialog({
    required this.kind,
    required this.socialApi,
    required this.voteEventsApi,
    required this.invitations,
    required this.onInvite,
    required this.onRemoveInvitation,
    required this.onSuggest,
  });

  final _EventSearchKind kind;
  final SocialClient? socialApi;
  final VoteEventsApi voteEventsApi;
  final List<Object?> invitations;
  final Future<void> Function(String id) onInvite;
  final Future<void> Function(String id) onRemoveInvitation;
  final Future<void> Function(String id) onSuggest;

  @override
  State<_EventSearchDialog> createState() => _EventSearchDialogState();
}

class _EventSearchDialogState extends State<_EventSearchDialog> {
  final _query = TextEditingController();
  final _doneIds = <String>{};
  final _workingIds = <String>{};
  Timer? _debounce;
  int _searchVersion = 0;
  List<Object?> _results = [];
  List<Object?> _friends = [];
  late List<Object?> _invitations;
  String? _error;
  bool _searching = false;
  bool _loadingFriends = false;

  bool get _isListenerSearch => widget.kind == _EventSearchKind.listeners;

  @override
  void initState() {
    super.initState();
    _invitations = List<Object?>.from(widget.invitations);
    if (_isListenerSearch) _loadFriends();
  }

  Future<void> _loadFriends() async {
    final api = widget.socialApi;
    if (api == null) return;
    setState(() => _loadingFriends = true);
    try {
      final friends = await api.friends();
      if (mounted) setState(() => _friends = friends);
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiFailure
              ? error.message
              : safeFailureMessage(error),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingFriends = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final version = ++_searchVersion;
    final query = value.trim();
    setState(() {
      _results = [];
      _error = null;
      _searching = query.length >= 2;
    });
    if (query.length < 2) return;
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => _search(query, version),
    );
  }

  Future<void> _search(String query, int version) async {
    try {
      final results = _isListenerSearch
          ? await widget.socialApi!.searchUsers(query)
          : await widget.voteEventsApi.searchTracks(query);
      if (!mounted || version != _searchVersion) return;
      setState(() {
        _results = results;
        _searching = false;
      });
    } on Object catch (error) {
      if (!mounted || version != _searchVersion) return;
      setState(() {
        _error = error is ApiFailure
            ? error.message
            : safeFailureMessage(error);
        _searching = false;
      });
    }
  }

  Future<void> _choose(String id) async {
    if (_workingIds.contains(id) || _doneIds.contains(id)) return;
    setState(() {
      _workingIds.add(id);
      _error = null;
    });
    try {
      if (_isListenerSearch) {
        await widget.onInvite(id);
        final user = _results.whereType<Map<String, Object?>>().where(
          (row) => row['id'] == id,
        );
        if (user.isNotEmpty) {
          _invitations = [
            ..._invitations,
            {'user': user.first},
          ];
        } else {
          final friend = _friends.whereType<Map<String, Object?>>().where(
            (row) => row['otherUserId'] == id,
          );
          if (friend.isNotEmpty) {
            _invitations = [
              ..._invitations,
              {'user': friend.first['user']},
            ];
          }
        }
      } else {
        await widget.onSuggest(id);
      }
      if (mounted) setState(() => _doneIds.add(id));
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiFailure
              ? error.message
              : safeFailureMessage(error),
        );
      }
    } finally {
      if (mounted) setState(() => _workingIds.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final availableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom -
        32;
    return SizedBox(
      width: 560,
      height: (availableHeight * 0.9).clamp(300.0, 760.0),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _isListenerSearch ? 'Invite friends' : 'Suggest a track',
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, size: 28),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            child: _searchField(),
          ),
          Expanded(child: _resultBody()),
        ],
      ),
    );
  }

  Widget _resultBody() {
    if (_searching) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(18),
        child: Center(child: Text(_error!, textAlign: TextAlign.center)),
      );
    }
    if (_isListenerSearch) return _inviteResults();
    if (_query.text.trim().length < 2) return _searchPrompt();
    if (_results.isEmpty) {
      return Center(
        child: Text(
          _isListenerSearch ? 'No listeners found.' : 'No tracks found.',
          style: TextStyle(color: AppColors.textMuted),
        ),
      );
    }
    return Column(
      children: [
        _resultsLabel('RESULTS'),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
            itemCount: _results.length,
            itemBuilder: (context, index) {
              final row = _results[index] as Map<String, Object?>;
              final id = row['id'] as String?;
              final artists = row['artists'];
              return _searchResultTile(
                id: id,
                title: row['title'] as String? ?? 'Unknown track',
                subtitle: artists is List
                    ? artists.join(', ')
                    : artists?.toString() ?? '',
                kind: _EventSearchKind.tracks,
                index: index,
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Text(
            'Suggested tracks join the ranking at 0 votes.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }

  Widget _searchPrompt() => Center(
    child: Text(
      'Type at least 2 characters to discover music.',
      textAlign: TextAlign.center,
      style: TextStyle(color: AppColors.textMuted),
    ),
  );

  Widget _inviteResults() {
    final query = _query.text.trim().toLowerCase();
    final rows = query.length >= 2
        ? _results.whereType<Map<String, Object?>>().toList()
        : _friends.whereType<Map<String, Object?>>().where((row) {
            if (query.isEmpty) return true;
            final user = row['user'] as Map<String, Object?>? ?? {};
            final public = user['public'] as Map<String, Object?>? ?? {};
            return (public['displayName'] as String? ?? '')
                .toLowerCase()
                .contains(query);
          }).toList();

    if (_loadingFriends && query.length < 2) {
      return const Center(child: CircularProgressIndicator());
    }
    final invited = _invitations.whereType<Map<String, Object?>>().toList();
    final invitedIds = invited
        .map((row) => (row['user'] as Map?)?['id'] as String?)
        .whereType<String>()
        .toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (invited.isNotEmpty) ...[
          _resultsLabel('INVITED · ${invited.length}'),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: invited.map((row) {
                final user = row['user'] as Map<String, Object?>? ?? {};
                final public = user['public'] as Map<String, Object?>? ?? {};
                final id = user['id'] as String?;
                return InputChip(
                  label: Text(public['displayName'] as String? ?? 'Listener'),
                  onDeleted: id == null ? null : () => _removeInvite(id),
                );
              }).toList(),
            ),
          ),
        ],
        _resultsLabel(query.length >= 2 ? 'SEARCH RESULTS' : 'YOUR FRIENDS'),
        if (query.length == 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Type one more character to search all listeners.',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    query.length >= 2
                        ? 'No listeners found.'
                        : 'No friends to invite yet.',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: rows.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: AppColors.divider),
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    final user = query.length >= 2
                        ? row
                        : row['user'] as Map<String, Object?>? ?? {};
                    final public =
                        user['public'] as Map<String, Object?>? ?? {};
                    final id = query.length >= 2
                        ? user['id'] as String?
                        : row['otherUserId'] as String?;
                    return _searchResultTile(
                      id: id,
                      title:
                          public['displayName'] as String? ?? 'Music listener',
                      subtitle: public['bio'] as String? ?? '',
                      kind: _EventSearchKind.listeners,
                      index: index,
                      alreadyInvited: id != null && invitedIds.contains(id),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _searchResultTile({
    required String? id,
    required String title,
    required String subtitle,
    required _EventSearchKind kind,
    required int index,
    bool alreadyInvited = false,
  }) {
    final done = alreadyInvited || (id != null && _doneIds.contains(id));
    final color = Colors.primaries[index % Colors.primaries.length].shade200;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: kind == _EventSearchKind.listeners
            ? color
            : AppColors.surfaceHighlight,
        foregroundColor: kind == _EventSearchKind.listeners
            ? Colors.black87
            : AppColors.accent,
        child: kind == _EventSearchKind.listeners
            ? Text(
                title.isEmpty ? '?' : title[0].toUpperCase(),
                style: const TextStyle(fontWeight: FontWeight.w700),
              )
            : const Icon(Icons.album_rounded),
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: done
          ? _selectedButton(
              kind == _EventSearchKind.listeners ? 'Invited' : 'Suggested',
            )
          : OutlinedButton(
              onPressed: id == null || _workingIds.contains(id)
                  ? null
                  : () => _choose(id),
              child: _workingIds.contains(id)
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      kind == _EventSearchKind.listeners ? 'Invite' : 'Suggest',
                    ),
            ),
      onTap: id == null || done ? null : () => _choose(id),
    );
  }

  Widget _searchField() => TextField(
    key: const Key('event-search-input'),
    controller: _query,
    autofocus: true,
    onChanged: _onQueryChanged,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: _isListenerSearch
          ? 'Search by name or bio'
          : 'Search songs, artists, or albums',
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
      fillColor: AppColors.surfaceHighlight,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(32),
        borderSide: BorderSide(color: AppColors.divider),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(32),
        borderSide: BorderSide(color: AppColors.divider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(32),
        borderSide: BorderSide(color: AppColors.accent),
      ),
    ),
  );

  Widget _resultsLabel(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        style: TextStyle(
          color: AppColors.textMuted,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.1,
        ),
      ),
    ),
  );

  Widget _selectedButton(String label) => FilledButton.tonalIcon(
    onPressed: null,
    icon: const Icon(Icons.check_rounded),
    label: Text(label),
  );

  Future<void> _removeInvite(String id) async {
    setState(() => _workingIds.add(id));
    try {
      await widget.onRemoveInvitation(id);
      if (!mounted) return;
      setState(() {
        _invitations.removeWhere((value) {
          final user = (value as Map?)?['user'] as Map?;
          return user?['id'] == id;
        });
      });
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiFailure
              ? error.message
              : safeFailureMessage(error),
        );
      }
    } finally {
      if (mounted) setState(() => _workingIds.remove(id));
    }
  }
}
