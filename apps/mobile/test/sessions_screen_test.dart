import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/auth/data/session_api.dart';
import 'package:music_room/src/auth/presentation/sessions_screen.dart';

UserSession _session(
  String id, {
  bool current = false,
  UserSessionStatus status = UserSessionStatus.active,
  String? device,
}) => UserSession(
  id: id,
  installationId: 'hidden-installation-$id',
  platform: 'android',
  device: device ?? 'Device $id',
  appVersion: '0.1.0',
  createdAt: DateTime.utc(2026, 10, 1),
  lastUsedAt: DateTime.utc(2026, 10, 2),
  expiresAt: DateTime.utc(2026, 11, 1),
  revokedAt: status == UserSessionStatus.revoked
      ? DateTime.utc(2026, 10, 3)
      : null,
  current: current,
  status: status,
);

class _FakeSessions implements SessionsClient {
  List<UserSession> sessions = [
    _session('current', current: true, device: 'Pixel 9'),
    _session('remote', device: 'Chrome on Linux'),
    _session('expired', status: UserSessionStatus.expired),
    _session('revoked', status: UserSessionStatus.revoked),
  ];
  final List<String> revoked = [];
  int revokeOthersCount = 0;
  bool fail = false;

  @override
  Future<List<UserSession>> list() async {
    if (fail) throw StateError('backend failed');
    return sessions;
  }

  @override
  Future<void> revoke(String sessionId) async {
    if (fail) throw StateError('backend failed');
    revoked.add(sessionId);
    sessions = sessions
        .map(
          (session) => session.id == sessionId
              ? _session(session.id, status: UserSessionStatus.revoked)
              : session,
        )
        .toList();
  }

  @override
  Future<int> revokeOthers() async {
    if (fail) throw StateError('backend failed');
    revokeOthersCount++;
    sessions = sessions
        .map(
          (session) =>
              !session.current && session.status == UserSessionStatus.active
              ? _session(session.id, status: UserSessionStatus.revoked)
              : session,
        )
        .toList();
    return 1;
  }
}

Future<void> _pump(
  WidgetTester tester,
  _FakeSessions api, {
  Future<void> Function()? logout,
}) async {
  await tester.binding.setSurfaceSize(const Size(800, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: SessionsScreen(api: api, logoutCurrent: logout ?? () async {}),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders current, active, expired, and revoked sessions safely', (
    tester,
  ) async {
    await _pump(tester, _FakeSessions());

    expect(find.text('This device'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Expired'), findsOneWidget);
    expect(find.text('Revoked'), findsOneWidget);
    expect(find.text('Pixel 9'), findsOneWidget);
    expect(find.textContaining('hidden-installation'), findsNothing);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/sessions.png'),
    );
  });

  testWidgets('confirms and revokes another active session', (tester) async {
    final api = _FakeSessions();
    await _pump(tester, api);

    await tester.tap(find.byKey(const Key('revoke-session-remote')));
    await tester.pumpAndSettle();
    expect(find.text('Sign out this device?'), findsOneWidget);
    expect(api.revoked, isEmpty);
    await tester.tap(find.byKey(const Key('confirm-revoke-session')));
    await tester.pumpAndSettle();

    expect(api.revoked, ['remote']);
    expect(find.byKey(const Key('revoke-session-remote')), findsNothing);
  });

  testWidgets('confirms sign out everywhere else and preserves this device', (
    tester,
  ) async {
    final api = _FakeSessions();
    await _pump(tester, api);

    await tester.tap(find.byKey(const Key('revoke-other-sessions')));
    await tester.pumpAndSettle();
    expect(find.text('Sign out everywhere else?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-revoke-other-sessions')));
    await tester.pumpAndSettle();

    expect(api.revokeOthersCount, 1);
    expect(find.text('This device'), findsOneWidget);
  });

  testWidgets('keeps current logout on the normal AuthController flow', (
    tester,
  ) async {
    final api = _FakeSessions();
    var logoutCount = 0;
    await _pump(tester, api, logout: () async => logoutCount++);

    await tester.tap(find.byKey(const Key('logout-current-session')));
    await tester.pump();
    expect(logoutCount, 1);
  });

  testWidgets('shows a safe backend failure state', (tester) async {
    final api = _FakeSessions()..fail = true;
    await _pump(tester, api);

    expect(find.byKey(const Key('sessions-error')), findsOneWidget);
  });
}
