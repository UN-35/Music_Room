import 'package:flutter/material.dart';

import 'vote_events_api.dart';

class VoteEventsScreen extends StatefulWidget {
  const VoteEventsScreen({
    required this.api,
    required this.currentUserId,
    super.key,
  });
  final VoteEventsApi api;
  final String currentUserId;
  @override
  State<VoteEventsScreen> createState() => _VoteEventsScreenState();
}

class _VoteEventsScreenState extends State<VoteEventsScreen> {
  final _title = TextEditingController(text: 'Open Track Vote');
  final _query = TextEditingController(text: 'blue');
  List<Object?> _events = <Object?>[];
  List<Object?> _tracks = <Object?>[];
  List<Object?> _queue = <Object?>[];
  String? _eventId;
  String? _hostUserId;
  String? _error;
  bool _loading = true;
  String _visibility = 'public';
  String _policy = 'everyone';
  @override
  void initState() {
    super.initState();
    _loadEvents();
  }

  @override
  void dispose() {
    _title.dispose();
    _query.dispose();
    super.dispose();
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
      final event = await widget.api.create(
        _title.text,
        visibility: _visibility,
        votingPolicy: _policy,
        location: _policy == 'location_and_time'
            ? {
                'centerLatitude': 0.0,
                'centerLongitude': 0.0,
                'radiusMeters': 1000.0,
                'startsAt': DateTime.now()
                    .subtract(const Duration(minutes: 1))
                    .toUtc()
                    .toIso8601String(),
                'endsAt': DateTime.now()
                    .add(const Duration(hours: 1))
                    .toUtc()
                    .toIso8601String(),
              }
            : null,
      );
      _eventId = event['id'] as String?;
      _hostUserId = event['hostUserId'] as String?;
      await _loadEvents();
      await _refreshQueue();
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
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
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
      await widget.api.suggest(_eventId!, id);
      await _refreshQueue();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _vote(String id) async {
    if (_eventId == null) return;
    try {
      await widget.api.vote(_eventId!, id);
      await _refreshQueue();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _advance() async {
    if (_eventId == null) return;
    try {
      await widget.api.advance(_eventId!);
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
    onTap: () {
      setState(() {
        _eventId = event['id'] as String?;
        _hostUserId = event['hostUserId'] as String?;
      });
      _refreshQueue();
    },
  );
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
    return values
        .whereType<Map<String, Object?>>()
        .map(
          (item) => ListTile(
            title: Text('Track ${item['canonicalTrackId']}'),
            subtitle: Text('${item['voteCount']} votes'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () => _vote('${item['id']}'),
                  icon: const Icon(Icons.thumb_up),
                ),
                if (_hostUserId == widget.currentUserId)
                  IconButton(
                    onPressed: _advance,
                    icon: const Icon(Icons.skip_next),
                  ),
              ],
            ),
          ),
        )
        .toList();
  }
}
