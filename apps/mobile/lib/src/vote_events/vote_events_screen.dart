import 'package:flutter/material.dart';

import '../providers/provider_api.dart';
import '../social/social_api.dart';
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
    this.socialApi,
    super.key,
  });
  final VoteEventsApi api;
  final String currentUserId;
  final CurrentLocationProvider? locationProvider;
  final VoteEventsRealtime? realtime;
  final ProviderApi? providerApi;
  final SocialApi? socialApi;
  @override
  State<VoteEventsScreen> createState() => _VoteEventsScreenState();
}

class _VoteEventsScreenState extends State<VoteEventsScreen> {
  final _title = TextEditingController(text: 'Open Track Vote');
  final _query = TextEditingController(text: 'blue');
  final _radius = TextEditingController(text: '1000');
  final _starts = TextEditingController();
  final _ends = TextEditingController();
  List<Object?> _events = <Object?>[];
  List<Object?> _tracks = <Object?>[];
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
  final _inviteQuery = TextEditingController();
  List<Object?> _inviteSearch = <Object?>[];
  List<Object?> _invitations = <Object?>[];
  @override
  void initState() {
    super.initState();
    _loadEvents();
    _loadDevices();
  }

  @override
  void dispose() {
    _title.dispose();
    _query.dispose();
    _radius.dispose();
    _starts.dispose();
    _ends.dispose();
    _inviteQuery.dispose();
    widget.realtime?.dispose();
    super.dispose();
  }

