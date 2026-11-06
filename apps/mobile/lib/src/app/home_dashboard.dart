import 'package:flutter/material.dart';

class HomeDashboard extends StatefulWidget {
  const HomeDashboard({
    required this.playbackControls,
    this.loadMissingProfileFields,
    this.onCompleteProfile,
    this.isActive,
    super.key,
  });

  final Widget playbackControls;
  final Future<List<String>> Function()? loadMissingProfileFields;
  final VoidCallback? onCompleteProfile;
  final bool Function()? isActive;

  @override
  State<HomeDashboard> createState() => HomeDashboardState();
}

class HomeDashboardState extends State<HomeDashboard> {
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _profileReminder;

  @override
  void initState() {
    super.initState();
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

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    key: const Key('home-dashboard'),
    child: widget.playbackControls,
  );
}
