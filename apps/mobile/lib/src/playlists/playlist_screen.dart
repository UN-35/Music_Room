import 'dart:async';

import 'package:flutter/material.dart';

import '../auth/domain/auth_models.dart';
import '../social/listener_profile_screen.dart';
import '../social/social_api.dart';
import '../ui/app_colors.dart';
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
    this.onCreateViewChanged,
    this.onDetailViewChanged,
    this.onPlayPlaylist,
    super.key,
  });

  final Future<void> Function(String playlistId)? onPlayPlaylist;
  final PlaylistApi api;
  final String currentUserId;
  final SocialClient? socialApi;
  final PlaylistRealtime? realtime;
  final bool showAppBar;
  final ValueChanged<bool>? onCreateViewChanged;
  final ValueChanged<bool>? onDetailViewChanged;

  @override
  State<PlaylistScreen> createState() => PlaylistScreenState();
}

class PlaylistScreenState extends State<PlaylistScreen> {
  String? _playingId;
  List<Map<String, Object?>> _mine = <Map<String, Object?>>[];
  List<Map<String, Object?>> _discover = <Map<String, Object?>>[];
  List<Map<String, Object?>> _invitations = <Map<String, Object?>>[];

  Map<String, Object?>? _selected;
  String? _openingId;
  String? _error;
  String? _conflict;
  bool _loading = true;
  bool _creating = false;
  bool _saving = false;
  final _pendingTrackIds = <String>{};
  String? _createError;
  final _title = TextEditingController();
  final _description = TextEditingController();
  String _visibility = 'public';
  String _editPolicy = 'everyone';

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