  Future<void> _loadDevices() async {
    if (widget.providerApi == null) return;
    try {
      _devices = await widget.providerApi!.devices();
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _loadEvents() async {
    try {
      _events = await widget.api.events();
    } catch (error) {
      _error = error.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _create() async {
    try {
      Map<String, Object?>? location;
      if (_policy == 'location_and_time') {
        final position =
            await (widget.locationProvider ?? GeolocatorLocationProvider())
                .current();
        final now = DateTime.now().toUtc();
        location = {
          'centerLatitude': position['latitude'],
          'centerLongitude': position['longitude'],
          'radiusMeters': double.tryParse(_radius.text) ?? 1000,
          'startsAt': _starts.text.isEmpty
              ? now.toIso8601String()
              : _starts.text,
          'endsAt': _ends.text.isEmpty
              ? now.add(const Duration(hours: 1)).toIso8601String()
              : _ends.text,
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
      _hostUserId = event['hostUserId'] as String?;
      _eventPolicy = event['votingPolicy'] as String? ?? _policy;
      _eventVisibility = event['visibility'] as String? ?? _visibility;
      widget.realtime?.connect(_eventId!, _refreshQueue);
      await _loadEvents();
      await _refreshQueue();
      await _loadInvitations();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _refreshQueue() async {
    final id = _eventId;
    if (id == null) return;
    try {
      final result = await widget.api.queue(id);
      _queue = [result];
      _advanceId = result['advanceId'] as String? ?? _advanceId;
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _searchInvitees() async {
    if (widget.socialApi == null) return;
    try {
      _inviteSearch = await widget.socialApi!.searchUsers(_inviteQuery.text);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _loadInvitations() async {
    if (_eventId == null || widget.socialApi == null) return;
    try {
      _invitations = await widget.api.invitations(_eventId!);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _search() async {
    try {
      _tracks = await widget.api.searchTracks(_query.text);
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _suggest(String id) async {
    if (_eventId == null) return;
    try {
      final location = _eventPolicy == 'location_and_time'
          ? await (widget.locationProvider ?? GeolocatorLocationProvider())
                .current()
          : null;
      await widget.api.suggest(_eventId!, id, location: location);
      await _refreshQueue();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _vote(String id) async {
    if (_eventId == null) return;
    try {
      final location = _eventPolicy == 'location_and_time'
          ? await (widget.locationProvider ?? GeolocatorLocationProvider())
                .current()
          : null;
      await widget.api.vote(_eventId!, id, location: location);
      await _refreshQueue();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _advance() async {
    if (_eventId == null) return;
    try {
      final result = await widget.api.advance(_eventId!);
      _advanceId = result['advanceId'] as String?;
      await _refreshQueue();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _retryPlayback() async {
    if (_eventId == null || _advanceId == null) return;
    try {
      await widget.api.retryPlayback(_eventId!, _advanceId!);
      await _refreshQueue();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Track Vote')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_error != null) Text(_error!),
        TextField(
          controller: _title,
          decoration: const InputDecoration(labelText: 'Event title'),
        ),
        DropdownButtonFormField<String>(
          initialValue: _visibility,
          decoration: const InputDecoration(labelText: 'Visibility'),
          items: const [
            DropdownMenuItem(value: 'public', child: Text('Public')),
            DropdownMenuItem(value: 'private', child: Text('Private')),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _visibility = value);
          },
        ),
        if (widget.providerApi != null)
          DropdownButtonFormField<String?>(
            initialValue: _selectedDeviceId,
            decoration: const InputDecoration(
              labelText: 'Playback device (optional)',
            ),
            items: <DropdownMenuItem<String?>>[
              const DropdownMenuItem(
                value: null,
                child: Text('No playback device'),
              ),
              ..._devices
                  .whereType<Map<String, Object?>>()
                  .where((d) => d['isAvailable'] == true)
                  .map(
                    (d) => DropdownMenuItem(
                      value: d['id'] as String?,
                      child: Text('${d['name']}'),
                    ),
                  ),
            ],
            onChanged: (value) => setState(() => _selectedDeviceId = value),
          ),
        if (_policy == 'location_and_time') ...[
          TextField(
            controller: _radius,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Radius (metres)'),
          ),
          TextField(
            controller: _starts,
            decoration: const InputDecoration(
              labelText: 'Start time (ISO 8601, optional)',
            ),
          ),
          TextField(
            controller: _ends,
            decoration: const InputDecoration(
              labelText: 'End time (ISO 8601, optional)',
            ),
          ),
        ],
        DropdownButtonFormField<String>(
          initialValue: _policy,
          decoration: const InputDecoration(labelText: 'Voting policy'),
          items: const [
            DropdownMenuItem(value: 'everyone', child: Text('Everyone')),
            DropdownMenuItem(
              value: 'invited_only',
              child: Text('Invited only'),
            ),
            DropdownMenuItem(
              value: 'location_and_time',
              child: Text('Location and time'),
            ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _policy = value);
          },
        ),
        FilledButton.icon(
          onPressed: _loading ? null : _create,
          icon: const Icon(Icons.add),
          label: const Text('Create public event'),
        ),
        if (_events.isNotEmpty) ...[
          _heading('Available events'),
          ..._events.whereType<Map<String, Object?>>().map(_eventTile),
        ],
        if (_eventId != null) ...[
          Text('Event: $_eventVisibility / $_eventPolicy'),
          if (_hostUserId == widget.currentUserId &&
              widget.socialApi != null) ...[
            TextField(
              controller: _inviteQuery,
              decoration: const InputDecoration(
                labelText: 'Search users to invite',
              ),
              onSubmitted: (_) => _searchInvitees(),
            ),
            OutlinedButton(
              onPressed: _searchInvitees,
              child: const Text('Search invitees'),
            ),
            ..._inviteSearch.whereType<Map<String, Object?>>().map(
              (user) => ListTile(
                title: Text(
                  '${(user['public'] as Map?)?['displayName'] ?? user['id']}',
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.person_add),
                  onPressed: () async {
                    await widget.api.invite(_eventId!, '${user['id']}');
                    await _loadInvitations();
                  },
                ),
              ),
            ),
            ..._invitations.whereType<Map<String, Object?>>().map(
              (invitation) => ListTile(
                title: Text(
                  '${(invitation['user'] as Map?)?['displayName'] ?? ''}',
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () async {
                    final id = (invitation['user'] as Map?)?['id'] as String?;
                    if (id != null) {
                      await widget.api.removeInvitation(_eventId!, id);
                      await _loadInvitations();
                    }
                  },
                ),
              ),
            ),
          ],
          _heading('Find a track'),
          TextField(
            controller: _query,
            onSubmitted: (_) => _search(),
            decoration: const InputDecoration(labelText: 'DemoProvider search'),
          ),
          OutlinedButton.icon(
            onPressed: _search,
            icon: const Icon(Icons.search),
            label: const Text('Search'),
          ),
          ..._tracks.whereType<Map<String, Object?>>().map(_trackTile),
          _heading('Ranked queue'),
          ..._queueWidgets(),
        ],
      ],
    ),
  );
  Widget _heading(String value) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
  );
  Widget _eventTile(Map<String, Object?> event) => ListTile(
    title: Text('${event['title']}'),
    subtitle: Text('${event['votingPolicy']}'),
    onTap: () => _selectEvent(event['id'] as String?),
  );
  Future<void> _selectEvent(String? id) async {
    if (id == null) return;
    try {
      final event = await widget.api.event(id);
      setState(() {
        _eventId = id;
        _hostUserId = event['hostUserId'] as String?;
        _eventPolicy = event['votingPolicy'] as String? ?? 'everyone';
        _eventVisibility = event['visibility'] as String? ?? 'public';
      });
      await _refreshQueue();
      await _loadInvitations();
      widget.realtime?.connect(id, _refreshQueue);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Widget _trackTile(Map<String, Object?> track) => ListTile(
    title: Text('${track['title']}'),
    subtitle: Text('${track['artists']}'),
    trailing: IconButton(
      onPressed: () => _suggest('${track['id']}'),
      icon: const Icon(Icons.playlist_add),
    ),
  );
  List<Widget> _queueWidgets() {
    if (_queue.isEmpty || _queue.first is! Map<String, Object?>) {
      return [const Text('No suggestions yet.')];
    }
    final values = (_queue.first as Map<String, Object?>)['suggestions'];
    if (values is! List) return [const Text('No suggestions yet.')];
    final queue = _queue.first as Map<String, Object?>;
    final rows = <Widget>[
      if (queue['playbackStatus'] != null)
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
      ...values.whereType<Map<String, Object?>>().map(
        (item) => ListTile(
          title: Text('${item['title'] ?? item['canonicalTrackId']}'),
          subtitle: Text(
            '${item['artists'] ?? ''} • ${item['voteCount']} votes',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                onPressed: () => _vote('${item['id']}'),
                icon: const Icon(Icons.thumb_up),
              ),
            ],
          ),
        ),
      ),
    ];
    if (_hostUserId == widget.currentUserId) {
      rows.insert(
        0,
        FilledButton.icon(
          onPressed: _advance,
          icon: const Icon(Icons.skip_next),
          label: const Text('Advance next winner'),
        ),
      );
    }
    return rows;
  }
}
