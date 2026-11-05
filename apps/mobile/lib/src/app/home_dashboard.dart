import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';

class HomeMetrics {
  const HomeMetrics({
    required this.events,
    required this.playlists,
    required this.friends,
    required this.devices,
  });

  final int events;
  final int playlists;
  final int friends;
  final int devices;

  bool get isEmpty =>
      events == 0 && playlists == 0 && friends == 0 && devices == 0;
}

class HomeDashboard extends StatefulWidget {
  const HomeDashboard({
    required this.loadMetrics,
    required this.onCreateEvent,
    required this.onSetPreferences,
    this.loadMissingProfileFields,
    this.onCompleteProfile,
    this.isActive,
    super.key,
  });

  final Future<HomeMetrics> Function() loadMetrics;
  final VoidCallback onCreateEvent;
  final VoidCallback onSetPreferences;
  final Future<List<String>> Function()? loadMissingProfileFields;
  final VoidCallback? onCompleteProfile;
  final bool Function()? isActive;

  @override
  State<HomeDashboard> createState() => HomeDashboardState();
}

class HomeDashboardState extends State<HomeDashboard> {
  HomeMetrics? _metrics;
  bool _loading = true;
  bool _error = false;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _profileReminder;

  @override
  void initState() {
    super.initState();
    reload();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkProfile());
  }

  Future<void> _checkProfile() async {
    final loadMissing = widget.loadMissingProfileFields;
    if (loadMissing == null) return;
    try {
      final missing = await loadMissing();
      if (!mounted || missing.isEmpty || !(widget.isActive?.call() ?? true)) {
        return;
      }
      _profileReminder = ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const Key('home-profile-reminder'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 12),
          backgroundColor: const Color(0xFFFFF4C2),
          elevation: 4,
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      color: Color(0xFF886600),
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Make your profile yours',
                          style: TextStyle(
                            color: Color(0xFF342A0A),
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Add a few details to help your music room feel like yours.',
                          style: const TextStyle(
                            color: Color(0xFF55491F),
                            fontSize: 12,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 32,
                    height: 32,
                    child: IconButton(
                      tooltip: 'Dismiss profile reminder',
                      padding: EdgeInsets.zero,
                      onPressed: ScaffoldMessenger.of(context)
                          .hideCurrentSnackBar,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 19,
                        color: Color(0xFF55491F),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('home-profile-reminder-action'),
                  onPressed: () {
                    dismissProfileReminder();
                    widget.onCompleteProfile?.call();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF493900),
                    backgroundColor: const Color(0xFFFFE48A),
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Complete profile'),
                ),
              ),
            ],
          ),
        ),
      );
    } on Object {
      // Profile reminders should not interrupt the Home screen if the API fails.
    }
  }

  void dismissProfileReminder() {
    try {
      _profileReminder?.close();
    } on StateError {
      // The snackbar may already have been removed by the messenger.
    } finally {
      _profileReminder = null;
    }
  }

  Future<void> reload() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = false;
      });
    }
    try {
      final metrics = await widget.loadMetrics();
      if (mounted) {
        setState(() {
          _metrics = metrics;
          _loading = false;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _error = true;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final metrics = _metrics;
      return SizedBox.expand(
        key: const Key('home-dashboard'),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            math.min(width * 0.06, 32),
            AppSpacing.lg,
            math.min(width * 0.06, 32),
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your space',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'A quick look at your music room.',
                style: TextStyle(color: AppColors.textMuted),
              ),
              const SizedBox(height: AppSpacing.md),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Could not load your room',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            OutlinedButton.icon(
                              onPressed: reload,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Try again'),
                            ),
                          ],
                        ),
                      )
                    : metrics!.isEmpty
                    ? _EmptyHome(
                        onCreateEvent: widget.onCreateEvent,
                        onSetPreferences: widget.onSetPreferences,
                      )
                    : _MetricGrid(metrics: metrics, width: width),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _EmptyHome extends StatelessWidget {
  const _EmptyHome({
    required this.onCreateEvent,
    required this.onSetPreferences,
  });

  final VoidCallback onCreateEvent;
  final VoidCallback onSetPreferences;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: math.max(1, math.min(constraints.maxWidth - 32, 420)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: AppColors.surfaceRaised,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.divider),
                ),
                child: Icon(
                  Icons.library_music_outlined,
                  size: 38,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Your room starts here',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Create an event to listen together, or add music you love to find your people.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textMuted, height: 1.4),
              ),
              const SizedBox(height: AppSpacing.lg),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('home-create-event'),
                  onPressed: onCreateEvent,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Create event'),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('home-set-preferences'),
                  onPressed: onSetPreferences,
                  icon: const Icon(Icons.tune_rounded),
                  label: const Text('Set music preferences'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.metrics, required this.width});

  final HomeMetrics metrics;
  final double width;

  @override
  Widget build(BuildContext context) {
    final columns = width >= 760 ? 4 : 2;
    final gap = AppSpacing.md;
    final contentWidth = width - math.min(width * 0.12, 64);
    final cardWidth = (contentWidth - gap * (columns - 1)) / columns;
    final items = [
      (Icons.how_to_vote_outlined, 'Available events', metrics.events),
      (Icons.queue_music_outlined, 'My playlists', metrics.playlists),
      (Icons.people_outline_rounded, 'Friends', metrics.friends),
      (Icons.speaker_group_outlined, 'Devices', metrics.devices),
    ];
    return Align(
      alignment: Alignment.topCenter,
      child: Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final item in items)
            SizedBox(
              width: cardWidth,
              child: _MetricCard(icon: item.$1, label: item.$2, value: item.$3),
            ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Container(
    height: 132,
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadii.card),
      border: Border.all(color: AppColors.divider),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: AppColors.accent, size: 24),
        const Spacer(),
        Text(
          '$value',
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            style: TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}
