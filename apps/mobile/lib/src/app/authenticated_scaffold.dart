import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../auth/application/auth_controller.dart';
import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';
import 'music_room_bottom_bar.dart';

enum MusicRoomSection { profile, friends, subscription, settings }

abstract interface class MusicRoomSectionNavigator {
  void openSection(MusicRoomSection section);

  void openTab(int index);
}

class MusicRoomAvatarButton extends StatelessWidget {
  const MusicRoomAvatarButton({
    required this.onPressed,
    this.buttonKey = const Key('profile-avatar'),
    super.key,
  });

  final VoidCallback onPressed;
  final Key buttonKey;

  @override
  Widget build(BuildContext context) => IconButton(
    key: buttonKey,
    tooltip: 'Open profile',
    style: IconButton.styleFrom(
      overlayColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
    ),
    onPressed: onPressed,
    icon: const CircleAvatar(
      radius: 18,
      backgroundColor: AppColors.accent,
      child: Icon(Icons.person, size: 20, color: AppColors.onAccent),
    ),
  );
}

class MusicRoomSectionScaffold extends StatefulWidget {
  const MusicRoomSectionScaffold({
    required this.title,
    required this.body,
    required this.auth,
    required this.section,
    required this.navigator,
    this.actions = const [],
    this.showBackButton = true,
    this.embedded = false,
    super.key,
  });

  final String title;
  final Widget body;
  final AuthController auth;
  final MusicRoomSection section;
  final MusicRoomSectionNavigator navigator;
  final List<Widget> actions;
  final bool showBackButton;
  final bool embedded;

  @override
  State<MusicRoomSectionScaffold> createState() =>
      _MusicRoomSectionScaffoldState();
}

class _MusicRoomSectionScaffoldState extends State<MusicRoomSectionScaffold> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  void _openDrawer() => _scaffoldKey.currentState?.openDrawer();

  void _selectSection(MusicRoomSection section) {
    _scaffoldKey.currentState?.closeDrawer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.navigator.openSection(section);
    });
  }

  void _logout() {
    _scaffoldKey.currentState?.closeDrawer();
    widget.auth.logout();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return widget.body;
    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.showBackButton && Navigator.of(context).canPop()
            ? const BackButton()
            : null,
        title: Text(widget.title),
        actions: [
          ...widget.actions,
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: MusicRoomAvatarButton(onPressed: _openDrawer),
          ),
        ],
      ),
      drawer: MusicRoomProfileDrawer(
        auth: widget.auth,
        selected: widget.section,
        onSelect: _selectSection,
        onLogout: _logout,
      ),
      body: widget.body,
      bottomNavigationBar: MusicRoomBottomBar(
        selectedIndex: -1,
        onSelected: widget.navigator.openTab,
      ),
    );
  }
}

class MusicRoomProfileDrawer extends StatelessWidget {
  const MusicRoomProfileDrawer({
    required this.auth,
    required this.selected,
    required this.onSelect,
    required this.onLogout,
    super.key,
  });

  final AuthController auth;
  final MusicRoomSection? selected;
  final ValueChanged<MusicRoomSection> onSelect;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final email = auth.user?.email ?? '';
    return Drawer(
      width: math.min(310.0, MediaQuery.sizeOf(context).width * 0.8),
      backgroundColor: AppColors.surfaceShell,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    radius: 32,
                    backgroundColor: AppColors.avatar,
                    child: Icon(
                      Icons.person,
                      size: 32,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _displayName(email),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: AppColors.textPrimary,
                                fontSize: 20,
                              ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              _DrawerDestination(
                key: const Key('drawer-profile'),
                icon: Icons.person_outline_rounded,
                label: 'Profile',
                selected: selected == MusicRoomSection.profile,
                onTap: () => onSelect(MusicRoomSection.profile),
              ),
              const SizedBox(height: AppSpacing.xs + 2),
              _DrawerDestination(
                key: const Key('drawer-friends'),
                icon: Icons.people_outline_rounded,
                label: 'Friends',
                selected: selected == MusicRoomSection.friends,
                onTap: () => onSelect(MusicRoomSection.friends),
              ),
              const SizedBox(height: AppSpacing.xs + 2),
              _DrawerDestination(
                key: const Key('drawer-subscription'),
                icon: Icons.workspace_premium_outlined,
                label: 'Subscription',
                selected: selected == MusicRoomSection.subscription,
                onTap: () => onSelect(MusicRoomSection.subscription),
              ),
              const SizedBox(height: AppSpacing.xs + 2),
              _DrawerDestination(
                key: const Key('drawer-settings'),
                icon: Icons.settings_outlined,
                label: 'Settings',
                selected: selected == MusicRoomSection.settings,
                onTap: () => onSelect(MusicRoomSection.settings),
              ),
              const Spacer(),
              OutlinedButton.icon(
                key: const Key('drawer-logout-button'),
                onPressed: onLogout,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  backgroundColor: AppColors.surface,
                  foregroundColor: AppColors.danger,
                  side: const BorderSide(color: AppColors.divider),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadii.control),
                  ),
                ),
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Log out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DrawerDestination extends StatelessWidget {
  const _DrawerDestination({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.control),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: selected ? AppColors.surfaceHighlight : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 22,
                color: selected ? AppColors.accent : AppColors.textMuted,
              ),
              const SizedBox(width: AppSpacing.md),
              Text(
                label,
                style: TextStyle(
                  color: selected ? AppColors.accent : AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

String _displayName(String email) {
  final local = email
      .split('@')
      .first
      .replaceAll(RegExp(r'[._-]+'), ' ')
      .trim();
  if (local.isEmpty) return 'Music Room listener';
  return local
      .split(' ')
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}
