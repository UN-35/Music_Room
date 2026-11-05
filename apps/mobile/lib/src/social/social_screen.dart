import 'package:flutter/material.dart';

import '../app/authenticated_scaffold.dart';
import '../auth/application/auth_controller.dart';
import '../auth/domain/auth_models.dart';
import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';
import 'social_api.dart';

class CommunityScreen extends StatefulWidget {
  const CommunityScreen({
    required this.api,
    this.title = 'Profiles and preferences',
    this.auth,
    this.navigator,
    this.embedded = false,
    super.key,
  });

  final SocialClient api;
  final String title;
  final AuthController? auth;
  final MusicRoomSectionNavigator? navigator;
  final bool embedded;

  @override
  State<CommunityScreen> createState() => CommunityScreenState();
}

class CommunityScreenState extends State<CommunityScreen> {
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
        api.friends(),
        api.incomingRequests(),
        api.outgoingRequests(),
        api.blockedUsers(),
        api.discovery(),
      ]);
      if (!mounted) return;
      setState(() {
        friends = values[0];
        incoming = values[1];
        outgoing = values[2];
        blocked = values[3];
        discovery = values[4];
        error = null;
      });
    } on Object catch (value) {
      if (mounted) setState(() => error = _message(value));
    }
  }

  @override
  Widget build(BuildContext context) {
    final search = IconButton(
      key: const Key('user-search'),
      tooltip: 'Search users',
      icon: const Icon(Icons.search),
      onPressed: _searchUsers,
    );
    final body = RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (error != null) AppErrorState(message: error!, onRetry: _load),
          const _FriendsSectionLabel('REQUESTS'),
          if (incoming.isEmpty && error == null)
            const Text(
              'No new requests',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ...incoming.map((item) => _relationshipTile(item, 'incoming')),
          const _FriendsSectionLabel('YOUR FRIENDS'),
          if (friends.isEmpty && error == null)
            const AppEmptyState(
              icon: Icons.people_outline,
              title: 'No accepted friends yet',
              message: 'Find another listener and send a friend request.',
            ),
          ...friends.map((item) => _relationshipTile(item, 'friend')),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            key: const Key('friends-add'),
            onPressed: _searchUsers,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Add a friend'),
          ),
          if (outgoing.isNotEmpty) const _FriendsSectionLabel('SENT REQUESTS'),
          ...outgoing.map((item) => _relationshipTile(item, 'outgoing')),
          if (discovery.isNotEmpty)
            const _FriendsSectionLabel('LISTENERS YOU MAY LIKE'),
          ...discovery.map((item) {
            final row = item as Map<String, Object?>;
            final public = row['public'] as Map<String, Object?>? ?? {};
            final name = public['displayName'] as String? ?? 'Music listener';
            return _PersonCard(
              name: name,
              subtitle: '${row['sharedCount'] ?? 0} shared preferences',
              trailing: IconButton(
                tooltip: 'Send friend request',
                icon: const Icon(Icons.person_add_outlined),
                onPressed: row['id'] is String
                    ? () => _relationshipAction(
                        () => api.requestFriend(row['id'] as String),
                      )
                    : null,
              ),
            );
          }),
          if (blocked.isNotEmpty) const _FriendsSectionLabel('BLOCKED'),
          ...blocked.map((item) => _blockedTile(item)),
        ],
      ),
    );
    if (widget.embedded) return body;
    final auth = widget.auth;
    final navigator = widget.navigator;
    if (auth == null || navigator == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title), actions: [search]),
        body: body,
      );
    }
    return MusicRoomSectionScaffold(
      title: widget.title,
      auth: auth,
      section: MusicRoomSection.friends,
      navigator: navigator,
      actions: [search],
      body: body,
    );
  }

  Widget _relationshipTile(Object? item, String state) {
    final row = item as Map<String, Object?>;
    final user = row['user'] as Map<String, Object?>? ?? <String, Object?>{};
    final public =
        user['public'] as Map<String, Object?>? ?? <String, Object?>{};
    final id = row['otherUserId'] as String?;
    final name = public['displayName'] as String? ?? 'Music listener';
    return _PersonCard(
      name: name,
      subtitle: switch (state) {
        'incoming' => 'Wants to be your friend',
        'outgoing' => 'Request sent',
        _ => 'Can see your friends-only info',
      },
      onTap: id == null ? null : () => _viewProfile(id),
      trailing: state == 'incoming'
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: id == null
                      ? null
                      : () => _relationshipAction(() => api.acceptFriend(id)),
                  child: const Text('Accept'),
                ),
                IconButton(
                  tooltip: 'Reject friend request',
                  onPressed: id == null
                      ? null
                      : () => _relationshipAction(() => api.rejectFriend(id)),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            )
          : IconButton(
              tooltip: state == 'outgoing' ? 'Cancel request' : 'Remove friend',
              icon: Icon(
                state == 'outgoing'
                    ? Icons.close
                    : Icons.person_remove_outlined,
              ),
              onPressed: id == null
                  ? null
                  : () => _relationshipAction(
                      state == 'outgoing'
                          ? () => api.cancelFriend(id)
                          : () => api.removeFriend(id),
                    ),
            ),
    );
  }

  Widget _blockedTile(Object? item) {
    final row = item as Map<String, Object?>;
    final public =
        row['public'] as Map<String, Object?>? ?? <String, Object?>{};
    final id = row['id'] as String?;
    return _PersonCard(
      name: public['displayName'] as String? ?? 'Music listener',
      subtitle: 'Blocked',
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

  Future<void> openSearch() => _searchUsers();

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

class _FriendsSectionLabel extends StatelessWidget {
  const _FriendsSectionLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 22, 0, 12),
    child: Text(
      label,
      style: const TextStyle(
        color: AppColors.textMuted,
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.4,
      ),
    ),
  );
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.name,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });
  final String name;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.card),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.card),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 23,
                backgroundColor: AppColors.accent,
                child: Text(
                  name.isEmpty ? '?' : name[0].toUpperCase(),
                  style: const TextStyle(
                    color: AppColors.onAccent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    ),
  );
}
