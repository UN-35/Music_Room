import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/ui/music_room_ui.dart';

void main() {
  testWidgets('common remote states remain visually consistent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: MusicRoomTheme.light(),
        home: Scaffold(
          body: AppPage(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppSectionHeader(
                  'Music Room states',
                  subtitle: 'Deterministic widget/golden foundation',
                ),
                const AppEmptyState(
                  icon: Icons.queue_music_outlined,
                  title: 'Nothing here yet',
                  message: 'Create or join something to begin.',
                ),
                AppErrorState(
                  message: 'The backend is unavailable.',
                  onRetry: () {},
                ),
                const SizedBox(height: AppSpacing.sm),
                AppOfflineBanner(onRetry: () {}),
                const SizedBox(height: AppSpacing.sm),
                const RealtimeStatusBanner(
                  state: RealtimeViewState.reconnecting,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/common_remote_states.png'),
    );
  });
}
