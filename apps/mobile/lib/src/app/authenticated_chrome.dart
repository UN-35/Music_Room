import 'package:flutter/material.dart';

import '../auth/application/auth_controller.dart';
import '../ui/app_colors.dart';
import '../ui/music_room_ui.dart';
import 'authenticated_scaffold.dart';

class MusicRoomSubscriptionScreen extends StatelessWidget {
  const MusicRoomSubscriptionScreen({
    required this.auth,
    required this.navigator,
    this.embedded = false,
    super.key,
  });

  final AuthController auth;
  final MusicRoomSectionNavigator navigator;
  final bool embedded;

  @override
  Widget build(BuildContext context) => MusicRoomSectionScaffold(
    title: 'Subscription',
    auth: auth,
    section: MusicRoomSection.subscription,
    navigator: navigator,
    embedded: embedded,
    body: AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Free plan',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  const Text('You are using the free Music Room plan.'),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Paid plans are not available in this build.',
            style: TextStyle(color: AppColors.textMuted),
          ),
        ],
      ),
    ),
  );
}
