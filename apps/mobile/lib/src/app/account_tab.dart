import 'package:flutter/material.dart';

import '../auth/application/auth_controller.dart';
import '../auth/presentation/auth_screens.dart';
import '../config/app_flags.dart';
import '../social/social_api.dart';
import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';
import 'authenticated_scaffold.dart';
import 'authenticated_services.dart';
import 'instant_material_page_route.dart';

class AccountTab extends StatefulWidget {
  const AccountTab({
    required this.auth,
    required this.services,
    required this.navigator,
    this.socialApi,
    this.title = 'Profile',
    this.embedded = false,
    super.key,
  });

  final AuthController auth;
  final AuthenticatedServices services;
  final MusicRoomSectionNavigator navigator;
  final SocialClient? socialApi;
  final String title;
  final bool embedded;

  @override
  State<AccountTab> createState() => AccountTabState();
}

class AccountTabState extends State<AccountTab> {
  static const _kinds = ['artists', 'genres', 'tracks'];
  final _displayName = TextEditingController();
  final _bio = TextEditingController();
  final _friendsNote = TextEditingController();
  final _privateNote = TextEditingController();
  final _preferenceInput = TextEditingController();
  final _preferenceFocus = FocusNode();
  final _preferencesKey = GlobalKey();
  final Map<String, String> _originalFields = {};
  final Map<String, Set<String>> _originalPreferences = {};
  final Map<String, Set<String>> _draftPreferences = {};
  String _kind = 'artists';
  String? _error;
  bool _loading = true;
  bool _hasLoaded = false;
  bool _saving = false;
  bool _focusPreferencesAfterLoad = false;

  SocialClient get _api => widget.socialApi ?? widget.services.social;

