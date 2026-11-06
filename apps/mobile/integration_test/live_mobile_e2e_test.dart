import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:music_room/main.dart' as application;
import 'package:music_room/src/auth/data/auth_api.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/data/session_api.dart';
import 'package:music_room/src/auth/data/session_storage.dart';
import 'package:music_room/src/control/control_realtime.dart';
import 'package:music_room/src/ui/music_room_ui.dart';

import 'support/live_test_configuration.dart';

const _ownerEmail = String.fromEnvironment('LIVE_E2E_OWNER_EMAIL');
const _ownerPassword = String.fromEnvironment('LIVE_E2E_OWNER_PASSWORD');
const _collaboratorEmail = String.fromEnvironment(
  'LIVE_E2E_COLLABORATOR_EMAIL',
);
const _collaboratorPassword = String.fromEnvironment(
  'LIVE_E2E_COLLABORATOR_PASSWORD',
);
const _deviceId = String.fromEnvironment('LIVE_E2E_DEVICE_ID');
const _grantId = String.fromEnvironment('LIVE_E2E_GRANT_ID');
const _backendB = String.fromEnvironment('LIVE_E2E_BACKEND_B_URL');
const _voteEventId = String.fromEnvironment('LIVE_E2E_VOTE_EVENT_ID');
const _playlistId = String.fromEnvironment('LIVE_E2E_PLAYLIST_ID');

class _RemoteClientMetadata implements ClientMetadataProvider {
  var _request = 0;

  @override
  Future<Map<String, String>> headers() async => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    'x-installation-id': '00000000-0000-4000-8000-000000000099',
    'x-client-platform': 'android',
    'x-client-device': 'CI revocation client',
    'x-client-app-version': '0.1.0+1',
    'x-request-id':
        '00000000-0000-4000-8000-${(++_request).toString().padLeft(12, '0')}',
  };
}

Future<void> _pumpUntil(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 30),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail(reason ?? 'Timed out waiting for the expected UI state.');
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await _scrollTo(tester, finder);
  await tester.ensureVisible(finder.first);
  await tester.pump();
  await tester.tap(finder.first);
  await tester.pump();
}

Future<void> _scrollTo(
  WidgetTester tester,
  Finder finder, {
  double delta = -260,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) {
      await tester.ensureVisible(finder.first);
      await tester.pump();
      return;
    }
    final lists = find.byType(ListView);
    final scrollables = lists.evaluate().isNotEmpty
        ? lists
        : find.byType(Scrollable);
    if (scrollables.evaluate().isNotEmpty) {
      await tester.drag(scrollables.last, Offset(0, delta));
    }
  }
  fail('Timed out scrolling to the expected UI state.');
}

Future<void> _pumpUntilCondition(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (condition()) return;
  }
  fail('Timed out waiting for the expected real-time state sequence.');
}

Future<void> _signIn(WidgetTester tester, String email, String password) async {
  await _pumpUntilCondition(
    tester,
    () =>
        find.byKey(const Key('welcome-sign-in')).evaluate().isNotEmpty ||
        find.byKey(const Key('email-field')).evaluate().isNotEmpty,
  );
  if (find.byKey(const Key('welcome-sign-in')).evaluate().isNotEmpty) {
    await tester.tap(find.byKey(const Key('welcome-sign-in')));
  }
  await _pumpUntil(tester, find.byKey(const Key('email-field')));
  await tester.enterText(find.byKey(const Key('email-field')), email);
  await tester.enterText(find.byKey(const Key('password-field')), password);
  await tester.pump();
  await tester.tap(find.byKey(const Key('login-submit')));
  await _pumpUntil(
    tester,
    find.byKey(const Key('home-dashboard')),
    reason: 'The real login did not reach the authenticated Home screen.',
  );
}

Future<void> _returnHome(WidgetTester tester) async {
  await _tapVisible(tester, find.byKey(const Key('nav-home')));
  await _pumpUntil(tester, find.byKey(const Key('home-dashboard')));
}

Future<void> _openBottomTab(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  await _tapVisible(tester, finder);
}

