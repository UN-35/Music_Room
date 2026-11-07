import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/app/authenticated_scaffold.dart';
import 'package:music_room/src/app/home_dashboard.dart';
import 'package:music_room/src/app/music_room_bottom_bar.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';
import 'package:music_room/src/control/control_api.dart';
import 'package:music_room/src/control/control_realtime.dart';
import 'package:music_room/src/control/control_screen.dart';
import 'package:music_room/src/ui/music_room_ui.dart';

class _FakeControlApi implements ControlClient {
  List<Map<String, Object?>> deviceRows = <Map<String, Object?>>[];
  List<Map<String, Object?>> issuedRows = <Map<String, Object?>>[];
  List<Map<String, Object?>> sharedRows = <Map<String, Object?>>[];
  List<Map<String, Object?>> commandRows = <Map<String, Object?>>[];
  List<Map<String, Object?>> trackRows = <Map<String, Object?>>[];
  final List<Map<String, Object?>> createdGrants = <Map<String, Object?>>[];
  final List<Map<String, Object?>> updatedGrants = <Map<String, Object?>>[];
  final List<String> revokedGrants = <String>[];
  final List<Map<String, Object?>> submitted = <Map<String, Object?>>[];
  int deviceLoads = 0;
  Completer<void>? devicesGate;
  bool failDevices = false;
  String submittedStatus = 'succeeded';
  Completer<void>? submissionGate;
  Object? submissionError;
  final List<String> trackLoads = [];
  bool failTrackDetails = false;

  @override
  Future<Map<String, Object?>> track(String id) async {
    trackLoads.add(id);
    if (failTrackDetails) throw StateError('Catalog unavailable');
    return {
      'id': id,
      'title': id == 'track-bedroom' ? 'Bedroom Song' : 'Blue Hour',
      'artists': ['Demo Artist'],
      'durationMs': 210000,
    };
  }

  Map<String, Object?>? livePlayback;
  bool failPlayback = false;
  Object? playbackFailure;
  final List<String> playbackLoads = [];

  @override
  Future<Map<String, Object?>> playback(String deviceId) async {
    playbackLoads.add(deviceId);
    if (playbackFailure != null) throw playbackFailure!;
    if (failPlayback) throw StateError('Provider unavailable');
    return livePlayback ??
        deviceRows.firstWhere((row) => row['id'] == deviceId);
  }

  @override
  Future<List<Map<String, Object?>>> devices() async {
    deviceLoads += 1;
    await devicesGate?.future;
    if (failDevices) throw StateError('Provider unavailable');
    return deviceRows;
  }

  @override
  Future<List<Map<String, Object?>>> history({String? deviceId}) async =>
      commandRows;

  @override
  Future<List<Map<String, Object?>>> issuedGrants() async => issuedRows;

  @override
  Future<List<Map<String, Object?>>> searchTracks(String query) async =>
      trackRows;

  @override
  Future<List<Map<String, Object?>>> sharedGrants() async => sharedRows;

  @override
  Future<Map<String, Object?>> createGrant({
    required String deviceId,
    required String granteeUserId,
    required List<String> permissions,
    String? expiresAt,
  }) async {
    final row = <String, Object?>{
      'id': 'new-grant',
      'deviceId': deviceId,
      'granteeUserId': granteeUserId,
      'permissions': permissions,
      'expiresAt': expiresAt,
    };
    createdGrants.add(row);
    issuedRows = <Map<String, Object?>>[
      ...issuedRows,
      {...row, 'active': true},
    ];
    return row;
  }

  @override
  Future<void> revokeGrant(String grantId) async {
    revokedGrants.add(grantId);
    issuedRows = issuedRows
        .map((row) => row['id'] == grantId ? {...row, 'active': false} : row)
        .toList();
  }