  @override
  void initState() {
    super.initState();
    for (final controller in [_displayName, _bio, _friendsNote, _privateNote]) {
      controller.addListener(_onFieldChanged);
    }
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _displayName,
      _bio,
      _friendsNote,
      _privateNote,
      _preferenceInput,
    ]) {
      controller.dispose();
    }
    _preferenceFocus.dispose();
    super.dispose();
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final values = await Future.wait<Object>([
        _api.myProfile(),
        _api.preferences(),
      ]);
      if (!mounted) return;
      final profile = values[0] as Map<String, Object?>;
      final public = profile['public'] as Map<String, Object?>? ?? {};
      final friends = profile['friends'] as Map<String, Object?>? ?? {};
      final private = profile['private'] as Map<String, Object?>? ?? {};
      final preferences = values[1] as Map<String, Object?>;
      _displayName.text = public['displayName'] as String? ?? '';
      _bio.text = public['bio'] as String? ?? '';
      _friendsNote.text = friends['note'] as String? ?? '';
      _privateNote.text = private['note'] as String? ?? '';
      _originalFields
        ..clear()
        ..addAll(_fields);
      for (final kind in _kinds) {
        final values = (preferences[kind] as List<Object?>? ?? [])
            .whereType<String>()
            .toSet();
        _originalPreferences[kind] = {...values};
        _draftPreferences[kind] = {...values};
      }
      setState(() {
        _loading = false;
        _hasLoaded = true;
        _error = null;
      });
      if (_focusPreferencesAfterLoad) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _scrollToPreferences(),
        );
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = safeFailureMessage(error);
        });
      }
    }
  }

  Map<String, String> get _fields => {
    'publicDisplayName': _displayName.text.trim(),
    'publicBio': _bio.text.trim(),
    'friendsNote': _friendsNote.text.trim(),
    'privateNote': _privateNote.text.trim(),
  };

  bool get _dirty {
    if (_fields.entries.any(
      (entry) => _originalFields[entry.key] != entry.value,
    )) {
      return true;
    }
    for (final kind in _kinds) {
      final original = _originalPreferences[kind] ?? {};
      final draft = _draftPreferences[kind] ?? {};
      if (original.length != draft.length || !original.containsAll(draft)) {
        return true;
      }
    }
    return false;
  }

  void _addPreference() {
    final value = _preferenceInput.text.trim();
    if (value.isEmpty || value.length > 160) return;
    setState(() => _draftPreferences[_kind]!.add(value));
    _preferenceInput.clear();
    _preferenceFocus.requestFocus();
  }

  void openPreferences() {
    _focusPreferencesAfterLoad = true;
    if (_hasLoaded) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToPreferences(),
      );
    }
  }

  void _scrollToPreferences() {
    final context = _preferencesKey.currentContext;
    if (context == null) return;
    Scrollable.ensureVisible(
      context,
      duration: const Duration(milliseconds: 280),
    );
    _preferenceFocus.requestFocus();
    _focusPreferencesAfterLoad = false;
  }

  Future<void> _save() async {
    if (_saving || !_dirty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final changes = Map<String, String>.fromEntries(
        _fields.entries.where(
          (entry) => _originalFields[entry.key] != entry.value,
        ),
      );
      if (changes.isNotEmpty) {
        await _api.updateProfile(changes);
        _originalFields.addAll(changes);
      }
      for (final kind in _kinds) {
        final original = _originalPreferences[kind]!;
        final draft = _draftPreferences[kind]!;
        for (final value in original.difference(draft).toList()) {
          await _api.removePreference(
            kind.substring(0, kind.length - 1),
            value,
          );
          original.remove(value);
        }
        for (final value in draft.difference(original).toList()) {
          await _api.addPreference(kind.substring(0, kind.length - 1), value);
          original.add(value);
        }
      }
      if (mounted) setState(() => _error = null);
    } on Object catch (error) {
      if (mounted) setState(() => _error = safeFailureMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.user!;
    final body = Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const CircleAvatar(
                      radius: 38,
                      backgroundColor: AppColors.avatar,
                      child: Icon(
                        Icons.person_outline_rounded,
                        size: 38,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _displayName.text.isEmpty
                                ? user.email.split('@').first
                                : _displayName.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          Text(
                            user.email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppColors.textMuted),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                user.emailVerified
                                    ? Icons.verified_rounded
                                    : Icons.info_outline_rounded,
                                color: AppColors.accent,
                                size: 17,
                              ),
                              const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                user.emailVerified
                                    ? 'Email verified'
                                    : 'Verification needed',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  AppErrorState(
                    message: _error!,
                    onRetry: _loading ? null : _load,
                  ),
                ],
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_hasLoaded) ...[
                  const _ProfileSectionLabel('PUBLIC INFO'),
                  _ProfileField(
                    key: const Key('profile-display-name'),
                    controller: _displayName,
                    label: 'Display name',
                    maxLength: 80,
                  ),
                  const SizedBox(height: 10),
                  _ProfileField(
                    key: const Key('profile-bio'),
                    controller: _bio,
                    label: 'Bio',
                    maxLength: 500,
                    maxLines: 3,
                  ),
                  const SizedBox(height: 24),
                  _ProfileField(
                    key: const Key('profile-friends-note'),
                    controller: _friendsNote,
                    label: 'Friends note',
                    maxLength: 500,
                    maxLines: 2,
                  ),
                  const SizedBox(height: 24),
                  _ProfileField(
                    key: const Key('profile-private-note'),
                    controller: _privateNote,
                    label: 'Private note',
                    maxLength: 500,
                    maxLines: 2,
                  ),
                  const _ProfileSectionLabel('MUSIC PREFERENCES'),
                  _preferencesEditor(),
                  const _ProfileSectionLabel('LINKED ACCOUNTS'),
                  _accountRow(
                    icon: Icons.account_circle_outlined,
                    title: 'Google',
                    subtitle: user.googleLinked ? 'Linked' : 'Not linked',
                    action: user.hasPassword
                        ? TextButton(
                            onPressed: widget.auth.busy
                                ? null
                                : () => _confirmGoogleChange(
                                    context,
                                    user.googleLinked,
                                  ),
                            child: Text(user.googleLinked ? 'Unlink' : 'Link'),
                          )
                        : null,
                  ),
                  if (AppFlags.showDevTools) ...[
                    const SizedBox(height: 10),
                    _accountRow(
                      icon: Icons.dns_outlined,
                      title: 'Backend settings',
                      subtitle: widget.auth.baseUrl.toString(),
                      onTap: () => Navigator.of(context).push(
                        InstantMaterialPageRoute<void>(
                          settings: const RouteSettings(
                            name: 'backend_settings',
                          ),
                          builder: (_) => BackendSettingsScreen(
                            navigator: widget.navigator,
                            embedded: widget.embedded,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        if (_hasLoaded)
          Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            decoration: const BoxDecoration(
              color: AppColors.background,
              border: Border(top: BorderSide(color: AppColors.divider)),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('profile-save'),
                  onPressed: _dirty && !_saving ? _save : null,
                  child: Text(_saving ? 'Saving…' : 'Save changes'),
                ),
              ),
            ),
          ),
      ],
    );
    return MusicRoomSectionScaffold(
      title: widget.title,
      auth: widget.auth,
      section: MusicRoomSection.profile,
      navigator: widget.navigator,
      embedded: widget.embedded,
      body: body,
    );
  }

  Widget _preferencesEditor() => Container(
    key: _preferencesKey,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.card),
      border: Border.all(color: AppColors.divider),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Add artists, genres, and tracks you love.',
          style: TextStyle(color: AppColors.textMuted),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final kind in _kinds)
              ChoiceChip(
                label: Text(kind[0].toUpperCase() + kind.substring(1)),
                selected: _kind == kind,
                onSelected: (_) => setState(() => _kind = kind),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('profile-preference-input'),
                controller: _preferenceInput,
                focusNode: _preferenceFocus,
                maxLength: 160,
                onSubmitted: (_) => _addPreference(),
                decoration: InputDecoration(
                  hintText: 'Add ${_kind.substring(0, _kind.length - 1)}',
                  counterText: '',
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              key: const Key('profile-add-preference'),
              tooltip: 'Add preference',
              onPressed: _addPreference,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        for (final kind in _kinds)
          if (_draftPreferences[kind]!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              kind[0].toUpperCase() + kind.substring(1),
              style: const TextStyle(
                color: AppColors.textMuted,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final value in _draftPreferences[kind]!.toList()..sort())
                  InputChip(
                    label: Text(value),
                    onDeleted: () =>
                        setState(() => _draftPreferences[kind]!.remove(value)),
                  ),
              ],
            ),
          ],
      ],
    ),
  );

  Widget _accountRow({
    Key? key,
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? action,
    VoidCallback? onTap,
  }) => Material(
    key: key,
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(AppRadii.card),
    child: ListTile(
      leading: Icon(icon, color: AppColors.textMuted),
      title: Text(title),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing:
          action ?? (onTap == null ? null : const Icon(Icons.chevron_right)),
      onTap: onTap,
    ),
  );

  Future<void> _confirmGoogleChange(BuildContext context, bool unlink) async {
    final password = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(unlink ? 'Unlink Google' : 'Link Google'),
        content: TextField(
          controller: password,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Confirm current password',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(unlink ? 'Unlink' : 'Continue'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      if (unlink) {
        await widget.auth.unlinkGoogle(password.text);
      } else {
        await widget.auth.linkGoogle(password.text);
      }
    }
    password.dispose();
  }
}

class _ProfileSectionLabel extends StatelessWidget {
  const _ProfileSectionLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 24, 0, 10),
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

class _ProfileField extends StatelessWidget {
  const _ProfileField({
    required this.controller,
    required this.label,
    required this.maxLength,
    this.maxLines = 1,
    super.key,
  });
  final TextEditingController controller;
  final String label;
  final int maxLength;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: controller,
      maxLength: maxLength,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: maxLines == 1 ? label : null,
        counterText: '',
        filled: true,
        fillColor: AppColors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          borderSide: BorderSide.none,
        ),
      ),
    );
    if (maxLines == 1) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            label.toUpperCase(),
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
        ),
        field,
      ],
    );
  }
}
