import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/app.dart';
import 'package:music_room/src/auth/application/auth_controller.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';

import 'support/auth_fakes.dart';

Future<AuthController> readyController({
  FakeAuthApi? api,
  MemorySessionStorage? storage,
}) async {
  final controller = AuthController(
    api ?? FakeAuthApi(),
    storage ?? MemorySessionStorage(),
    FakeGoogleIdentityGateway(),
  );
  await controller.restore();
  return controller;
}

void main() {
  testWidgets('welcome and login visual baseline', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = await readyController();
    await tester.pumpWidget(MusicRoomApp(authController: controller));
    await tester.tap(find.byKey(const Key('login-button')));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/welcome_login.png'),
    );
  });

  testWidgets('authenticated Home visual baseline', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = await readyController();
    await controller.login('listener@example.com', 'safe-password');
    await tester.pumpWidget(MusicRoomApp(authController: controller));
    await tester.pump();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home.png'),
    );
  });

  testWidgets('losing the session closes pushed screens and shows sign-in', (
    tester,
  ) async {
    final controller = await readyController();
    await controller.login('listener@example.com', 'safe-password');
    await tester.pumpWidget(MusicRoomApp(authController: controller));
    await tester.pump();

    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('feature screen')),
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('feature screen'), findsOneWidget);

    // A server-side revocation reaches the app through the realtime/transport path.
    await controller.invalidateFromTransport();
    await tester.pumpAndSettle();

    expect(find.text('feature screen'), findsNothing);
    expect(find.byKey(const Key('login-button')), findsOneWidget);
  });

  testWidgets('registration enters the verification-required state', (
    tester,
  ) async {
    final api = FakeAuthApi();
    final controller = await readyController(api: api);
    await tester.pumpWidget(MusicRoomApp(authController: controller));

    await tester.tap(find.byKey(const Key('register-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('email-field')),
      'new@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('password-field')),
      'correct-horse-battery-staple',
    );
    await tester.tap(find.byKey(const Key('register-submit')));
    await tester.pumpAndSettle();

    expect(api.registeredEmail, 'new@example.com');
    expect(find.text('Verify your email'), findsOneWidget);
    expect(find.byKey(const Key('resend-verification')), findsOneWidget);
  });

  testWidgets(
    'verified login shows Home, preserves account access, and logs out',
    (tester) async {
      final api = FakeAuthApi();
      final storage = MemorySessionStorage();
      final controller = await readyController(api: api, storage: storage);
      await tester.pumpWidget(MusicRoomApp(authController: controller));

      await tester.tap(find.byKey(const Key('login-button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('email-field')),
        'listener@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('password-field')),
        'correct-horse-battery-staple',
      );
      await tester.tap(find.byKey(const Key('login-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home-track-vote')), findsOneWidget);
      expect(find.byKey(const Key('home-playlists')), findsOneWidget);
      expect(find.byKey(const Key('home-control')), findsOneWidget);
      expect(storage.session?.refreshToken, testTokens.refreshToken);
      await tester.tap(find.text('Account'));
      await tester.pump();
      expect(find.text('listener@example.com'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('logout-button')));
      await tester.pumpAndSettle();
      expect(find.text('Listen together'), findsOneWidget);
      expect(api.logoutCount, 1);
      expect(storage.session, isNull);
    },
  );

  testWidgets('unverified login routes to resend and verification UI', (
    tester,
  ) async {
    final api = FakeAuthApi()
      ..loginFailure = const ApiFailure(
        code: 'EMAIL_VERIFICATION_REQUIRED',
        message: 'Verify your email before signing in.',
        statusCode: 403,
      );
    final controller = await readyController(api: api);
    await tester.pumpWidget(MusicRoomApp(authController: controller));

    await tester.tap(find.byKey(const Key('login-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('email-field')),
      'pending@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('password-field')),
      'correct-horse-battery-staple',
    );
    await tester.tap(find.byKey(const Key('login-submit')));
    await tester.pumpAndSettle();

    expect(find.text('Verify your email'), findsOneWidget);
    expect(find.text('pending@example.com'), findsOneWidget);
  });

  testWidgets('forgot-password flow reveals evaluator reset completion', (
    tester,
  ) async {
    final api = FakeAuthApi();
    final controller = await readyController(api: api);
    await tester.pumpWidget(MusicRoomApp(authController: controller));

    await tester.tap(find.byKey(const Key('login-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('email-field')),
      'listener@example.com',
    );
    await tester.tap(find.byKey(const Key('request-reset')));
    await tester.pumpAndSettle();

    expect(api.resetEmail, 'listener@example.com');
    expect(find.byKey(const Key('reset-token')), findsOneWidget);
    expect(find.byKey(const Key('complete-reset')), findsOneWidget);
  });
}