  @override
  Future<Map<String, Object?>> submitCommand({
    required String deviceId,
    required String type,
    required String clientMutationId,
    String? grantId,
    String? trackId,
    String? playlistId,
    int? value,
  }) async {
    final row = <String, Object?>{
      'id': 'submitted-${submitted.length}',
      'deviceId': deviceId,
      'commandType': type,
      'clientMutationId': clientMutationId,
      'grantId': grantId,
      'trackId': trackId,
      'playlistId': ?playlistId,
      'value': value,
      'sequence': submitted.length + 1,
      'status': submittedStatus,
    };
    submitted.add(row);
    commandRows = <Map<String, Object?>>[row, ...commandRows];
    await submissionGate?.future;
    if (submissionError != null) throw submissionError!;
    return row;
  }

  @override
  Future<Map<String, Object?>> updateGrant(
    String grantId, {
    required List<String> permissions,
    String? expiresAt,
  }) async {
    final row = <String, Object?>{
      'id': grantId,
      'permissions': permissions,
      'expiresAt': expiresAt,
    };
    updatedGrants.add(row);
    issuedRows = issuedRows
        .map((grant) => grant['id'] == grantId ? {...grant, ...row} : grant)
        .toList();
    return row;
  }
}

class _FakeRealtime implements ControlRealtimeClient {
  FutureOr<void> Function(Map<String, Object?>? event)? listener;
  void Function(RealtimeViewState state)? statusListener;

  @override
  void connect(
    FutureOr<void> Function(Map<String, Object?>? event) onChanged, {
    void Function(RealtimeViewState state)? onStatus,
  }) {
    listener = onChanged;
    statusListener = onStatus;
    onStatus?.call(RealtimeViewState.connected);
  }

  Future<void> emit(Map<String, Object?>? event) async {
    await listener?.call(event);
  }

  @override
  void dispose() {}
}

Map<String, Object?> _device({
  String role = 'owner',
  List<String> permissions = controlPermissions,
}) => <String, Object?>{
  'id': 'device-id',
  'ownerUserId': 'owner-id',
  'providerConnectionId': 'connection-id',
  'provider': 'demo',
  'displayName': 'Living room',
  'deviceType': 'speaker',
  'isAvailable': true,
  'canPlay': true,
  'playbackStatus': 'playing',
  'canonicalTrackId': 'track-current',
  'positionMs': 1200,
  'role': role,
  'permissions': permissions,
  if (role == 'grantee') 'grantId': 'grant-id',
};

final _friends = <Map<String, Object?>>[
  <String, Object?>{
    'otherUserId': 'friend-id',
    'user': <String, Object?>{
      'public': <String, Object?>{'displayName': 'Ari'},
    },
  },
];

