import 'package:flutter/material.dart';

import '../../app/authenticated_scaffold.dart';
import '../../ui/music_room_ui.dart';
import '../application/auth_controller.dart';
import '../data/session_api.dart';

class SessionsScreen extends StatefulWidget {
  const SessionsScreen({
    required this.api,
    required this.logoutCurrent,
    this.auth,
    this.navigator,
    this.embedded = false,
    super.key,
  });

  final SessionsClient api;
  final Future<void> Function() logoutCurrent;
  final AuthController? auth;
  final MusicRoomSectionNavigator? navigator;
  final bool embedded;

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  List<UserSession> _sessions = const [];
  bool _loading = true;
  bool _mutating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final sessions = await widget.api.list();
      if (!mounted) return;
      setState(() {
        _sessions = sessions;
        _error = null;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _error = 'Sessions could not be loaded.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _scaffold(Widget body) {
    if (widget.embedded) return body;
    final auth = widget.auth;
    final navigator = widget.navigator;
    if (auth == null || navigator == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Sessions & devices')),
        body: body,
      );
    }
    return MusicRoomSectionScaffold(
      title: 'Sessions & devices',
      auth: auth,
      section: MusicRoomSection.settings,
      navigator: navigator,
      embedded: widget.embedded,
      body: body,
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeOthers = _sessions.where(
      (session) =>
          !session.current && session.status == UserSessionStatus.active,
    );
    return _scaffold(
      RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Review devices signed in to your account and revoke access you no longer recognize.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            if (_loading)
              const AppLoadingState(label: 'Loading sessions and devices…'),
            if (_error != null)
              AppErrorState(
                key: const Key('sessions-error'),
                message: _error!,
                onRetry: _load,
              ),
            if (!_loading && _error == null && _sessions.isEmpty)
              const AppEmptyState(
                icon: Icons.devices_outlined,
                title: 'No sessions found',
                message: 'Pull to refresh your account sessions.',
              ),
            for (final session in _sessions) _sessionCard(context, session),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              key: const Key('revoke-other-sessions'),
              onPressed: _mutating || activeOthers.isEmpty
                  ? null
                  : _confirmRevokeOthers,
              icon: const Icon(Icons.phonelink_erase_outlined),
              label: const Text('Sign out everywhere else'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sessionCard(BuildContext context, UserSession session) {
    final status = switch (session.status) {
      UserSessionStatus.active => 'Active',
      UserSessionStatus.revoked => 'Revoked',
      UserSessionStatus.expired => 'Expired',
    };
    return Card(
      key: Key('session-${session.id}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.devices_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    session.device,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (session.current)
                  const Chip(
                    key: Key('current-session-label'),
                    label: Text('This device'),
                  )
                else
                  Chip(label: Text(status)),
              ],
            ),
            const SizedBox(height: 8),
            Text('${session.platform} · App ${session.appVersion}'),
            Text('Last active ${_format(session.lastUsedAt)}'),
            Text('Created ${_format(session.createdAt)}'),
            Text('Expires ${_format(session.expiresAt)}'),
            if (session.revokedAt != null)
              Text('Revoked ${_format(session.revokedAt!)}'),
            if (session.current)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('logout-current-session'),
                  onPressed: _mutating ? null : widget.logoutCurrent,
                  child: const Text('Sign out this device'),
                ),
              )
            else if (session.status == UserSessionStatus.active)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: Key('revoke-session-${session.id}'),
                  onPressed: _mutating ? null : () => _confirmRevoke(session),
                  child: const Text('Sign out'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRevoke(UserSession session) async {
    final confirmed = await _confirm(
      title: 'Sign out this device?',
      message: '${session.device} will need to sign in again.',
      confirmKey: const Key('confirm-revoke-session'),
    );
    if (confirmed) await _mutate(() => widget.api.revoke(session.id));
  }

  Future<void> _confirmRevokeOthers() async {
    final confirmed = await _confirm(
      title: 'Sign out everywhere else?',
      message: 'This device will stay signed in. Every other active session will be revoked.',
      confirmKey: const Key('confirm-revoke-other-sessions'),
    );
    if (confirmed) await _mutate(widget.api.revokeOthers);
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required Key confirmKey,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: confirmKey,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Sign out'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _mutate(Future<Object?> Function() action) async {
    setState(() {
      _mutating = true;
      _error = null;
    });
    try {
      await action();
      await _load();
    } on Object {
      if (mounted) setState(() => _error = 'The session could not be revoked.');
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  String _format(DateTime value) {
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }
}