void main() {
  final configured = validateLiveTestConfiguration(const {
    'API_BASE_URL': String.fromEnvironment('API_BASE_URL'),
    'LIVE_E2E_OWNER_EMAIL': _ownerEmail,
    'LIVE_E2E_OWNER_PASSWORD': _ownerPassword,
    'LIVE_E2E_COLLABORATOR_EMAIL': _collaboratorEmail,
    'LIVE_E2E_COLLABORATOR_PASSWORD': _collaboratorPassword,
    'LIVE_E2E_DEVICE_ID': _deviceId,
    'LIVE_E2E_GRANT_ID': _grantId,
    'LIVE_E2E_BACKEND_B_URL': _backendB,
    'LIVE_E2E_VOTE_EVENT_ID': _voteEventId,
    'LIVE_E2E_PLAYLIST_ID': _playlistId,
  }, mustRun: const bool.fromEnvironment('LIVE_E2E_REQUIRED'));
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'real backend Android evaluator journey',
    (tester) async {
      final storage = SecureSessionStorage();
      await storage.clearSession();
      await storage.clearRegistration();

      await application.main();
      await tester.pump();

      // Real UI authentication and Home navigation.
      await _signIn(tester, _ownerEmail, _ownerPassword);
      expect(find.byKey(const Key('nav-playlists')), findsOneWidget);
      expect(find.byKey(const Key('nav-devices')), findsOneWidget);

      // Track Vote: public event, real catalog, suggestion, vote, and REST reload.
      // Target this run's event by ID: a shared backend lists every public event.
      final ownEvent = find.byKey(const Key('vote-event-$_voteEventId'));
      await _openBottomTab(tester, const Key('nav-events'));
      await _scrollTo(tester, ownEvent);
      await _tapVisible(tester, ownEvent);
      await _tapVisible(tester, find.byKey(const Key('event-suggest-track')));
      await _pumpUntil(tester, find.byKey(const Key('event-search-input')));
      await tester.enterText(
        find.byKey(const Key('event-search-input')),
        'blue',
      );
      await _pumpUntil(tester, find.text('Blue Hour'));
      await _tapVisible(tester, find.widgetWithText(OutlinedButton, 'Suggest'));
      await _pumpUntil(tester, find.text('Suggested'));
      await _tapVisible(tester, find.byTooltip('Close'));
      await _scrollTo(tester, find.textContaining('0 votes'));
      await _tapVisible(tester, find.byTooltip('Vote for this suggestion'));
      await _scrollTo(tester, find.textContaining('1 votes'));
      await _returnHome(tester);
      await _openBottomTab(tester, const Key('nav-events'));
      await _scrollTo(tester, ownEvent);
      await _tapVisible(tester, ownEvent);
      await _scrollTo(tester, find.textContaining('1 votes'));
      await _returnHome(tester);

      // Playlist: load stable state, add a second canonical track, reorder, reload.
      await _openBottomTab(tester, const Key('nav-playlists'));
      final ownPlaylist = find.byKey(const Key('playlist-mine-$_playlistId'));
      await _pumpUntil(tester, ownPlaylist);
      await _tapVisible(tester, ownPlaylist);
      await _scrollTo(tester, find.text('Blue Hour'));
      await _tapVisible(tester, find.byKey(const Key('playlist-add-track')));
      final search = find.widgetWithText(
        TextField,
        'Search songs, artists, or albums',
      );
      await _pumpUntil(tester, search);
      await tester.enterText(search, 'static');
      await _pumpUntil(tester, find.text('Static Gardens'));
      await _tapVisible(tester, find.text('Static Gardens'));
      await _pumpUntilCondition(
        tester,
        () => find.byType(BottomSheet).evaluate().isEmpty,
      );
      await _scrollTo(tester, find.text('Static Gardens'));
      await _tapVisible(tester, find.byTooltip('Track options').last);
      await _tapVisible(tester, find.text('Move earlier'));
      await _pumpUntilCondition(
        tester,
        () =>
            tester.getTopLeft(find.text('Static Gardens')).dy <
            tester.getTopLeft(find.text('Blue Hour')).dy,
      );
      await _tapVisible(tester, find.byTooltip('Back'));
      await _tapVisible(tester, ownPlaylist);
      await _scrollTo(tester, find.text('Static Gardens'));
      expect(
        tester.getTopLeft(find.text('Static Gardens')).dy,
        lessThan(tester.getTopLeft(find.text('Blue Hour')).dy),
      );
      await _returnHome(tester);

      // Owner sees the real DemoProvider device and prepared grant.
      await _openBottomTab(tester, const Key('nav-devices'));
      await _pumpUntil(tester, find.byKey(Key('control-device-$_deviceId')));
      await _scrollTo(tester, find.byKey(Key('grant-$_grantId')));
      await _returnHome(tester);

      // Switch through the real profile drawer to a second healthy endpoint.
      // This destroys the old authenticated service/socket composition and
      // signs out.
      await _tapVisible(tester, find.byKey(const Key('profile-avatar')));
      await _tapVisible(tester, find.byKey(const Key('drawer-profile')));
      await _tapVisible(tester, find.text('Backend settings'));
      final backendUrlField = find.byKey(const Key('backend-url'));
      await _pumpUntil(tester, backendUrlField);
      await tester.enterText(backendUrlField, _backendB);
      await _tapVisible(tester, find.text('Check connection'));
      await _pumpUntil(tester, find.textContaining('music-room-api'));
      await _tapVisible(tester, find.text('Use this backend'));
      await _pumpUntil(tester, find.text('Change backend?'));
      await _tapVisible(tester, find.text('Change and sign out'));
      await _pumpUntil(tester, find.byKey(const Key('sign-in-screen')));

      // The collaborator now authenticates and performs real REST/realtime work
      // through endpoint B, proving there is no REST/socket split brain.
      await _signIn(tester, _collaboratorEmail, _collaboratorPassword);
      final remoteMetadata = _RemoteClientMetadata();
      final remoteAuth = HttpAuthApi(Uri.parse(_backendB), remoteMetadata);
      final remoteTokens = await remoteAuth.login(
        _collaboratorEmail,
        _collaboratorPassword,
      );
      final observedStatuses = <String>[];
      final realtimeReady = Completer<void>();
      final evidenceRealtime = ControlRealtime(
        baseUrl: Uri.parse(_backendB),
        accessToken: () => remoteTokens.accessToken,
      );
      evidenceRealtime.connect(
        (event) {
          final status = event?['status'];
          if (status is String) observedStatuses.add(status);
        },
        onStatus: (status) {
          if (status == RealtimeViewState.connected &&
              !realtimeReady.isCompleted) {
            realtimeReady.complete();
          }
        },
      );
      await realtimeReady.future.timeout(const Duration(seconds: 20));
      await _openBottomTab(tester, const Key('nav-devices'));
      final sharedDevice = find.byKey(Key('control-device-$_deviceId'));
      await _pumpUntil(tester, sharedDevice);
      await _tapVisible(tester, sharedDevice);
      final pause = find.byKey(Key('control-pause-$_deviceId'));
      await _scrollTo(tester, pause);
      await tester.tap(pause);
      await tester.pump();
      expect(find.textContaining('pause · Queued'), findsOneWidget);
      await _scrollTo(
        tester,
        find.textContaining('pause · Succeeded'),
        timeout: const Duration(seconds: 45),
      );
      await _scrollTo(tester, find.textContaining('State: paused'), delta: 260);
      await _pumpUntilCondition(
        tester,
        () =>
            observedStatuses.contains('processing') &&
            observedStatuses.contains('succeeded'),
      );
      expect(
        observedStatuses.indexOf('processing'),
        lessThan(observedStatuses.indexOf('succeeded')),
      );

      // Revoke this exact Android session through a separate real authenticated
      // session and public API. The active Control socket must invalidate the app.
      final appInstallationId = await storage.installationId();
      final remoteSessions = SessionApi(
        Uri.parse(_backendB),
        remoteMetadata,
        accessToken: () => remoteTokens.accessToken,
        refreshSession: () async => remoteTokens,
        invalidateSession: () async {},
      );
      final sessions = await remoteSessions.list();
      final appSession = sessions.singleWhere(
        (session) => session.installationId == appInstallationId,
      );
      await remoteSessions.revoke(appSession.id);
      await _pumpUntil(
        tester,
        find.byKey(const Key('sign-in-screen')),
        timeout: const Duration(seconds: 30),
        reason:
            'Server-side exact-session revocation did not sign out Android.',
      );
      expect(await storage.readSession(), isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byKey(const Key('sign-in-screen')), findsOneWidget);
      evidenceRealtime.dispose();
    },
    // Local invocations without the mode-0600 setup output skip cleanly. CI and
    // evaluator runs provide every value through --dart-define-from-file.
    skip: !configured,
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