    _title.dispose();
    _description.dispose();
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
      widget.onDetailViewChanged?.call(true);
      await _loadInvitations();
      if (!mounted || _openingId != id) return;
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
        widget.onDetailViewChanged?.call(true);
      }
    } on ApiFailure catch (error) {
      if (mounted && _selected?['id'] == id) {
        setState(() {
          _openingId = null;
          _selected = null;
          _error = error.message;
        });
        widget.onDetailViewChanged?.call(false);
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

  void _create() {
    setState(() {
      _creating = true;
      _createError = null;
    });
    widget.onCreateViewChanged?.call(true);
  }

  void closeCreateView() {
    if (!_creating) return;
    setState(() => _creating = false);
    widget.onCreateViewChanged?.call(false);
  }

  Future<void> _submitPlaylist() async {
    if (_saving || _title.text.trim().isEmpty) return;
    setState(() {
      _saving = true;
      _createError = null;
    });
    try {
      final created = await widget.api.create(
        _title.text.trim(),
        description: _description.text.trim(),
        visibility: _visibility,
        editPolicy: _editPolicy,
      );
      if (!mounted) return;
      _title.clear();
      _description.clear();
      _visibility = 'public';
      _editPolicy = 'everyone';
      closeCreateView();
      await _loadLists();
      await _open(created);
    } catch (error) {
      if (mounted) setState(() => _createError = _message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _creationPage() => Scaffold(
    appBar: widget.showAppBar
        ? AppBar(
            title: const Text('New playlist'),
            leading: BackButton(onPressed: closeCreateView),
          )
        : null,
    body: Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_createError != null)
                        AppErrorState(message: _createError!),
                      TextField(
                        key: const Key('playlist-name'),
                        controller: _title,
                        enabled: !_saving,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Playlist name',
                        ),
                      ),
                      const SizedBox(height: 24),
                      TextField(
                        controller: _description,
                        enabled: !_saving,
                        minLines: 3,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                          alignLabelWithHint: true,
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                        ),
                      ),
                      const SizedBox(height: 24),
                      _creationLabel('VISIBILITY'),
                      _creationOptions(
                        options: const {
                          'public': 'Public',
                          'private': 'Private',
                        },
                        selected: _visibility,
                        onSelected: (value) =>
                            setState(() => _visibility = value),
                      ),
                      const SizedBox(height: 22),
                      _creationLabel('WHO CAN EDIT'),
                      _creationOptions(
                        options: const {
                          'everyone': 'Everyone',
                          'invited_only': 'Invited',
                        },
                        selected: _editPolicy,
                        onSelected: (value) =>
                            setState(() => _editPolicy = value),
                      ),
                    ],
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
                    key: const Key('create-playlist-submit'),
                    onPressed: _saving || _title.text.trim().isEmpty
                        ? null
                        : _submitPlaylist,
                    child: Text(_saving ? 'Creating…' : 'Create playlist'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _creationLabel(String label) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      label,
      style: TextStyle(
        color: AppColors.textMuted,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
    ),
  );

  Widget _creationOptions({
    required Map<String, String> options,
    required String selected,
    required ValueChanged<String> onSelected,
  }) => _PlaylistChoices(
    options: options,
    selected: selected,
    onSelected: onSelected,
    enabled: !_saving,
  );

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

  String get selectedPlaylistTitle =>
      _selected?['title'] as String? ?? 'Playlist';

  void closeDetailView() {
    if (_selected == null) return;
    widget.realtime?.dispose();
    setState(() {
      _openingId = null;
      _selected = null;
      _invitations = [];
      _conflict = null;
      _error = null;
      _realtimeState = null;
    });
    widget.onDetailViewChanged?.call(false);
  }

  Future<void> _addTrack() async {
    final selected = _selected;
    if (selected == null || selected['canEdit'] != true) return;
    final track = await _showPlaylistSheet<Map<String, Object?>>(
      context: context,
      builder: (_) => _PlaylistSearchSheet(
        title: 'Add a track',
        placeholder: 'Search songs, artists, or albums',
        search: widget.api.searchTracks,
        listeners: false,
        excludedIds: _trackIds(selected).union(_pendingTrackIds),
      ),
    );
    if (!mounted || track == null || _selected?['id'] != selected['id']) return;
    final id = track['id'] as String;
    if (_trackIds(_selected!).contains(id) || _pendingTrackIds.contains(id)) {
      return;
    }
    setState(() => _pendingTrackIds.add(id));
    try {
      await _mutate((revision) {
        if (_trackIds(_selected ?? selected).contains(id)) {
          throw const ApiFailure(
            message: 'This track is already in the playlist.',
          );
        }
        return widget.api.addItem(
          selected['id'] as String,
          id,
          baseRevision: revision,
        );
      });
    } finally {
      if (mounted) setState(() => _pendingTrackIds.remove(id));
    }
  }

  Set<String> _trackIds(Map<String, Object?> playlist) =>
      (playlist['items'] as List? ?? [])
          .whereType<Map<String, Object?>>()
          .map((item) => item['canonicalTrackId'])
          .whereType<String>()
          .toSet();

  Future<void> _edit() async {
    final selected = _selected;
    if (selected == null || selected['ownerUserId'] != widget.currentUserId) {
      return;
    }
    final edits = await _showPlaylistSheet<_PlaylistEdits>(
      context: context,
      builder: (_) => _PlaylistEditSheet(playlist: selected),
    );
    if (!mounted || edits == null || _selected?['id'] != selected['id']) return;
    await _mutate(
      (revision) => widget.api.update(
        selected['id'] as String,
        baseRevision: revision,
        title: edits.title,
        description: edits.description,
        visibility: edits.visibility,
        editPolicy: edits.editPolicy,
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
        });
      }
      widget.onDetailViewChanged?.call(false);
      await _loadLists();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _inviteUser() async {
    final api = widget.socialApi;
    final selected = _selected;
    if (api == null || selected == null) return;
    final user = await _showPlaylistSheet<Map<String, Object?>>(
      context: context,
      builder: (_) => _PlaylistSearchSheet(
        title: 'Invite a listener',
        placeholder: 'Search by name or bio',
        search: api.searchUsers,
        listeners: true,
        excludedIds: {
          widget.currentUserId,
          ..._invitations
              .map((row) => row['invitedUserId'])
              .whereType<String>(),
        },
      ),
    );
    if (!mounted || user == null || _selected?['id'] != selected['id']) return;
    await _mutate(
      (revision) => widget.api.invite(
        selected['id'] as String,
        user['id'] as String,
        baseRevision: revision,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_creating) return _creationPage();
    final selected = _selected;
    final items = (selected?['items'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(
              title: Text(
                selected == null ? 'Playlists' : selectedPlaylistTitle,
              ),
              leading: selected == null
                  ? null
                  : BackButton(onPressed: closeDetailView),
            )
          : null,
      floatingActionButton: selected == null
          ? FloatingActionButton(
              key: const Key('create-playlist-open'),
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.onAccent,
              onPressed: _create,
              tooltip: 'Create playlist',
              child: const Icon(Icons.add),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: _loading
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: MusicRoomSkeleton(key: Key('playlists-skeleton')),
                )
              : selected == null
              ? _playlistList()
              : _editor(items),
        ),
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
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
        children: [
          if (_error != null)
            AppErrorState(message: _error!, onRetry: _loadLists),
          if (_realtimeState == RealtimeViewState.accessLost)
            AppErrorState(message: 'Your access to that playlist has changed.'),
          _listHeading('MY PLAYLISTS'),
          if (_mine.isEmpty)
            _emptyState(
              icon: Icons.library_music_outlined,
              title: 'Your next mix starts here',
              message: 'Tap + to collect your favorites and make room for new discoveries.',
            ),
          ..._mine.map((playlist) => _playlistTile(playlist, mine: true)),
          _listHeading('DISCOVER'),
          if (discovery.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'New mixes will find their way here. Check back soon.',
                style: TextStyle(color: AppColors.textMuted),
              ),
            ),
          ...discovery.map((playlist) => _playlistTile(playlist, mine: false)),
        ],
      ),
    );
  }

  Widget _listHeading(
    String label, {
    EdgeInsets padding = const EdgeInsets.only(top: 20, bottom: 12),
  }) => Padding(
    padding: padding,
    child: Text(
      label,
      style: TextStyle(
        color: AppColors.textMuted,
        fontWeight: FontWeight.w800,
        fontSize: 12,
        letterSpacing: 1.3,
      ),
    ),
  );

  Future<void> _playPlaylist(String id) async {
    if (_playingId != null) return;
    setState(() => _playingId = id);
    try {
      await widget.onPlayPlaylist!(id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ApiFailure
                  ? error.message
                  : 'Could not start this playlist. Try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _playingId = null);
    }
  }

  Widget _playlistTile(Map<String, Object?> playlist, {required bool mine}) {
    final count = (playlist['items'] as List? ?? []).length;
    final overlap = playlist['tasteOverlap'] as Map?;
    final score = overlap?['score'];
    final detail = mine
        ? (playlist['editPolicy'] == 'everyone'
              ? 'everyone can edit'
              : 'invited editors')
        : (score is num ? '$score% taste match' : 'discover a new mix');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          key: Key('playlist-${mine ? 'mine' : 'discover'}-${playlist['id']}'),
          borderRadius: BorderRadius.circular(20),
          onTap: () => _open(playlist),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHighlight,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    Icons.library_music_rounded,
                    color: AppColors.accent,
                    size: 27,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${playlist['title']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$count ${count == 1 ? 'track' : 'tracks'} · $detail',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onPlayPlaylist != null)
                  IconButton(
                    key: Key('playlist-play-${playlist['id']}'),
                    tooltip: 'Play playlist',
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.all(6),
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    style: IconButton.styleFrom(
                      shape: const CircleBorder(),
                      side: BorderSide(color: AppColors.accent),
                      foregroundColor: AppColors.accent,
                    ),
                    onPressed: _playingId == null
                        ? () => _playPlaylist(playlist['id'] as String)
                        : null,
                    icon: _playingId == playlist['id']
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.play_arrow_rounded),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _metadataPill(String label, {bool accent = false}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: AppColors.divider),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            color: accent ? AppColors.accent : AppColors.textMuted,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ],
    ),
  );

  Widget _policyBadge({required bool visibility}) {
    final value = _selected![visibility ? 'visibility' : 'editPolicy'];
    final label = visibility
        ? (value == 'public' ? 'Public' : 'Private')
        : (value == 'everyone' ? 'Everyone can edit' : 'Invited can edit');
    return _metadataPill(label, accent: !visibility || value == 'public');
  }

  Widget _editor(List<Map<String, dynamic>> items) {
    final selected = _selected!;
    final owner = selected['ownerUserId'] == widget.currentUserId;
    final canEdit = selected['canEdit'] == true;
    final description = selected['description'] as String? ?? '';
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _policyBadge(visibility: true),
                  _policyBadge(visibility: false),
                ],
              ),
            ),
            if (owner)
              PopupMenuButton<String>(
                color: AppColors.surface,
                surfaceTintColor: Colors.transparent,
                tooltip: 'Playlist options',
                onSelected: (value) => value == 'edit' ? _edit() : _delete(),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit details')),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete playlist'),
                  ),
                ],
              ),
          ],
        ),
        if (description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              description,
              style: TextStyle(color: AppColors.textMuted, height: 1.5),
            ),
          ),
        const SizedBox(height: 20),
        Row(
          children: [
            if (owner && _invitations.isNotEmpty) ...[
              SizedBox(
                width: 28.0 + (_invitations.length.clamp(1, 3) - 1) * 20,
                height: 30,
                child: Stack(
                  children: [
                    for (var i = 0; i < _invitations.length.clamp(1, 3); i++)
                      Positioned(
                        left: i * 20.0,
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: [
                            AppColors.accent,
                            const Color(0xFF8ED2FF),
                            const Color(0xFFFFB5A7),
                          ][i],
                          child: Text(
                            _initial(_inviteeName(_invitations[i])),
                            style: const TextStyle(
                              color: Colors.black87,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                '${items.length} ${items.length == 1 ? 'track' : 'tracks'}${owner && _invitations.isNotEmpty ? ' · ${_invitations.length} invited' : ''}${!canEdit ? ' · View only' : ''}',
                style: TextStyle(color: AppColors.textMuted),
              ),
            ),
            if (canEdit)
              IconButton(
                key: const Key('playlist-add-track'),
                tooltip: 'Add track',
                onPressed: _pendingTrackIds.isEmpty ? _addTrack : null,
                icon: const Icon(Icons.add_rounded),
              ),
          ],
        ),
        if (_error != null) AppErrorState(message: _error!),
        if (_conflict != null)
          AppErrorState(
            title: 'Playlist updated elsewhere',
            message: _conflict!,
            onRetry: _retryMutation == null
                ? null
                : () => _mutate(_retryMutation!),
          ),
        const SizedBox(height: 20),
        if (items.isEmpty)
          _emptyState(
            icon: Icons.queue_music_rounded,
            title: 'Every mix starts with one song',
            message: canEdit
                ? 'Add a track to give this playlist its first spark.'
                : 'This playlist is waiting for its first track.',
          ),
        if (canEdit && items.isNotEmpty)
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: items.length,
            onReorderItem: (oldIndex, newIndex) {
              if (newIndex != oldIndex) {
                _moveTrack(items[oldIndex], newIndex);
              }
            },
            itemBuilder: (_, index) =>
                _trackRow(items[index], index, items.length, canEdit: true),
          )
        else
          for (var index = 0; index < items.length; index++)
            _trackRow(items[index], index, items.length, canEdit: false),
        if (owner) ...[
          Padding(
            padding: const EdgeInsets.only(top: 20, bottom: 12),
            child: Row(
              children: [
                Expanded(
                  child: _listHeading(
                    'INVITED LISTENERS',
                    padding: EdgeInsets.zero,
                  ),
                ),
                if (widget.socialApi != null)
                  IconButton(
                    key: const Key('playlist-invite-listener'),
                    tooltip: 'Invite a listener',
                    onPressed: _inviteUser,
                    icon: const Icon(Icons.add_rounded),
                  ),
              ],
            ),
          ),
          if (_invitations.isEmpty)
            Text(
              'No listeners invited yet.',
              style: TextStyle(color: AppColors.textMuted),
            ),
          for (final invite in _invitations)
            ListTile(
              key: Key('playlist-listener-${invite['invitedUserId']}'),
              onTap: widget.socialApi == null
                  ? null
                  : () => openListenerProfile(
                      context,
                      widget.socialApi!,
                      invite['invitedUserId'] as String,
                    ),
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: AppColors.surfaceHighlight,
                child: Text(
                  _initial(_inviteeName(invite)),
                  style: TextStyle(color: AppColors.accent),
                ),
              ),
              title: Text(_inviteeName(invite)),
              trailing: IconButton(
                tooltip: 'Remove invitation',
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(6),
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                icon: const Icon(Icons.close_rounded),
                onPressed: () => _mutate(
                  (revision) => widget.api.removeInvitation(
                    selected['id'] as String,
                    invite['invitedUserId'] as String,
                    baseRevision: revision,
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  void _moveTrack(Map<String, dynamic> item, int position) {
    final id = _selected?['id'] as String?;
    if (id == null) return;
    _mutate(
      (revision) => widget.api.moveItem(
        id,
        item['id'] as String,
        position,
        baseRevision: revision,
      ),
    );
  }

  Widget _trackRow(
    Map<String, dynamic> item,
    int index,
    int count, {
    required bool canEdit,
  }) => Container(
    key: ValueKey('playlist-track-${item['id']}'),
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: Row(
        children: [
          if (canEdit) ...[
            ReorderableDragStartListener(
              index: index,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 12,
                ),
                child: Icon(
                  Icons.drag_handle_rounded,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          SizedBox(
            width: 42,
            height: 42,
            child: Icon(
              Icons.music_note_rounded,
              color: AppColors.accent,
              size: 28,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item['title'] ?? item['canonicalTrackId']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  _artistNames(item['artists']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          if (canEdit)
            IconButton(
              key: Key('playlist-remove-track-${item['id']}'),
              tooltip: 'Remove track',
              iconSize: 16,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.all(6),
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              icon: const Icon(Icons.close_rounded),
              onPressed: () => _mutate(
                (revision) => widget.api.removeItem(
                  _selected!['id'] as String,
                  item['id'] as String,
                  baseRevision: revision,
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _emptyState({
    required IconData icon,
    required String title,
    required String message,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
    child: Column(
      children: [
        Icon(icon, color: AppColors.accent, size: 42),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted, height: 1.5),
        ),
      ],
    ),
  );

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

String _artistNames(Object? artists) =>
    artists is List ? artists.join(', ') : artists?.toString() ?? '';

String _initial(String name) =>
    name.isEmpty ? '?' : name.characters.first.toUpperCase();

class _PlaylistSearchSheet extends StatefulWidget {
  const _PlaylistSearchSheet({
    required this.title,
    required this.placeholder,
    required this.search,
    required this.listeners,
    this.excludedIds = const {},
  });
  final String title;
  final String placeholder;
  final Future<List<Object?>> Function(String query) search;
  final bool listeners;
  final Set<String> excludedIds;

  @override
  State<_PlaylistSearchSheet> createState() => _PlaylistSearchSheetState();
}

class _PlaylistSearchSheetState extends State<_PlaylistSearchSheet> {
  final _query = TextEditingController();
  Timer? _debounce;
  int _version = 0;
  bool _loading = false;
  bool _selecting = false;
  List<Object?> _results = [];
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _debounce?.cancel();
    final query = value.trim();
    final version = ++_version;
    setState(() {
      _loading = query.length >= 2;
      _error = null;
      _results = [];
    });
    if (query.length < 2) return;
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => _search(query, version),
    );
  }

  Future<void> _search(String query, int version) async {
    try {
      final results = await widget.search(query);
      if (!mounted || version != _version) return;
      setState(() {
        _results = results
            .where(
              (value) =>
                  value is Map && !widget.excludedIds.contains(value['id']),
            )
            .toList();
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted || version != _version) return;
      setState(() {
        _error = error is ApiFailure
            ? error.message
            : safeFailureMessage(error);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.title,
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              tooltip: 'Close search',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _query,
          autofocus: true,
          onChanged: _changed,
          decoration: InputDecoration(
            hintText: widget.placeholder,
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _query.clear();
                      _changed('');
                    },
                  ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(child: _body()),
      ],
    ),
  );

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: Text(_error!, textAlign: TextAlign.center));
    }
    if (_query.text.trim().length < 2) {
      return Center(
        child: Text(
          widget.listeners
              ? 'Find someone to build this mix with.'
              : 'Find the next song for your mix.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted),
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Text(
          'No matches found.',
          style: TextStyle(color: AppColors.textMuted),
        ),
      );
    }
    return ListView.separated(
      itemCount: _results.length,
      separatorBuilder: (_, _) => Divider(height: 1, color: AppColors.divider),
      itemBuilder: (context, index) {
        final row = Map<String, Object?>.from(_results[index] as Map);
        final public = row['public'] as Map? ?? {};
        final title =
            (widget.listeners ? public['displayName'] : row['title'])
                ?.toString() ??
            (widget.listeners ? 'Music listener' : 'Unknown track');
        final subtitle = widget.listeners
            ? public['bio']?.toString() ?? ''
            : _artistNames(row['artists']);
        void choose() {
          if (_selecting || widget.excludedIds.contains(row['id'])) return;
          _selecting = true;
          Navigator.pop(context, row);
        }

        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            backgroundColor: AppColors.surfaceHighlight,
            child: Icon(
              widget.listeners ? Icons.person_rounded : Icons.album_rounded,
              color: AppColors.accent,
            ),
          ),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: row['id'] is String ? choose : null,
        );
      },
    );
  }
}

Future<T?> _showPlaylistSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: false,
  backgroundColor: AppColors.surface,
  constraints: const BoxConstraints(maxWidth: 760),
  builder: (context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final available =
        MediaQuery.sizeOf(context).height -
        keyboard -
        MediaQuery.paddingOf(context).top -
        36;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SizedBox(
        height: (available * 0.9).clamp(160.0, 760.0),
        child: builder(context),
      ),
    );
  },
);

class _PlaylistChoices extends StatelessWidget {
  const _PlaylistChoices({
    required this.options,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });
  final Map<String, String> options;
  final String selected;
  final ValueChanged<String> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: AppColors.surfaceHighlight,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        for (final option in options.entries)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Semantics(
                checked: selected == option.key,
                inMutuallyExclusiveGroup: true,
                child: Material(
                  color: selected == option.key
                      ? AppColors.accent
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    onTap: enabled ? () => onSelected(option.key) : null,
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      height: 40,
                      child: Center(
                        child: Text(
                          option.value,
                          style: TextStyle(
                            color: selected == option.key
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
          ),
      ],
    ),
  );
}

class _PlaylistEdits {
  const _PlaylistEdits(
    this.title,
    this.description,
    this.visibility,
    this.editPolicy,
  );
  final String title;
  final String description;
  final String visibility;
  final String editPolicy;
}

class _PlaylistEditSheet extends StatefulWidget {
  const _PlaylistEditSheet({required this.playlist});
  final Map<String, Object?> playlist;

  @override
  State<_PlaylistEditSheet> createState() => _PlaylistEditSheetState();
}

class _PlaylistEditSheetState extends State<_PlaylistEditSheet> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  late String _visibility;
  late String _editPolicy;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(
      text: widget.playlist['title'] as String? ?? '',
    );
    _description = TextEditingController(
      text: widget.playlist['description'] as String? ?? '',
    );
    _visibility = widget.playlist['visibility'] as String? ?? 'public';
    _editPolicy = widget.playlist['editPolicy'] as String? ?? 'everyone';
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  bool get _changed =>
      _title.text.trim() != widget.playlist['title'] ||
      _description.text.trim() != (widget.playlist['description'] ?? '') ||
      _visibility != widget.playlist['visibility'] ||
      _editPolicy != widget.playlist['editPolicy'];

  Widget _label(String value) => Padding(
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

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Edit playlist',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              tooltip: 'Close editor',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _title,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Playlist name'),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _description,
                onChanged: (_) => setState(() {}),
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  alignLabelWithHint: true,
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
              const SizedBox(height: 24),
              _label('VISIBILITY'),
              _PlaylistChoices(
                options: const {'public': 'Public', 'private': 'Private'},
                selected: _visibility,
                onSelected: (value) => setState(() => _visibility = value),
              ),
              const SizedBox(height: 22),
              _label('WHO CAN EDIT'),
              _PlaylistChoices(
                options: const {
                  'everyone': 'Everyone',
                  'invited_only': 'Invited',
                },
                selected: _editPolicy,
                onSelected: (value) => setState(() => _editPolicy = value),
              ),
            ],
          ),
        ),
      ),
      SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.divider)),
          ),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: !_changed || _title.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(
                      context,
                      _PlaylistEdits(
                        _title.text.trim(),
                        _description.text.trim(),
                        _visibility,
                        _editPolicy,
                      ),
                    ),
              child: const Text('Save changes'),
            ),
          ),
        ),
      ),
    ],
  );
}
