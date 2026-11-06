import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/app.dart';
import 'package:music_room/src/app/home_dashboard.dart';
import 'package:music_room/src/app/music_room_bottom_bar.dart';
import 'package:music_room/src/auth/application/auth_controller.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';
import 'package:music_room/src/ui/app_colors.dart';
import 'package:music_room/src/ui/music_room_ui.dart';

import 'support/auth_fakes.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {
    'x-installation-id': 'widget-test',
    'x-client-platform': 'test',
    'x-client-device': 'widget',
    'x-client-app-version': '0.1.0+1',
    'x-request-id': '00000000-0000-4000-8000-000000000001',
  };
}

Future<AuthController> readyController({
  FakeAuthApi? api,
  MemorySessionStorage? storage,
  FakeGoogleIdentityGateway? google,
}) async {
  final controller = AuthController(
    api ?? FakeAuthApi(),
    storage ?? MemorySessionStorage(),
    google ?? FakeGoogleIdentityGateway(),
  );
  await controller.restore();
  return controller;
}

void main() {
  for (final configured in [false, true]) {
    testWidgets('Google buttons follow configuration: $configured', (
      tester,
    ) async {
      final controller = await readyController(
        google: FakeGoogleIdentityGateway()..isConfigured = configured,
      );
      await tester.pumpWidget(
        MusicRoomApp(
          authController: controller,
          showWelcome: false,
          metadata: _Metadata(),
        ),
      );
      await tester.pumpAndSettle();
      final signIn = tester.widget<FilledButton>(
        find.byKey(const Key('google-sign-in-button')),
      );
      expect(signIn.onPressed != null, configured);
      await tester.tap(find.byKey(const Key('register-button')));
      await tester.pumpAndSettle();
      final register = tester.widget<FilledButton>(
        find.byKey(const Key('google-register-button')),
      );
      expect(register.onPressed != null, configured);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('first launch shows welcome before sign-in', (tester) async {
    final controller = await readyController();
    await tester.pumpWidget(
      MusicRoomApp(authController: controller, metadata: _Metadata()),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('welcome-screen')), findsOneWidget);
    expect(find.byKey(const Key('sign-in-screen')), findsNothing);
    await tester.tap(find.byKey(const Key('welcome-sign-in')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sign-in-screen')), findsOneWidget);
  });

  testWidgets('sign-in visual baseline', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = await readyController();
    await tester.pumpWidget(
      MusicRoomApp(
        authController: controller,
        showWelcome: false,
        metadata: _Metadata(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage('assets/google_g.png'),
        tester.element(find.byType(MaterialApp)),
      );
      await precacheImage(
        const AssetImage('assets/music_room_logo.png'),
        tester.element(find.byType(MaterialApp)),
      );
    });
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/sign_in.png'),
    );
  });

  testWidgets('sign-in submit requires valid email and password', (
    tester,
  ) async {
    final controller = await readyController();
    await tester.pumpWidget(
      MusicRoomApp(
        authController: controller,
        showWelcome: false,
        metadata: _Metadata(),
      ),
    );
    await tester.pumpAndSettle();

    FilledButton submitButton() =>
        tester.widget<FilledButton>(find.byKey(const Key('login-submit')));

    expect(submitButton().onPressed, isNull);

    await tester.enterText(find.byKey(const Key('email-field')), 'listener');
    await tester.enterText(
      find.byKey(const Key('password-field')),
      'correct-horse-battery-staple',
    );
    await tester.pump();
    expect(submitButton().onPressed, isNull);

    await tester.enterText(
      find.byKey(const Key('email-field')),
      'listener@example.com',
    );
    await tester.enterText(find.byKey(const Key('password-field')), 'short');
    await tester.pump();
    expect(submitButton().onPressed, isNull);

    await tester.enterText(
      find.byKey(const Key('password-field')),
      'correct-horse-battery-staple',
    );
    await tester.pump();
    expect(submitButton().onPressed, isNotNull);
  });

  testWidgets('empty Home visual baseline', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: MusicRoomTheme.dark(),
        home: Scaffold(
          appBar: AppBar(title: const Text('Home')),
          body: HomeDashboard(
            loadMetrics: () async => const HomeMetrics(
              events: 0,
              playlists: 0,
              friends: 0,
              devices: 0,
            ),
            onCreateEvent: () {},
            onSetPreferences: () {},
          ),
          bottomNavigationBar: MusicRoomBottomBar(
            selectedIndex: 0,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home.png'),
    );
  });

  testWidgets('Home shows KPIs and empty state actions', (tester) async {
    var created = false;
    var preferences = false;
    Future<void> show(HomeMetrics metrics) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: MusicRoomTheme.dark(),
          home: Scaffold(
            body: HomeDashboard(
              key: ValueKey(metrics.events),
              loadMetrics: () async => metrics,
              onCreateEvent: () => created = true,
              onSetPreferences: () => preferences = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(
      const HomeMetrics(events: 0, playlists: 0, friends: 0, devices: 0),
    );
    expect(find.byKey(const Key('home-create-event')), findsOneWidget);
    await tester.tap(find.byKey(const Key('home-create-event')));
    await tester.tap(find.byKey(const Key('home-set-preferences')));
    expect(created, isTrue);
    expect(preferences, isTrue);

    await show(
      const HomeMetrics(events: 2, playlists: 1, friends: 3, devices: 1),
    );
    expect(find.text('Available events'), findsOneWidget);
    expect(find.text('My playlists'), findsOneWidget);
    expect(find.byKey(const Key('home-create-event')), findsNothing);
  });

  testWidgets('profile drawer opens settings destinations', (tester) async {
    final controller = await readyController();
    await controller.login('listener@example.com', 'safe-password');
    await tester.pumpWidget(
      MusicRoomApp(
        authController: controller,
        showWelcome: false,
        metadata: _Metadata(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-avatar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('drawer-settings')));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.byKey(const Key('settings-sessions')), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(find.byKey(const Key('settings-music-devices')), findsOneWidget);
    expect(find.byKey(const Key('settings-backend')), findsOneWidget);
    expect(find.byKey(const Key('settings-notifications')), findsOneWidget);
    expect(find.byKey(const Key('settings-appearance')), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('settings-notifications')),
          )
          .value,
      isTrue,
    );
    await tester.tap(find.byKey(const Key('settings-notifications')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('settings-notifications')),
          )
          .value,
      isFalse,
    );
    expect(
      Theme.of(tester.element(find.byKey(const Key('settings-appearance'))))
          .brightness,
      Brightness.dark,
    );

    await tester.tap(find.byKey(const Key('settings-appearance')));
    await tester.pumpAndSettle();
    expect(find.text('Light mode'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byKey(const Key('settings-appearance'))))
          .brightness,
      Brightness.light,
    );
    await tester.tap(find.byKey(const Key('settings-appearance')));
    await tester.pumpAndSettle();
    expect(find.text('Dark mode'), findsOneWidget);
  });

  testWidgets('settings help and password pages provide working actions', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = FakeAuthApi();
    final controller = await readyController(api: api);
    await controller.login('listener@example.com', 'safe-password');
    await tester.pumpWidget(
      MusicRoomApp(
        authController: controller,
        showWelcome: false,
        metadata: _Metadata(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-avatar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('drawer-settings')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('settings-faq')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('settings-faq')));
    await tester.pumpAndSettle();
    expect(find.text('How do I find people to listen with?'), findsOneWidget);
    await tester.tap(find.text('How do I find people to listen with?'));
    await tester.pumpAndSettle();
    expect(find.textContaining('shared preferences'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('settings-about')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('settings-about')));
    await tester.pumpAndSettle();
    expect(find.textContaining('brings people together'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('settings-change-password')),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('settings-change-password')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-password-link')));
    await tester.pumpAndSettle();
    expect(api.resetEmail, 'listener@example.com');
    expect(find.textContaining('Check listener@example.com'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'section navigation clears the previous view on the first frame',
    (tester) async {
      final controller = await readyController();
      await controller.login('listener@example.com', 'safe-password');
      await tester.pumpWidget(
        MusicRoomApp(
          authController: controller,
          showWelcome: false,
          metadata: _Metadata(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('profile-avatar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('drawer-settings')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-sessions')), findsOneWidget);

      await tester.tap(find.byKey(const Key('settings-sessions')));
      await tester.pump();
      expect(find.byKey(const Key('settings-sessions')), findsNothing);
      await tester.pump();
      expect(find.text('Sessions & devices'), findsWidgets);
      expect(find.byType(BackButton), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav-home')));
      await tester.pump();
      expect(find.byKey(const Key('settings-sessions')), findsNothing);
      expect(find.byKey(const Key('home-dashboard')), findsOneWidget);
    },
  );

  testWidgets(
    'avatar is available on sections and highlights the current drawer item',
    (tester) async {
      final controller = await readyController();
      await controller.login('listener@example.com', 'safe-password');
      await tester.pumpWidget(
        MusicRoomApp(
          authController: controller,
          showWelcome: false,
          metadata: _Metadata(),
        ),
      );
      await tester.pumpAndSettle();

      Color drawerColor(String key) {
        final container = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byType(AnimatedContainer),
          ),
        );
        return (container.decoration! as BoxDecoration).color!;
      }

      await tester.tap(find.byKey(const Key('profile-avatar')));
      await tester.pumpAndSettle();
      expect(drawerColor('drawer-profile'), Colors.transparent);

      await tester.tap(find.byKey(const Key('drawer-profile')));
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsNothing);
      expect(find.byKey(const Key('profile-avatar')), findsOneWidget);
      expect(find.byKey(const Key('nav-home')), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.byType(DrawerButton), findsNothing);

      await tester.tap(find.byKey(const Key('profile-avatar')));
      await tester.pumpAndSettle();
      expect(drawerColor('drawer-profile'), AppColors.surfaceHighlight);
      expect(drawerColor('drawer-friends'), Colors.transparent);

      Future<void> pumpTransition() async {
        await tester.pump();
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      await tester.tap(find.byKey(const Key('drawer-friends')));
      await pumpTransition();
      expect(find.byType(BackButton), findsNothing);
      expect(find.byKey(const Key('nav-home')), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.byType(DrawerButton), findsNothing);
      await tester.tap(find.byKey(const Key('profile-avatar')));
      await pumpTransition();
      expect(drawerColor('drawer-friends'), AppColors.surfaceHighlight);
      expect(drawerColor('drawer-profile'), Colors.transparent);

      await tester.tap(find.byKey(const Key('drawer-settings')));
      await pumpTransition();
      expect(find.byType(BackButton), findsNothing);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.byKey(const Key('nav-home')), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(Scaffold), findsOneWidget);
      expect(find.byType(DrawerButton), findsNothing);
      await tester.tap(find.byKey(const Key('profile-avatar')));
      await pumpTransition();
      expect(drawerColor('drawer-settings'), AppColors.surfaceHighlight);

      await tester.tap(find.byKey(const Key('drawer-subscription')));
      await pumpTransition();
      expect(find.byType(BackButton), findsNothing);
      expect(find.text('Subscription'), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav-home')));
      await pumpTransition();
      expect(find.byKey(const Key('authenticated-tab-0')), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      expect(find.byKey(const Key('nav-home')), findsOneWidget);
    },
  );

  testWidgets('losing the session closes pushed screens and shows sign-in', (
    tester,
  ) async {
    final controller = await readyController();
    await controller.login('listener@example.com', 'safe-password');
    await tester.pumpWidget(
      MusicRoomApp(
        authController: controller,
        showWelcome: false,
        metadata: _Metadata(),
      ),
    );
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
    expect(find.byKey(const Key('sign-in-screen')), findsOneWidget);
  });

  testWidgets('registration enters the verification-required state', (
    tester,
  ) async {
    final api = FakeAuthApi();
    final controller = await readyController(api: api);
    await tester.pumpWidget(
      MusicRoomApp(
        authController: controller,
        showWelcome: false,
        metadata: _Metadata(),
      ),
    );

    await tester.tap(find.byKey(const Key('register-button')));
    await tester.pumpAndSettle();
    final register = find.byKey(const Key('register-submit'));
    expect(tester.widget<FilledButton>(register).onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('email-field')),
      'new@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('password-field')),
      'correct-horse-battery-staple',
    );
    await tester.pump();
    expect(tester.widget<FilledButton>(register).onPressed, isNotNull);
    await tester.tap(register);
    await tester.pumpAndSettle();

    expect(api.registeredEmail, 'new@example.com');
    expect(find.text('Verify your email'), findsOneWidget);
    expect(find.byKey(const Key('resend-verification')), findsOneWidget);
  });

  testWidgets(
    'verified login shows Home and logs out from the profile drawer',
    (tester) async {
      final api = FakeAuthApi();
      final storage = MemorySessionStorage();
      final controller = await readyController(api: api, storage: storage);
      await tester.pumpWidget(
        MusicRoomApp(
          authController: controller,
          showWelcome: false,
          metadata: _Metadata(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('email-field')),
        'listener@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('password-field')),
        'correct-horse-battery-staple',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('login-submit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home-dashboard')), findsOneWidget);
      expect(find.text('Home'), findsWidgets);
      expect(find.byType(Scrollable), findsNothing);
      expect(find.byKey(const Key('nav-playlists')), findsOneWidget);
      expect(find.byKey(const Key('nav-devices')), findsOneWidget);
      expect(find.text('Home'), findsWidgets);
      expect(find.text('Events'), findsOneWidget);
      expect(find.text('Playlists'), findsWidgets);
      expect(find.text('Devices'), findsOneWidget);
      expect(storage.session?.refreshToken, testTokens.refreshToken);

      await tester.tap(find.byKey(const Key('profile-avatar')));
      await tester.pumpAndSettle();
      expect(find.text('listener@example.com'), findsOneWidget);
      expect(find.byKey(const Key('drawer-profile')), findsOneWidget);
      expect(find.byKey(const Key('drawer-friends')), findsOneWidget);
      expect(find.byKey(const Key('drawer-subscription')), findsOneWidget);
      expect(find.byKey(const Key('drawer-settings')), findsOneWidget);

      await tester.tap(find.byKey(const Key('drawer-logout-button')));
      await tester.pumpAndSettle();
      expect(find.text('Music Room'), findsOneWidget);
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
    await tester.pumpWidget(
      MusicRoomApp(
        authController: controller,
        showWelcome: false,
        metadata: _Metadata(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('email-field')),
      'pending@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('password-field')),
      'correct-horse-battery-staple',
    );
    await tester.pump();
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
    await tester.pumpWidget(
      MusicRoomApp(
        authController: controller,
        showWelcome: false,
        metadata: _Metadata(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Forgot your password?'));
    await tester.pumpAndSettle();
    final request = find.byKey(const Key('request-reset'));
    expect(tester.widget<OutlinedButton>(request).onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('email-field')),
      'listener@example.com',
    );
    await tester.pump();
    expect(tester.widget<OutlinedButton>(request).onPressed, isNotNull);
    await tester.tap(request);
    await tester.pumpAndSettle();

    expect(api.resetEmail, 'listener@example.com');
    expect(find.byKey(const Key('reset-token')), findsOneWidget);
    final complete = find.byKey(const Key('complete-reset'));
    expect(tester.widget<FilledButton>(complete).onPressed, isNull);

    await tester.enterText(find.byKey(const Key('reset-token')), 'a' * 40);
    await tester.enterText(
      find.byKey(const Key('new-password-field')),
      'short',
    );
    await tester.pump();
    expect(tester.widget<FilledButton>(complete).onPressed, isNull);

    await tester.enterText(
      find.byKey(const Key('new-password-field')),
      'correct-horse-battery-staple',
    );
    await tester.pump();
    expect(tester.widget<FilledButton>(complete).onPressed, isNotNull);
  });
}
