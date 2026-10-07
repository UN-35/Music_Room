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

  testWidgets('verified login shows the authenticated account and logs out', (
    tester,
  ) async {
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

    expect(find.text('listener@example.com'), findsOneWidget);
    expect(storage.session?.refreshToken, testTokens.refreshToken);
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logout-button')));
    await tester.pumpAndSettle();
    expect(find.text('Listen together'), findsOneWidget);
    expect(api.logoutCount, 1);
    expect(storage.session, isNull);
  });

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
