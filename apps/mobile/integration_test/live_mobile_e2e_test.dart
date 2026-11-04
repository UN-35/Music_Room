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
  await _tapVisible(tester, find.byKey(const Key('login-button')));
  await _pumpUntil(tester, find.byKey(const Key('email-field')));
  await tester.enterText(find.byKey(const Key('email-field')), email);
  await tester.enterText(find.byKey(const Key('password-field')), password);
  await tester.tap(find.byKey(const Key('login-submit')));
  await _pumpUntil(
    tester,
    find.byKey(const Key('home-track-vote')),
    reason: 'The real login did not reach the authenticated Home screen.',
  );
  await _pumpUntil(
    tester,
    find.text('Backend ready'),
    reason: 'The app did not report the real backend as ready.',
  );
}

Future<void> _returnHome(WidgetTester tester) async {
  await tester.pageBack();
  await _pumpUntil(tester, find.byKey(const Key('home-track-vote')));
}

Future<void> _openHomeFeature(WidgetTester tester, Key key) async {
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
      await _pumpUntil(tester, find.byKey(const Key('login-button')));

      // Real UI authentication and Home readiness.
      await _signIn(tester, _ownerEmail, _ownerPassword);
      expect(find.byKey(const Key('home-playlists')), findsOneWidget);
      expect(find.byKey(const Key('home-control')), findsOneWidget);
      expect(find.text('DemoProvider ready'), findsOneWidget);
      expect(find.textContaining('playback device'), findsOneWidget);

      // Track Vote: public event, real catalog, suggestion, vote, and REST reload.
      // Target this run's event by ID: a shared backend lists every public event.
      final ownEvent = find.byKey(const Key('vote-event-$_voteEventId'));
      await _openHomeFeature(tester, const Key('home-track-vote'));
      await _scrollTo(tester, ownEvent);
      await _tapVisible(tester, ownEvent);
      await _scrollTo(tester, find.text('DemoProvider search'));
      await tester.enterText(
        find.widgetWithText(TextField, 'DemoProvider search'),
        'blue',
      );
      // Submit from the keyboard, as a user would; the on-screen keyboard can
      // unmount the Search button in a long lazily built list.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await _scrollTo(tester, find.text('Blue Hour'));
      await _tapVisible(tester, find.byTooltip('Suggest this track'));
      await _scrollTo(tester, find.textContaining('0 votes'));
      await _tapVisible(tester, find.byTooltip('Vote for this suggestion'));
      await _scrollTo(tester, find.textContaining('1 votes'));
      await _returnHome(tester);
      await _openHomeFeature(tester, const Key('home-track-vote'));
      await _scrollTo(tester, ownEvent);
      await _tapVisible(tester, ownEvent);
      await _scrollTo(tester, find.textContaining('1 votes'));
      await _returnHome(tester);

      // Playlist: load stable state, add a second canonical track, reorder, reload.
      await _openHomeFeature(tester, const Key('home-playlists'));
      final ownPlaylist = find.byKey(const Key('playlist-mine-$_playlistId'));
      await _pumpUntil(tester, ownPlaylist);
      await _tapVisible(tester, ownPlaylist);
      await _scrollTo(tester, find.text('Blue Hour'));
      final search = find.widgetWithText(TextField, 'Search catalog');
      await _scrollTo(tester, search);
      await tester.enterText(search, 'static');
      await tester.tap(
        find.descendant(of: search, matching: find.byIcon(Icons.search)),
      );
      await tester.pump();
      await _scrollTo(tester, find.text('Static Gardens'));
      await _tapVisible(tester, find.byTooltip('Add track to playlist'));
      await _scrollTo(tester, find.textContaining('Revision 2'), delta: 260);
      final moveEarlier = find.byTooltip('Move track earlier');
      await _pumpUntil(tester, moveEarlier);
      await tester.ensureVisible(moveEarlier.last);
      await tester.tap(moveEarlier.last);
      await tester.pump();
      await _scrollTo(tester, find.textContaining('Revision 3'), delta: 260);
      await _tapVisible(tester, find.text('All playlists'));
      await _tapVisible(tester, ownPlaylist);
      await _scrollTo(tester, find.textContaining('Revision 3'));
      await _returnHome(tester);

      // Owner sees the real DemoProvider device and prepared grant.
      await _openHomeFeature(tester, const Key('home-control'));
      await _pumpUntil(tester, find.byKey(Key('control-device-$_deviceId')));
      await _scrollTo(tester, find.byKey(Key('grant-$_grantId')));
      await _returnHome(tester);

      // Switch through the real Account UI to a second healthy endpoint. This
      // destroys the old authenticated service/socket composition and signs out.
      await _tapVisible(tester, find.text('Account').last);
      await _tapVisible(tester, find.text('Backend settings'));
      final backendUrlField = find.byKey(const Key('backend-url'));
      await _pumpUntil(tester, backendUrlField);
      await tester.enterText(backendUrlField, _backendB);
      await _tapVisible(tester, find.text('Check connection'));
      await _pumpUntil(tester, find.textContaining('music-room-api'));
      await _tapVisible(tester, find.text('Use this backend'));
      await _pumpUntil(tester, find.text('Change backend?'));
      await _tapVisible(tester, find.text('Change and sign out'));
      await _pumpUntil(tester, find.byKey(const Key('login-button')));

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
      await _openHomeFeature(tester, const Key('home-control'));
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
        find.byKey(const Key('login-button')),
        timeout: const Duration(seconds: 30),
        reason:
            'Server-side exact-session revocation did not sign out Android.',
      );
      expect(await storage.readSession(), isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byKey(const Key('login-button')), findsOneWidget);
      evidenceRealtime.dispose();
    },
    // Local invocations without the mode-0600 setup output skip cleanly. CI and
    // evaluator runs provide every value through --dart-define-from-file.
    skip: !configured,
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
