import 'package:flutter/material.dart';

import '../app/instant_material_page_route.dart';
import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';
import 'social_api.dart';

Future<void> openListenerProfile(
  BuildContext context,
  SocialClient api,
  String userId,
) => Navigator.of(context, rootNavigator: true).push(
  InstantMaterialPageRoute<void>(
    settings: const RouteSettings(name: 'listener_profile'),
    builder: (_) => ListenerProfileScreen(api: api, userId: userId),
  ),
);

class ListenerProfileScreen extends StatefulWidget {
  const ListenerProfileScreen({
    required this.api,
    required this.userId,
    super.key,
  });
  final SocialClient api;
  final String userId;

  @override
  State<ListenerProfileScreen> createState() => _ListenerProfileScreenState();
}

class _ListenerProfileScreenState extends State<ListenerProfileScreen> {
  Map<String, Object?>? _profile;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await widget.api.profile(widget.userId);
      if (mounted) setState(() => _profile = profile);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'This profile is unavailable. It may no longer be shared with you.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final public = _profile?['public'] as Map? ?? {};
    final rawName = (public['displayName'] as String? ?? '').trim();
    final name = rawName.isEmpty ? 'Listener' : rawName;
    final bio = (public['bio'] as String? ?? '').trim();
    final friendsNote =
        ((_profile?['friends'] as Map?)?['note'] as String? ?? '').trim();
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_loading)
                const MusicRoomSkeleton()
              else if (_error != null)
                AppErrorState(message: _error!, onRetry: _load)
              else ...[
                Center(
                  child: CircleAvatar(
                    radius: 40,
                    backgroundColor: AppColors.surfaceHighlight,
                    child: Text(
                      name.substring(0, 1).toUpperCase(),
                      style: TextStyle(fontSize: 32, color: AppColors.accent),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 24),
                Text(
                  'ABOUT',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  bio.isEmpty ? 'This listener hasn’t added a bio yet.' : bio,
                ),
                if (friendsNote.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Text(
                    'SHARED WITH FRIENDS',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(friendsNote),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