Future<void> _pump(
  WidgetTester tester,
  _FakeControlApi api, {
  _FakeRealtime? realtime,
  bool playbackOnly = false,
  VoidCallback? onOpenDevices,
  AcceptedFriendsLoader? loadPlaylists,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ControlScreen(
        api: api,
        currentUserId: 'owner-id',
        loadFriends: () async => _friends,
        realtime: realtime,
        playbackOnly: playbackOnly,
        onOpenDevices: onOpenDevices,
        loadPlaylists: loadPlaylists,
      ),
    ),
  );
  if (playbackOnly) {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  } else {
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'refresh immediately reflects device availability after provider resync',
    (tester) async {
      final api = _FakeControlApi()
        ..deviceRows = [
          {..._device(), 'isAvailable': false},
        ];
      final key = GlobalKey<ControlScreenState>();
      await tester.pumpWidget(
        MaterialApp(
          home: ControlScreen(
            key: key,
            api: api,
            currentUserId: 'owner-id',
            loadFriends: () async => [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Unavailable'), findsOneWidget);
      api.deviceRows = [_device()];
      final previousLoads = api.deviceLoads;
      await key.currentState!.refresh();
      await tester.pump();
      expect(api.deviceLoads, previousLoads + 1);
      expect(find.textContaining('Unavailable'), findsNothing);
      expect(find.text('playing · demo'), findsOneWidget);
    },
  );

  testWidgets(
    'hides saved device status on entry refresh and after refresh failure',
    (tester) async {
      final api = _FakeControlApi()..deviceRows = [_device()];
      final key = GlobalKey<ControlScreenState>();
      await tester.pumpWidget(
        MaterialApp(
          home: ControlScreen(
            key: key,
            api: api,
            currentUserId: 'owner-id',
            loadFriends: () async => [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('playing · demo'), findsOneWidget);

      api.devicesGate = Completer<void>();
      api.failDevices = true;
      final refresh = key.currentState!.refresh();
      await tester.pump();
      expect(find.byKey(const Key('devices-skeleton')), findsOneWidget);
      expect(find.text('playing · demo'), findsNothing);

      api.devicesGate!.complete();
      await refresh;
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('control-error')), findsOneWidget);
      expect(find.text('playing · demo'), findsNothing);
      expect(
        find.text('No controllable devices are currently available.'),
        findsNothing,
      );
    },
  );

  for (final playbackOnly in [true, false]) {
    testWidgets(
      'shows ${playbackOnly ? 'Home' : 'Devices'} skeleton while initial data loads',
      (tester) async {
        final gate = Completer<void>();
        final api = _FakeControlApi()..devicesGate = gate;
        await tester.pumpWidget(
          MaterialApp(
            home: ControlScreen(
              api: api,
              currentUserId: 'owner-id',
              loadFriends: () async => [],
              playbackOnly: playbackOnly,
            ),
          ),
        );
        await tester.pump();
        expect(
          find.byKey(Key(playbackOnly ? 'home-skeleton' : 'devices-skeleton')),
          findsOneWidget,
        );
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.byType(MusicRoomSkeleton), findsNothing);
      },
    );
  }

  for (final hasDevice in [true, false]) {
    testWidgets(
      'Home search opens with ${hasDevice ? 'an offline device' : 'no device'}',
      (tester) async {
        final api = _FakeControlApi()
          ..deviceRows = hasDevice
              ? [
                  {
                    ..._device(),
                    'isAvailable': false,
                    'canPlay': false,
                    'playbackStatus': 'stopped',
                  },
                ]
              : []
          ..trackRows = [
            {
              'id': 'found-track',
              'title': 'Found song',
              'artists': ['Artist'],
            },
          ];
        var openedDevices = false;
        await _pump(
          tester,
          api,
          playbackOnly: true,
          onOpenDevices: () => openedDevices = true,
        );
        final search = find.byKey(const Key('search-playback-track'));
        expect(tester.widget<TextField>(search).enabled, isNot(false));
        await tester.tap(search);
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        final query = tester.widget<TextField>(
          find.byKey(const Key('control-track-query')),
        );
        expect(query.enabled, isFalse);
        expect(query.autofocus, isFalse);
        expect(find.text('Current device unavailable'), findsOneWidget);
        expect(find.text('Found song'), findsNothing);
        await tester.tap(find.byKey(const Key('search-select-device')));
        await tester.pumpAndSettle();
        expect(openedDevices, isTrue);
        expect(find.byType(BottomSheet), findsNothing);
      },
    );
  }

  testWidgets(
    'a pending command does not flash a transient playback refresh error',
    (tester) async {
      final api = _FakeControlApi()
        ..submittedStatus = 'pending'
        ..deviceRows = [
          {
            ..._device(permissions: ['next']),
            'playbackStatus': 'paused',
          },
        ];
      await _pump(tester, api, playbackOnly: true);
      api.playbackFailure = const ApiFailure(
        code: 'CONTROL_PLAYBACK_UNAVAILABLE',
        message: 'State refresh failed',
        statusCode: 503,
      );
      await tester.tap(find.byKey(const Key('control-next-device-id')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('control-error')), findsNothing);
      expect(
        find.byKey(const Key('control-loading-next-device-id')),
        findsOneWidget,
      );
      api.commandRows = [
        {
          ...api.submitted.single,
          'status': 'failed',
          'providerErrorCode': 'unavailable',
        },
      ];
      api.playbackFailure = null;
      await tester
          .state<ControlScreenState>(find.byType(ControlScreen))
          .refresh();
      await tester.pump();
      expect(
        find.text('The music provider is temporarily unavailable.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Home queues a saved playlist with one queue command', (
    tester,
  ) async {
    final api = _FakeControlApi()
      ..deviceRows = [
        {
          ..._device(permissions: ['queue']),
          'playbackStatus': 'paused',
        },
      ];
    await _pump(
      tester,
      api,
      playbackOnly: true,
      loadPlaylists: () async => [
        {'id': 'playlist-id', 'title': 'Evening mix'},
        {'id': 'other-playlist', 'title': 'Morning mix'},
      ],
    );
    await tester.tap(find.byKey(const Key('control-queue-device-id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('control-track-query')),
      'Evening',
    );
    await tester.pump();
    expect(find.text('Morning mix'), findsNothing);
    await tester.tap(find.byKey(const Key('queue-playlist-playlist-id')));
    await tester.pumpAndSettle();
    expect(api.submitted, hasLength(1));
    expect(api.submitted.single, containsPair('commandType', 'queue'));
    expect(api.submitted.single, containsPair('playlistId', 'playlist-id'));
    expect(api.submitted.single['trackId'], isNull);
  });

  testWidgets(
    'Home shows track metadata with a separate search bar above playback controls',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _FakeControlApi()..deviceRows = [_device()];
      await tester.pumpWidget(
        MaterialApp(
          theme: MusicRoomTheme.dark(),
          home: Scaffold(
            appBar: AppBar(
              title: const Text('Home'),
              actions: [
                MusicRoomAvatarButton(onPressed: () {}),
                const SizedBox(width: 12),
              ],
            ),
            body: HomeDashboard(
              playbackControls: ControlScreen(
                api: api,
                currentUserId: 'owner-id',
                loadFriends: () async => [],
                showAppBar: false,
                playbackOnly: true,
              ),
            ),
            bottomNavigationBar: MusicRoomBottomBar(
              selectedIndex: 0,
              onSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('home-dashboard')), findsOneWidget);
      expect(find.byKey(const Key('choose-playback-device')), findsNothing);
      expect(find.byKey(const Key('control-command-activity')), findsNothing);
      expect(find.byKey(const Key('live-device-state')), findsNothing);
      expect(find.text('Available events'), findsNothing);
      expect(find.text('Device grants'), findsNothing);
      expect(find.text('Playback devices'), findsNothing);
      expect(
        tester.getTopLeft(find.byKey(const Key('selected-playback-device'))).dy,
        lessThan(
          tester
              .getTopLeft(find.byKey(const Key('control-pause-device-id')))
              .dy,
        ),
      );
      await tester.tap(find.byKey(const Key('control-pause-device-id')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.submitted.single['commandType'], 'pause');
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/home.png'),
      );
      await tester.tap(find.byKey(const Key('home-player-artwork')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Choose a device'), findsNothing);
      expect(find.byIcon(Icons.music_note_rounded), findsNothing);
      expect(find.text('Blue Hour'), findsOneWidget);
      expect(find.text('Demo Artist'), findsOneWidget);
      expect(find.text('3:30'), findsOneWidget);
      expect(find.text('UP NEXT'), findsOneWidget);
      expect(find.text('Playing in Living room'), findsOneWidget);
      expect(find.text('Living room'), findsNothing);
      expect(find.text('Search songs or artists'), findsOneWidget);
      expect(api.trackLoads, ['track-current']);
      expect(
        tester.getTopLeft(find.byKey(const Key('search-playback-track'))).dy,
        lessThan(
          tester
              .getTopLeft(find.byKey(const Key('selected-playback-device')))
              .dy,
        ),
      );
    },
  );

  testWidgets(
    'device selection is shared with Home and stopped playback resumes',
    (tester) async {
      final api = _FakeControlApi()
        ..deviceRows = [
          _device(),
          {
            ..._device(),
            'id': 'second-device',
            'displayName': 'Bedroom',
            'canonicalTrackId': 'track-bedroom',
            'playbackStatus': 'stopped',
          },
        ];
      final selection = ValueNotifier<String?>(null);
      addTearDown(selection.dispose);
      var index = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: MusicRoomTheme.dark(),
          home: StatefulBuilder(
            builder: (context, update) => Scaffold(
              body: IndexedStack(
                index: index,
                children: [
                  ControlScreen(
                    api: api,
                    currentUserId: 'owner-id',
                    loadFriends: () async => [],
                    selectedDevice: selection,
                    playbackOnly: true,
                  ),
                  ControlScreen(
                    api: api,
                    currentUserId: 'owner-id',
                    loadFriends: () async => [],
                    selectedDevice: selection,
                  ),
                ],
              ),
              bottomNavigationBar: TextButton(
                onPressed: () => update(() => index = 1 - index),
                child: const Text('Switch view'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Switch view'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('control-device-second-device')));
      await tester.pumpAndSettle();
      expect(selection.value, 'second-device');
      await tester.tap(find.text('Switch view'));
      await tester.pumpAndSettle();
      expect(find.text('Bedroom Song'), findsOneWidget);
      expect(find.text('Bedroom'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == 'Playback stopped',
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      await tester.tap(find.byKey(const Key('control-resume-second-device')));
      await tester.pumpAndSettle();
      expect(api.submitted.single['deviceId'], 'second-device');
      expect(api.submitted.single['commandType'], 'resume');
    },
  );

  testWidgets(
    'Home clears old metadata when playback ends and handles unavailable details',
    (tester) async {
      final api = _FakeControlApi()..deviceRows = [_device()];
      final realtime = _FakeRealtime();
      await _pump(tester, api, realtime: realtime, playbackOnly: true);
      expect(find.text('Blue Hour'), findsOneWidget);
      api.deviceRows = [
        {..._device(), 'canonicalTrackId': null, 'playbackStatus': 'stopped'},
      ];
      await realtime.emit({});
      await tester.pumpAndSettle();
      expect(find.text('Blue Hour'), findsNothing);
      expect(find.text('No track playing'), findsOneWidget);
      expect(find.text('Search for a song to get started'), findsOneWidget);
      api.failTrackDetails = true;
      api.deviceRows = [
        {
          ..._device(),
          'canonicalTrackId': 'unknown-track',
          'playbackStatus': 'paused',
        },
      ];
      await realtime.emit({});
      await tester.pumpAndSettle();
      expect(find.text('Track details unavailable'), findsOneWidget);
      expect(find.text('Demo Artist'), findsNothing);
      expect(find.byKey(const Key('control-resume-device-id')), findsOneWidget);
    },
  );

  testWidgets('waits for saved selection before choosing a default device', (
    tester,
  ) async {
    final api = _FakeControlApi()
      ..deviceRows = [
        _device(),
        {
          ..._device(),
          'id': 'saved-device',
          'canonicalTrackId': 'track-bedroom',
          'playbackStatus': 'paused',
        },
      ];
    final selection = ValueNotifier<String?>(null);
    final restored = Completer<void>();
    addTearDown(selection.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ControlScreen(
          api: api,
          currentUserId: 'owner-id',
          loadFriends: () async => [],
          selectedDevice: selection,
          restoreSelection: restored.future,
          playbackOnly: true,
        ),
      ),
    );
    await tester.pump();
    expect(api.deviceLoads, 0);
    expect(selection.value, isNull);
    selection.value = 'saved-device';
    restored.complete();
    await tester.pumpAndSettle();
    expect(selection.value, 'saved-device');
    expect(find.text('Bedroom Song'), findsOneWidget);
    expect(find.text('Blue Hour'), findsNothing);
    await tester.tap(find.byKey(const Key('control-resume-saved-device')));
    await tester.pumpAndSettle();
    expect(api.submitted.single['deviceId'], 'saved-device');
  });

  testWidgets(
    'Home polls live playback instead of showing the saved device snapshot',
    (tester) async {
      final api = _FakeControlApi()
        ..deviceRows = [
          {..._device(), 'playbackStatus': 'stopped', 'canonicalTrackId': null},
        ]
        ..livePlayback = {
          ..._device(),
          'playbackStatus': 'paused',
          'canonicalTrackId': 'external-track',
          'track': {
            'id': 'external-track',
            'title': 'External song',
            'artists': ['Live artist'],
            'durationMs': 180000,
          },
        };
      await _pump(tester, api, playbackOnly: true);
      expect(find.text('External song'), findsOneWidget);
      expect(find.text('Live artist'), findsOneWidget);
      expect(find.text('3:00'), findsOneWidget);
      expect(api.trackLoads, isEmpty);
      expect(api.playbackLoads.toSet(), {'device-id'});
      api.livePlayback = {
        ..._device(),
        'canonicalTrackId': 'second-live-track',
        'playbackStatus': 'playing',
        'track': {
          'id': 'second-live-track',
          'title': 'Next song',
          'artists': ['Next artist'],
        },
      };
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(find.text('Next song'), findsOneWidget);
      expect(find.text('External song'), findsNothing);
      expect(find.byKey(const Key('control-pause-device-id')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('control-pause-device-id')),
          matching: find.byIcon(Icons.pause_rounded),
        ),
        findsOneWidget,
      );
      api.failPlayback = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Playback unavailable'), findsOneWidget);
      expect(find.text('Next song'), findsNothing);
    },
  );

  testWidgets(
    'historical command failures do not override healthy live playback',
    (tester) async {
      final api = _FakeControlApi()
        ..deviceRows = [_device()]
        ..commandRows = [
          {
            'id': 'old-failure',
            'deviceId': 'device-id',
            'commandType': 'resume',
            'status': 'failed',
            'providerErrorCode': 'unavailable',
          },
        ];
      await _pump(tester, api, playbackOnly: true);
      expect(find.byKey(const Key('control-error')), findsNothing);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const Key('control-pause-device-id')),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'successful live refresh clears a current provider error and restores controls',
    (tester) async {
      final api = _FakeControlApi()
        ..deviceRows = [
          {..._device(), 'playbackStatus': 'paused'},
        ]
        ..submittedStatus = 'failed';
      final realtime = _FakeRealtime();
      await _pump(tester, api, realtime: realtime, playbackOnly: true);
      await tester.tap(find.byKey(const Key('control-resume-device-id')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('control-error')), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const Key('control-resume-device-id')),
            )
            .onPressed,
        isNull,
      );
      // The same failed command remains in history, but live playback is healthy.
      api.livePlayback = {..._device(), 'playbackStatus': 'playing'};
      await realtime.emit({});
      await tester.pump();
      expect(find.byKey(const Key('control-error')), findsNothing);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const Key('control-pause-device-id')),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  for (final terminalStatus in ['succeeded', 'failed']) {
    testWidgets(
      'clicked playback icon stays loading until command $terminalStatus',
      (tester) async {
        final api = _FakeControlApi()
          ..deviceRows = [_device()]
          ..submittedStatus = 'pending'
          ..submissionGate = Completer<void>();
        final realtime = _FakeRealtime();
        await _pump(tester, api, realtime: realtime, playbackOnly: true);
        await tester.tap(find.byKey(const Key('control-pause-device-id')));
        await tester.pump();
        final spinner = find.byKey(
          const Key('control-loading-pause-device-id'),
        );
        expect(spinner, findsOneWidget);
        expect(
          tester
              .widget<IconButton>(
                find.byKey(const Key('control-pause-device-id')),
              )
              .onPressed,
          isNull,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('control-next-device-id')),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsNothing,
        );
        realtime.statusListener?.call(RealtimeViewState.syncing);
        await tester.pump();
        expect(find.byType(RealtimeStatusBanner), findsNothing);
        api.submissionGate!.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(spinner, findsOneWidget);
        api.commandRows = [
          {...api.commandRows.first, 'status': 'processing'},
        ];
        api.livePlayback = {..._device(), 'playbackStatus': 'paused'};
        await realtime.emit({});
        await tester.pump();
        expect(spinner, findsOneWidget);
        expect(find.byKey(const Key('control-resume-device-id')), findsNothing);
        api.commandRows = [
          {
            ...api.commandRows.first,
            'status': terminalStatus,
            'providerErrorCode': terminalStatus == 'failed'
                ? 'unavailable'
                : null,
          },
        ];
        await realtime.emit({});
        await tester.pumpAndSettle();
        expect(spinner, findsNothing);
        expect(
          find.byKey(const Key('control-resume-device-id')),
          findsOneWidget,
        );
        if (terminalStatus == 'failed') {
          expect(
            find.text('The music provider is temporarily unavailable.'),
            findsOneWidget,
          );
          final button = find.byKey(const Key('control-resume-device-id'));
          expect(tester.widget<IconButton>(button).onPressed, isNull);
          expect(
            find.descendant(
              of: button,
              matching: find.byIcon(Icons.pause_rounded),
            ),
            findsOneWidget,
          );
        }
      },
    );
  }

  testWidgets('failed command request clears inline loading and allows retry', (
    tester,
  ) async {
    final api = _FakeControlApi()
      ..deviceRows = [
        {..._device(), 'playbackStatus': 'paused'},
      ]
      ..submissionError = StateError('Request failed');
    await _pump(tester, api, playbackOnly: true);
    await tester.tap(find.byKey(const Key('control-resume-device-id')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('control-loading-resume-device-id')),
      findsNothing,
    );
    expect(find.byKey(const Key('retry-command')), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('control-resume-device-id')))
          .onPressed,
      isNull,
    );
  });

  testWidgets(
    'redesigned player uses live volume and next-track metadata and seeks',
    (tester) async {
      final api = _FakeControlApi()
        ..deviceRows = [_device()]
        ..livePlayback = {
          ..._device(),
          'playbackStatus': 'paused',
          'positionMs': 84000,
          'volumePercent': 58,
          'shuffleEnabled': true,
          'repeatMode': 'track',
          'track': {
            'id': 'track-current',
            'title': 'Ya Hit',
            'artists': ['Drake', 'Travis Scott'],
            'durationMs': 192000,
          },
          'nextTrack': {
            'id': 'up-next',
            'title': 'Sicko Mode',
            'artists': ['Travis Scott'],
          },
        };
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _pump(tester, api, playbackOnly: true);
      expect(tester.takeException(), isNull);
      expect(find.text('Sicko Mode · Travis Scott'), findsOneWidget);
      expect(find.text('1:24'), findsOneWidget);
      expect(find.text('3:12'), findsOneWidget);
      expect(
        tester
            .widget<Slider>(find.byKey(const Key('control-volume-device-id')))
            .value,
        58,
      );
      await tester.ensureVisible(
        find.byKey(const Key('control-seek-10-device-id')),
      );
      await tester.tap(find.byKey(const Key('control-seek-10-device-id')));
      await tester.pumpAndSettle();
      expect(api.submitted.single['commandType'], 'seek');
      expect(api.submitted.single['value'], 94000);
      await tester.ensureVisible(find.byKey(const Key('home-up-next-action')));
      await tester.tap(find.byKey(const Key('home-up-next-action')));
      await tester.pumpAndSettle();
      expect(api.submitted.last['commandType'], 'next');
    },
  );

  testWidgets('owner creates a grant with exact permission selection', (
    tester,
  ) async {
    final api = _FakeControlApi()..deviceRows = [_device()];
    await _pump(tester, api);

    await tester.tap(find.byKey(const Key('create-grant')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('grant-friend')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ari').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('permission-play')));
    await tester.tap(find.byKey(const Key('permission-next')));
    await tester.tap(find.byKey(const Key('save-grant')));
    await tester.pumpAndSettle();

    expect(api.createdGrants, hasLength(1));
    expect(
      api.createdGrants.single['permissions'],
      containsAll(<String>['pause', 'play', 'next']),
    );
    expect(api.createdGrants.single['granteeUserId'], 'friend-id');
  });

  testWidgets('owner sees expiry, updates permissions, and revokes grant', (
    tester,
  ) async {
    final api = _FakeControlApi()
      ..deviceRows = [_device()]
      ..issuedRows = <Map<String, Object?>>[
        <String, Object?>{
          'id': 'grant-id',
          'deviceId': 'device-id',
          'granteeUserId': 'friend-id',
          'permissions': <String>['pause'],
          'expiresAt': '2026-12-01T23:59:00.000Z',
          'active': true,
        },
      ];
    await _pump(tester, api);

    expect(find.textContaining('2026-12-01'), findsOneWidget);
    await tester.tap(find.byTooltip('Update grant'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('permission-resume')));
    await tester.tap(find.byKey(const Key('save-grant')));
    await tester.pumpAndSettle();
    expect(api.updatedGrants.single['permissions'], contains('resume'));

    await tester.tap(find.byKey(const Key('revoke-grant-id')));
    await tester.pumpAndSettle();
    expect(api.revokedGrants, ['grant-id']);
    expect(find.textContaining('Unavailable/revoked'), findsOneWidget);
  });

  testWidgets(
    'grantee sees only permitted controls and plays canonical track',
    (tester) async {
      final api = _FakeControlApi()
        ..deviceRows = [
          _device(role: 'grantee', permissions: <String>['play', 'pause']),
        ]
        ..trackRows = <Map<String, Object?>>[
          <String, Object?>{
            'id': 'canonical-track-id',
            'title': 'Blue Hour',
            'artists': <String>['Demo Artist'],
          },
        ];
      await _pump(tester, api, playbackOnly: true);

      final next = tester.widget<IconButton>(
        find.byKey(const Key('control-next-device-id')),
      );
      expect(next.onPressed, isNull);
      await tester.tap(find.byKey(const Key('control-pause-device-id')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.submitted.single['commandType'], 'pause');
      expect(api.submitted.single['grantId'], 'grant-id');

      await tester.tap(find.byKey(const Key('search-playback-track')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(
        find.byKey(const Key('control-track-query')),
        'Blue',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(
        find.byKey(const Key('control-track-canonical-track-id')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.submitted.last['trackId'], 'canonical-track-id');
    },
  );

  testWidgets('Devices does not show command activity', (tester) async {
    final api = _FakeControlApi()..deviceRows = [_device()];
    await _pump(tester, api);
    expect(find.byKey(const Key('control-command-activity')), findsNothing);
    expect(find.text('Command activity'), findsNothing);
    expect(find.text('Playback devices'), findsOneWidget);
  });

  testWidgets('revocation or block event removes stale controls while open', (
    tester,
  ) async {
    final api = _FakeControlApi()
      ..deviceRows = [
        _device(role: 'grantee', permissions: <String>['pause']),
      ]
      ..sharedRows = <Map<String, Object?>>[
        <String, Object?>{
          'id': 'grant-id',
          'deviceId': 'device-id',
          'active': true,
        },
      ];
    final realtime = _FakeRealtime();
    await _pump(tester, api, realtime: realtime);
    expect(find.byKey(const Key('control-device-device-id')), findsOneWidget);

    api
      ..deviceRows = <Map<String, Object?>>[]
      ..sharedRows = <Map<String, Object?>>[
        <String, Object?>{
          'id': 'grant-id',
          'deviceId': 'device-id',
          'active': false,
        },
      ];
    await realtime.emit(<String, Object?>{
      'eventId': 'revoked-event',
      'reason': 'blocked',
    });
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('control-device-device-id')), findsNothing);
    expect(find.byKey(const Key('shared-access-unavailable')), findsOneWidget);
  });

  testWidgets('reconnect hint resyncs authoritative REST state', (
    tester,
  ) async {
    final api = _FakeControlApi()..deviceRows = [_device()];
    final realtime = _FakeRealtime();
    await _pump(tester, api, realtime: realtime);
    final before = api.deviceLoads;

    await realtime.emit(null);
    await tester.pumpAndSettle();

    expect(api.deviceLoads, before + 1);
  });
}
