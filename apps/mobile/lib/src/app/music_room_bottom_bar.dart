import 'package:flutter/material.dart';

import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';

class MusicRoomBottomBar extends StatelessWidget {
  const MusicRoomBottomBar({
    required this.selectedIndex,
    required this.onSelected,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _destinations =
      <({String id, String label, IconData icon, IconData selectedIcon})>[
        (
          id: 'home',
          label: 'Home',
          icon: Icons.home_outlined,
          selectedIcon: Icons.home,
        ),
        (
          id: 'events',
          label: 'Events',
          icon: Icons.calendar_today_outlined,
          selectedIcon: Icons.calendar_today,
        ),
        (
          id: 'playlists',
          label: 'Playlists',
          icon: Icons.queue_music_outlined,
          selectedIcon: Icons.queue_music,
        ),
        (
          id: 'devices',
          label: 'Devices',
          icon: Icons.speaker_outlined,
          selectedIcon: Icons.speaker,
        ),
      ];

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.surfaceShell,
      border: Border(top: BorderSide(color: AppColors.divider)),
    ),
    child: SafeArea(
      top: false,
      child: SizedBox(
        height: 72,
        child: Row(
          children: [
            for (var index = 0; index < _destinations.length; index++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                    vertical: AppSpacing.sm,
                  ),
                  child: _BottomDestination(
                    id: _destinations[index].id,
                    label: _destinations[index].label,
                    icon: _destinations[index].icon,
                    selectedIcon: _destinations[index].selectedIcon,
                    selected: index == selectedIndex,
                    onTap: () => onSelected(index),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _BottomDestination extends StatelessWidget {
  const _BottomDestination({
    required this.id,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  final String id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        key: Key('nav-$id'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.control),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? selectedIcon : icon,
                size: 22,
                color: selected ? AppColors.accent : AppColors.textMuted,
              ),
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      color: selected ? AppColors.accent : AppColors.textMuted,
                      fontSize: 11,
                      height: 1.1,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
