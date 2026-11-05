import 'package:flutter/material.dart';

import '../auth/domain/auth_models.dart';
import '../social/social_api.dart';
import '../ui/music_room_ui.dart';
import 'playlist_api.dart';
import 'playlist_realtime.dart';

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({
    required this.api,
    required this.currentUserId,
    this.socialApi,
    this.realtime,
    this.showAppBar = true,
    super.key,
  });

  final PlaylistApi api;
  final String currentUserId;
  final SocialClient? socialApi;
  final PlaylistRealtime? realtime;
  final bool showAppBar;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  List<Map<String, Object?>> _mine = <Map<String, Object?>>[];
  List<Map<String, Object?>> _discover = <Map<String, Object?>>[];
  List<Map<String, Object?>> _invitations = <Map<String, Object?>>[];
  List<Object?> _tracks = <Object?>[];
  Map<String, Object?>? _selected;
  String? _openingId;
  String? _error;
  String? _conflict;
  bool _loading = true;
  final _search = TextEditingController();
  RealtimeViewState? _realtimeState;
  Future<Map<String, Object?>> Function(int revision)? _retryMutation;

  @override
  void initState() {
    super.initState();
    widget.realtime?.onStatus = (state) {
      if (mounted) setState(() => _realtimeState = state);
    };
    _loadLists();
  }

  @override
  void dispose() {
    widget.realtime?.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadLists() async {
    try {
      final values = await Future.wait([
        widget.api.mine(),
        widget.api.discover(),
      ]);
      if (!mounted) return;
      setState(() {
        _mine = values[0];
        _discover = values[1];
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _message(error);
        });
      }
    }
  }

  Future<void> _open(Map<String, Object?> playlist) async {
    final id = playlist['id'] as String?;
    if (id == null) return;
    _openingId = id;
    widget.realtime?.dispose();
    try {
      final fresh = await widget.api.get(id);
      if (!mounted || _openingId != id) return;
      setState(() {
        _selected = fresh;
        _conflict = null;
        _error = null;
      });
      await _loadInvitations();
      widget.realtime?.connect(id, (payload) async {
        if (payload?['playlistId'] != null && payload?['playlistId'] != id) {
          return;
        }
        final revision = payload?['revision'];
        final current = _selected?['currentRevision'];
        if (revision is num && current is num && revision <= current) return;
        await _refreshSelected(id);
      });
    } on ApiFailure catch (error) {
      if (mounted && _openingId == id) {
        setState(() {
          _selected = null;
          _error = error.message;
        });
      }
    }
  }

  Future<void> _refreshSelected(String id) async {
    try {
      final fresh = await widget.api.get(id);
      if (mounted && _selected?['id'] == id) {
        setState(() => _selected = fresh);
      }
    } on ApiFailure catch (error) {
      if (mounted && _selected?['id'] == id) {
        setState(() {
          _openingId = null;
          _selected = null;
          _error = error.message;
        });
      }
      if (error.code == 'PLAYLIST_NOT_FOUND') {
        if (mounted) {
          setState(() => _realtimeState = RealtimeViewState.accessLost);
        }
        widget.realtime?.dispose();
        await _loadLists();
      }
    }
  }

  Future<void> _loadInvitations() async {
    final id = _selected?['id'] as String?;
    if (id == null || _selected?['ownerUserId'] != widget.currentUserId) {
      if (mounted) setState(() => _invitations = <Map<String, Object?>>[]);
      return;
    }
    try {
      final rows = await widget.api.invitations(id);
      if (mounted) setState(() => _invitations = rows);
    } catch (_) {}
  }

  Future<void> _create() async {
    final title = TextEditingController();
    final description = TextEditingController();
    var visibility = 'public';
    var policy = 'everyone';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) {
          return AlertDialog(
            title: const Text('Create playlist'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Title'),
                  ),
                  TextField(
                    controller: description,
                    decoration: const InputDecoration(labelText: 'Description'),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: visibility,
                    items: const [
                      DropdownMenuItem(value: 'public', child: Text('Public')),
                      DropdownMenuItem(
                        value: 'private',
                        child: Text('Private'),
                      ),
                    ],
                    onChanged: (value) =>
                        setDialog(() => visibility = value ?? visibility),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: policy,
                    items: const [
                      DropdownMenuItem(
                        value: 'everyone',
                        child: Text('Everyone can edit'),
                      ),
                      DropdownMenuItem(
                        value: 'invited_only',
                        child: Text('Invitees can edit'),
                      ),
                    ],
                    onChanged: (value) =>
                        setDialog(() => policy = value ?? policy),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Create'),
              ),
            ],
          );
        },
      ),
    );
    final newTitle = title.text.trim();
    final newDescription = description.text.trim();
    title.dispose();
    description.dispose();
    if (ok != true || newTitle.isEmpty) return;
    try {
      final created = await widget.api.create(
        newTitle,
        description: newDescription,
        visibility: visibility,
        editPolicy: policy,
      );
      await _loadLists();
      await _open(created);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  Future<void> _mutate(
    Future<Map<String, Object?>> Function(int revision) action,
  ) async {
    final selected = _selected;
    if (selected == null) return;
    final revision = selected['currentRevision'];
    if (revision is! int) return;
    try {
      await action(revision);
      final id = selected['id'] as String;
      await _refreshSelected(id);
      await _loadLists();
      await _loadInvitations();
      if (mounted) {
        setState(() {
          _conflict = null;
          _retryMutation = null;
        });
      }
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() {
          _conflict = error.code == 'PLAYLIST_REVISION_CONFLICT'
              ? 'Another listener changed this playlist. Your edit was not applied; the latest version is now shown.'
              : error.message;
          _retryMutation = error.code == 'PLAYLIST_REVISION_CONFLICT'
              ? action
              : null;
        });
      }
      if (error.code == 'PLAYLIST_REVISION_CONFLICT') {
        await _refreshSelected(selected['id'] as String);
      }
    }
  }

  Future<void> _searchTracks() async {
    if (_search.text.trim().isEmpty) return;
    try {
      final results = await widget.api.searchTracks(_search.text.trim());
      if (mounted) setState(() => _tracks = results);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  Future<void> _edit() async {
    final selected = _selected;
    if (selected == null || selected['ownerUserId'] != widget.currentUserId) {
      return;
    }
    final title = TextEditingController(text: selected['title'] as String?);
    final description = TextEditingController(
      text: selected['description'] as String? ?? '',
    );
    var visibility = selected['visibility'] as String? ?? 'public';
    var policy = selected['editPolicy'] as String? ?? 'everyone';
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Edit playlist'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                TextField(
                  controller: description,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: visibility,
                  items: const [
                    DropdownMenuItem(value: 'public', child: Text('Public')),
                    DropdownMenuItem(value: 'private', child: Text('Private')),
                  ],
                  onChanged: (value) =>
                      setDialog(() => visibility = value ?? visibility),
                ),
                DropdownButtonFormField<String>(
                  initialValue: policy,
                  items: const [
                    DropdownMenuItem(
                      value: 'everyone',
                      child: Text('Everyone can edit'),
                    ),
                    DropdownMenuItem(
                      value: 'invited_only',
                      child: Text('Invitees can edit'),
                    ),
                  ],
                  onChanged: (value) =>
                      setDialog(() => policy = value ?? policy),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final newTitle = title.text.trim();
    final newDescription = description.text.trim();
    title.dispose();
    description.dispose();
    if (save != true || newTitle.isEmpty) return;
    await _mutate(
      (revision) => widget.api.update(
        selected['id'] as String,
        baseRevision: revision,
        title: newTitle,
        description: newDescription,
        visibility: visibility,
        editPolicy: policy,
      ),
    );
  }

  Future<void> _delete() async {
    final selected = _selected;
    if (selected == null || selected['ownerUserId'] != widget.currentUserId) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete playlist?'),
        content: Text('“${selected['title']}” will be permanently deleted.'),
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
      await widget.api.delete(selected['id'] as String);
      widget.realtime?.dispose();
      if (mounted) {
        setState(() {
          _selected = null;
          _invitations = <Map<String, Object?>>[];
          _tracks = <Object?>[];
        });
      }
      await _loadLists();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _inviteUser() async {
    final api = widget.socialApi;
    final selected = _selected;
    if (api == null || selected == null) return;
    final query = TextEditingController();
    List<Object?> results = <Object?>[];
    String? searchError;
    final userId = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Invite a collaborator'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: query,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Name or bio'),
                ),
                if (searchError != null) Text(searchError!),
                ...results.whereType<Map<String, Object?>>().map((user) {
                  final profile =
                      user['public'] as Map<String, Object?>? ??
                      <String, Object?>{};
                  return ListTile(
                    title: Text(
                      profile['displayName'] as String? ?? 'Music listener',
                    ),
                    subtitle: Text(profile['bio'] as String? ?? ''),
                    trailing: IconButton(
                      tooltip: 'Invite',
                      icon: const Icon(Icons.person_add_outlined),
                      onPressed: () =>
                          Navigator.pop(dialogContext, user['id'] as String),
                    ),
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () async {
                if (query.text.trim().length < 2) return;
                try {
                  final found = await api.searchUsers(query.text.trim());
                  setDialog(() {
                    results = found;
                    searchError = null;
                  });
                } on Object catch (error) {
                  setDialog(() => searchError = _message(error));
                }
              },
              child: const Text('Search'),
            ),
          ],
        ),
      ),
    );
    query.dispose();
    if (userId == null) return;
    await _mutate(
      (revision) => widget.api.invite(
        selected['id'] as String,
        userId,
        baseRevision: revision,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = (_selected?['items'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .toList();
    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(
              title: const Text('Playlists'),
              actions: [
                IconButton(
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  tooltip: 'Create playlist',
                ),
              ],
            )
          : null,
      floatingActionButton: widget.showAppBar
          ? null
          : FloatingActionButton(
              onPressed: _create,
              tooltip: 'Create playlist',
              child: const Icon(Icons.add),
            ),
      body: _loading
          ? const Center(child: AppLoadingState(label: 'Loading playlists…'))
          : _error != null && _selected == null
          ? Center(
              child: AppErrorState(message: _error!, onRetry: _loadLists),
            )
          : Column(
              children: [
                if (_realtimeState != null)
                  RealtimeStatusBanner(state: _realtimeState!),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth < 720) {
                        return _selected == null
                            ? _playlistList()
                            : _editor(items, showBack: true);
                      }
                      return Row(
                        children: [
                          SizedBox(width: 300, child: _playlistList()),
                          const VerticalDivider(width: 1),
                          Expanded(
                            child: _selected == null
                                ? const Center(
                                    child: Text(
                                      'Select a playlist or create one.',
                                    ),
                                  )
                                : _editor(items),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _playlistList() {
    final ownIds = _mine.map((playlist) => playlist['id']).toSet();
    final discovery = _discover
        .where((playlist) => !ownIds.contains(playlist['id']))
        .toList();
    return RefreshIndicator(
      onRefresh: _loadLists,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const ListTile(title: Text('My playlists')),
          if (_mine.isEmpty)
            const ListTile(subtitle: Text('You have no playlists yet.')),
          ..._mine.map(
            (playlist) => ListTile(
              key: Key('playlist-mine-${playlist['id']}'),
              title: Text('${playlist['title']}'),
              subtitle: Text('${playlist['visibility']}'),
              selected: playlist['id'] == _selected?['id'],
              onTap: () => _open(playlist),
            ),
          ),
          const Divider(),
          const ListTile(title: Text('Discover')),
          if (discovery.isEmpty)
            const ListTile(subtitle: Text('No public playlists found.')),
          ...discovery.map((playlist) {
            final overlap = playlist['tasteOverlap'] as Map<Object?, Object?>?;
            final score = overlap?['score'];
            return ListTile(
              title: Text('${playlist['title']}'),
              subtitle: score is num ? Text('$score% taste match') : null,
              selected: playlist['id'] == _selected?['id'],
              onTap: () => _open(playlist),
            );
          }),
        ],
      ),
    );
  }

  Widget _editor(List<Map<String, dynamic>> items, {bool showBack = false}) {
    final selected = _selected!;
    final owner = selected['ownerUserId'] == widget.currentUserId;
    final canEdit = selected['canEdit'] == true;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (showBack)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                widget.realtime?.dispose();
                setState(() {
                  _openingId = null;
                  _selected = null;
                });
              },
              icon: const Icon(Icons.arrow_back),
              label: const Text('All playlists'),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                '${selected['title']}',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            if (owner)
              IconButton(
                tooltip: 'Edit playlist',
                onPressed: _edit,
                icon: const Icon(Icons.edit_outlined),
              ),
            if (owner)
              IconButton(
                tooltip: 'Delete playlist',
                onPressed: _delete,
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        if (selected['description'] != null) Text('${selected['description']}'),
        Text(
          'Revision ${selected['currentRevision']}  |  ${selected['visibility']}  |  ${selected['editPolicy']}',
        ),
        if (!canEdit)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('View only'),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_conflict != null)
          AppErrorState(
            title: 'Playlist updated elsewhere',
            message: _conflict!,
            onRetry: _retryMutation == null
                ? null
                : () => _mutate(_retryMutation!),
          ),
        const SizedBox(height: 12),
        if (canEdit) ...[
          TextField(
            controller: _search,
            decoration: InputDecoration(
              labelText: 'Search catalog',
              suffixIcon: IconButton(
                onPressed: _searchTracks,
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          ..._tracks.whereType<Map<String, dynamic>>().map(
            (track) => ListTile(
              title: Text('${track['title']}'),
              subtitle: Text('${track['artists'] ?? ''}'),
              trailing: IconButton(
                tooltip: 'Add track to playlist',
                icon: const Icon(Icons.add),
                onPressed: () => _mutate(
                  (revision) => widget.api.addItem(
                    selected['id'] as String,
                    track['id'] as String,
                    baseRevision: revision,
                  ),
                ),
              ),
            ),
          ),
        ],
        const Divider(),
        if (items.isEmpty) const Text('No tracks yet.'),
        ...items.asMap().entries.map((entry) {
          final index = entry.key;
          final item = entry.value;
          return ListTile(
            title: Text('${item['title'] ?? item['canonicalTrackId']}'),
            subtitle: Text('${item['artists'] ?? ''}'),
            trailing: Wrap(
              children: [
                IconButton(
                  tooltip: 'Move track earlier',
                  onPressed: !canEdit || index == 0
                      ? null
                      : () => _mutate(
                          (r) => widget.api.moveItem(
                            selected['id'] as String,
                            item['id'] as String,
                            index - 1,
                            baseRevision: r,
                          ),
                        ),
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton(
                  tooltip: 'Move track later',
                  onPressed: !canEdit || index == items.length - 1
                      ? null
                      : () => _mutate(
                          (r) => widget.api.moveItem(
                            selected['id'] as String,
                            item['id'] as String,
                            index + 1,
                            baseRevision: r,
                          ),
                        ),
                  icon: const Icon(Icons.arrow_downward),
                ),
                IconButton(
                  tooltip: 'Remove track',
                  onPressed: canEdit
                      ? () => _mutate(
                          (r) => widget.api.removeItem(
                            selected['id'] as String,
                            item['id'] as String,
                            baseRevision: r,
                          ),
                        )
                      : null,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          );
        }),
        if (owner && widget.socialApi != null) ...[
          const Divider(),
          Row(
            children: [
              const Expanded(child: Text('Invitations')),
              TextButton.icon(
                onPressed: _inviteUser,
                icon: const Icon(Icons.person_add_outlined),
                label: const Text('Invite'),
              ),
            ],
          ),
          ..._invitations.map(
            (invite) => ListTile(
              title: Text(_inviteeName(invite)),
              subtitle: Text('${invite['invitedUserId']}'),
              trailing: IconButton(
                tooltip: 'Remove invitation',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => _mutate(
                  (revision) => widget.api.removeInvitation(
                    selected['id'] as String,
                    invite['invitedUserId'] as String,
                    baseRevision: revision,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  String _inviteeName(Map<String, Object?> invitation) {
    final user = invitation['user'] as Map<Object?, Object?>?;
    final profile = user?['public'] as Map<Object?, Object?>?;
    final displayName = profile?['displayName'];
    return displayName is String && displayName.isNotEmpty
        ? displayName
        : 'Music listener';
  }

  String _message(Object value) =>
      value is ApiFailure ? value.message : safeFailureMessage(value);
}
