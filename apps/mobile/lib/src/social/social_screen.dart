import 'package:flutter/material.dart';

import '../auth/domain/auth_models.dart';
import '../ui/music_room_ui.dart';
import 'social_api.dart';

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({required this.api, super.key});

  final SocialClient api;

  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen> {
  Map<String, Object?>? profile;
  Map<String, Object?> preferences = <String, Object?>{};
  List<Object?> discovery = <Object?>[];
  List<Object?> friends = <Object?>[];
  List<Object?> incoming = <Object?>[];
  List<Object?> outgoing = <Object?>[];
  List<Object?> blocked = <Object?>[];
  String? error;
  late final SocialClient api;

  @override
  void initState() {
    super.initState();
    api = widget.api;
    _load();
  }

  Future<void> _load() async {
    try {
      final values = await Future.wait([
        api.myProfile(),
        api.preferences(),
        api.discovery(),
        api.friends(),
        api.incomingRequests(),
        api.outgoingRequests(),
        api.blockedUsers(),
      ]);
      if (!mounted) return;
      setState(() {
        profile = values[0] as Map<String, Object?>;
        preferences = values[1] as Map<String, Object?>;
        discovery = values[2] as List<Object?>;
        friends = values[3] as List<Object?>;
        incoming = values[4] as List<Object?>;
        outgoing = values[5] as List<Object?>;
        blocked = values[6] as List<Object?>;
        error = null;
      });
    } on Object catch (value) {
      if (mounted) setState(() => error = _message(value));
    }
  }

  Future<void> _addPreference() async {
    final value = TextEditingController();
    final kind = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add music preference'),
        content: TextField(
          controller: value,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Genre, artist, or track',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'artist'),
            child: const Text('Add artist'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'genre'),
            child: const Text('Add genre'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'track'),
            child: const Text('Add track'),
          ),
        ],
      ),
    );
    if (kind != null && value.text.trim().isNotEmpty) {
      await api.addPreference(kind, value.text);
      await _load();
    }
    value.dispose();
  }

  Future<void> _editProfile() async {
    final public = profile?['public'] as Map<String, Object?>?;
    final friends = profile?['friends'] as Map<String, Object?>?;
    final privateSection = profile?['private'] as Map<String, Object?>?;
    final display = TextEditingController(
      text: public?['displayName'] as String? ?? '',
    );
    final bio = TextEditingController(text: public?['bio'] as String? ?? '');
    final friendsNote = TextEditingController(
      text: friends?['note'] as String? ?? '',
    );
    final privateNote = TextEditingController(
      text: privateSection?['note'] as String? ?? '',
    );
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit public profile'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: display,
              decoration: const InputDecoration(labelText: 'Display name'),
            ),
            TextField(
              controller: bio,
              decoration: const InputDecoration(labelText: 'Bio'),
            ),
            TextField(
              controller: friendsNote,
              decoration: const InputDecoration(labelText: 'Friends note'),
            ),
            TextField(
              controller: privateNote,
              decoration: const InputDecoration(labelText: 'Private note'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (save == true) {
      await api.updateProfile({
        'publicDisplayName': display.text,
        'publicBio': bio.text,
        'friendsNote': friendsNote.text,
        'privateNote': privateNote.text,
      });
      await _load();
    }
    display.dispose();
    bio.dispose();
    friendsNote.dispose();
    privateNote.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final publicSection = profile?['public'] as Map<String, Object?>?;
    final friendSection = profile?['friends'] as Map<String, Object?>?;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profiles and preferences'),
        actions: [
          IconButton(
            key: const Key('user-search'),
            tooltip: 'Search users',
            icon: const Icon(Icons.search),
            onPressed: _searchUsers,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (error != null) AppErrorState(message: error!, onRetry: _load),
            if (profile == null && error == null)
              const AppLoadingState(label: 'Loading your community…'),
            if (publicSection != null)
              Text(
                publicSection['displayName'] as String? ?? 'My profile',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            if (publicSection != null)
              Text(publicSection['bio'] as String? ?? ''),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _editProfile,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit profile'),
              ),
            ),
            if (friendSection != null)
              ListTile(
                title: const Text('Friends section'),
                subtitle: Text(friendSection['note'] as String? ?? ''),
              ),
            Text('Friends', style: Theme.of(context).textTheme.titleLarge),
            if (profile != null && friends.isEmpty)
              const AppEmptyState(
                icon: Icons.people_outline,
                title: 'No accepted friends yet',
                message:
                    'Search for another listener to send a friend request.',
              ),
            ...friends.map((item) => _relationshipTile(item, 'friend')),
            if (incoming.isNotEmpty)
              Text(
                'Incoming requests',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ...incoming.map((item) => _relationshipTile(item, 'incoming')),
            if (outgoing.isNotEmpty)
              Text(
                'Outgoing requests',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ...outgoing.map((item) => _relationshipTile(item, 'outgoing')),
            if (blocked.isNotEmpty)
              Text(
                'Blocked users',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ...blocked.map((item) => _blockedTile(item)),
            const SizedBox(height: 16),
            Text(
              'My music preferences',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            ...preferences.entries.map(
              (entry) => Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('${entry.key}: '),
                  ...((entry.value as List<Object?>?) ?? <Object?>[]).map(
                    (value) => InputChip(
                      label: Text(value as String),
                      onDeleted: () => _removePreference(
                        entry.key.substring(0, entry.key.length - 1),
                        value,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _addPreference,
              icon: const Icon(Icons.add),
              label: const Text('Add artist preference'),
            ),
            const SizedBox(height: 16),
            Text(
              'Taste discovery',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            ...discovery.map((item) {
              final result = item as Map<String, Object?>;
              return ListTile(
                title: Text(
                  (result['public'] as Map<String, Object?>?)?['displayName']
                          as String? ??
                      'Music listener',
                ),
                subtitle: Text('${result['sharedCount']} shared preference(s)'),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _relationshipTile(Object? item, String state) {
    final row = item as Map<String, Object?>;
    final user = row['user'] as Map<String, Object?>? ?? <String, Object?>{};
    final public =
        user['public'] as Map<String, Object?>? ?? <String, Object?>{};
    final id = row['otherUserId'] as String?;
    final action = state == 'incoming'
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Accept friend request',
                icon: const Icon(Icons.person_add_alt_1),
                onPressed: id == null
                    ? null
                    : () => _relationshipAction(() => api.acceptFriend(id)),
              ),
              IconButton(
                tooltip: 'Reject friend request',
                icon: const Icon(Icons.person_remove_outlined),
                onPressed: id == null
                    ? null
                    : () => _relationshipAction(() => api.rejectFriend(id)),
              ),
            ],
          )
        : IconButton(
            tooltip: state == 'outgoing' ? 'Cancel request' : 'Remove friend',
            icon: Icon(
              state == 'outgoing' ? Icons.close : Icons.person_remove_outlined,
            ),
            onPressed: id == null
                ? null
                : () => _relationshipAction(
                    state == 'outgoing'
                        ? () => api.cancelFriend(id)
                        : () => api.removeFriend(id),
                  ),
          );
    return ListTile(
      title: Text(public['displayName'] as String? ?? 'Music listener'),
      onTap: id == null ? null : () => _viewProfile(id),
      trailing: action,
    );
  }

  Widget _blockedTile(Object? item) {
    final row = item as Map<String, Object?>;
    final public =
        row['public'] as Map<String, Object?>? ?? <String, Object?>{};
    final id = row['id'] as String?;
    return ListTile(
      title: Text(public['displayName'] as String? ?? 'Music listener'),
      trailing: IconButton(
        tooltip: 'Unblock user',
        icon: const Icon(Icons.lock_open_outlined),
        onPressed: id == null
            ? null
            : () => _relationshipAction(() => api.unblock(id)),
      ),
    );
  }

  Future<void> _relationshipAction(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } on Object catch (value) {
      if (mounted) setState(() => error = _message(value));
    }
  }

  Future<void> _viewProfile(String id) async {
    try {
      final viewed = await api.profile(id);
      if (!mounted) return;
      final public = viewed['public'] as Map<String, Object?>? ?? {};
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(public['displayName'] as String? ?? 'Profile'),
          content: SingleChildScrollView(
            child: Text(public['bio'] as String? ?? ''),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                final confirmed = await confirmDestructiveAction(
                  this.context,
                  title: 'Block this listener?',
                  message: 'Blocking removes friendship and shared access immediately.',
                  confirmLabel: 'Block',
                );
                if (confirmed) await _relationshipAction(() => api.block(id));
              },
              child: const Text('Block'),
            ),
          ],
        ),
      );
    } on Object catch (value) {
      if (mounted) setState(() => error = _message(value));
    }
  }

  Future<void> _removePreference(String kind, String value) async {
    try {
      await api.removePreference(kind, value);
      await _load();
    } on Object catch (caught) {
      if (mounted) setState(() => error = _message(caught));
    }
  }

  Future<void> _searchUsers() async {
    final query = TextEditingController();
    List<Object?> results = <Object?>[];
    String? searchError;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Search users'),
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
                ...results.map((item) {
                  final row = item as Map<String, Object?>;
                  final public =
                      row['public'] as Map<String, Object?>? ??
                      <String, Object?>{};
                  return ListTile(
                    title: Text(
                      public['displayName'] as String? ?? 'Music listener',
                    ),
                    subtitle: Text(public['bio'] as String? ?? ''),
                    trailing: IconButton(
                      tooltip: 'Send friend request',
                      icon: const Icon(Icons.person_add_outlined),
                      onPressed: () async {
                        try {
                          await api.requestFriend(row['id'] as String);
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          await _load();
                        } on Object catch (value) {
                          setDialogState(() => searchError = _message(value));
                        }
                      },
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
                  setDialogState(() {
                    results = found;
                    searchError = null;
                  });
                } on Object catch (value) {
                  setDialogState(() => searchError = _message(value));
                }
              },
              child: const Text('Search'),
            ),
          ],
        ),
      ),
    );
    query.dispose();
  }

  String _message(Object value) =>
      value is ApiFailure ? value.message : safeFailureMessage(value);
}
