import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/auth/application/auth_controller.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';
import 'package:music_room/src/auth/presentation/google_account_dialog.dart';

import 'support/auth_fakes.dart';

class _LinkApi extends FakeAuthApi {
  String? token;
  String? password;
  ApiFailure? failure;

  @override
  Future<UserIdentity> linkGoogle(
    String accessToken,
    String idToken,
    String currentPassword,
  ) async {
    token = idToken;
    password = currentPassword;
    if (failure != null) throw failure!;
    return super.linkGoogle(accessToken, idToken, currentPassword);
  }
}

class _StaleSessionApi extends FakeAuthApi {
  int loginCount = 0;
  int changeCount = 0;
  String? reauthenticationPassword;
  String? retriedGoogleToken;
  bool rejectPassword = false;

  @override
  Future<AuthTokens> login(String email, String password) async {
    loginCount++;
    if (loginCount == 1) return tokens;
    reauthenticationPassword = password;
    if (rejectPassword) {
      throw const ApiFailure(
        code: 'INVALID_CREDENTIALS',
        message: 'Incorrect password.',
      );
    }
    return AuthTokens(
      accessToken: 'fresh-access',
      refreshToken: 'fresh-refresh',
      expiresIn: 900,
      user: tokens.user,
    );
  }

  void requireRecentLogin(String accessToken) {
    changeCount++;
    if (accessToken != 'fresh-access') {
      throw const ApiFailure(
        code: 'RECENT_AUTHENTICATION_REQUIRED',
        message: 'Sign in again.',
      );
    }
  }

  @override
  Future<UserIdentity> linkGoogle(
    String accessToken,
    String idToken,
    String currentPassword,
  ) async {
    requireRecentLogin(accessToken);
    retriedGoogleToken = idToken;
    return super.linkGoogle(accessToken, idToken, currentPassword);
  }

  @override
  Future<UserIdentity> unlinkGoogle(
    String accessToken,
    String currentPassword,
  ) async {
    requireRecentLogin(accessToken);
    return super.unlinkGoogle(accessToken, currentPassword);
  }
}

void main() {
  for (final unlink in [false, true]) {
    test(
      'reauthenticates an older session before retrying Google ${unlink ? 'unlink' : 'link'}',
      () async {
        final api = _StaleSessionApi();
        final storage = MemorySessionStorage();
        final auth = AuthController(api, storage, FakeGoogleIdentityGateway());
        addTearDown(auth.dispose);
        await auth.login(testUser.email, 'initial-password');
        final result = unlink
            ? await auth.unlinkGoogle('confirmed-password')
            : await auth.linkGoogleWithToken(
                'confirmed-password',
                'browser-token',
              );
        expect(result, isTrue);
        expect(api.loginCount, 2);
        expect(api.changeCount, 2);
        expect(api.reauthenticationPassword, 'confirmed-password');
        expect(auth.accessToken, 'fresh-access');
        expect(storage.session!.refreshToken, 'fresh-refresh');
        if (!unlink) expect(api.retriedGoogleToken, 'browser-token');
      },
    );
  }

  test('does not retry linking when password reauthentication fails', () async {
    final api = _StaleSessionApi()..rejectPassword = true;
    final auth = AuthController(
      api,
      MemorySessionStorage(),
      FakeGoogleIdentityGateway(),
    );
    addTearDown(auth.dispose);
    await auth.login(testUser.email, 'initial-password');
    expect(
      await auth.linkGoogleWithToken('wrong-password', 'browser-token'),
      isFalse,
    );
    expect(api.changeCount, 1);
    expect(auth.error, 'Incorrect password.');
    expect(auth.user!.googleLinked, isFalse);
    expect(auth.accessToken, testTokens.accessToken);
  });

  testWidgets('focuses password and requires a value before linking', (
    tester,
  ) async {
    final api = _LinkApi();
    final auth = AuthController(
      api,
      MemorySessionStorage(),
      FakeGoogleIdentityGateway(),
    );
    addTearDown(auth.dispose);
    await auth.login('listener@example.com', 'password');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => GoogleAccountDialog(auth: auth, unlink: false),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final input = find.byKey(const Key('google-account-password'));
    final button = find.byKey(const Key('google-account-continue'));
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: input, matching: find.byType(EditableText)),
          )
          .focusNode
          .hasFocus,
      isTrue,
    );
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.enterText(input, '   ');
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.enterText(input, 'my-password');
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    api.failure = const ApiFailure(
      code: 'INVALID_PASSWORD',
      message: 'Incorrect password.',
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Incorrect password.'), findsOneWidget);
    expect(find.byType(GoogleAccountDialog), findsOneWidget);
    api.failure = null;
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(api.password, 'my-password');
    expect(auth.user!.googleLinked, isTrue);
    expect(find.byType(GoogleAccountDialog), findsNothing);
  });

  test(
    'web linking sends the browser token and keeps the signed-in account',
    () async {
      final api = _LinkApi();
      final auth = AuthController(
        api,
        MemorySessionStorage(),
        FakeGoogleIdentityGateway(),
      );
      addTearDown(auth.dispose);
      await auth.login('listener@example.com', 'password');
      final userId = auth.user!.id;
      expect(
        await auth.linkGoogleWithToken(
          'confirmed-password',
          'browser-id-token',
        ),
        isTrue,
      );
      expect(api.token, 'browser-id-token');
      expect(api.password, 'confirmed-password');
      expect(auth.user!.id, userId);
      expect(auth.user!.googleLinked, isTrue);
    },
  );
}
