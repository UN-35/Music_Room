import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/app/home_dashboard.dart';
import 'package:music_room/src/app/music_room_bottom_bar.dart';
import 'package:music_room/src/control/control_api.dart';
import 'package:music_room/src/control/control_realtime.dart';
import 'package:music_room/src/control/control_screen.dart';
import 'package:music_room/src/ui/app_colors.dart';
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
  final List<String> playbackLoads = [];

  @override
  Future<Map<String, Object?>> playback(String deviceId) async {
    playbackLoads.add(deviceId);
    if (failPlayback) throw StateError('Provider unavailable');
    return livePlayback ??
        deviceRows.firstWhere((row) => row['id'] == deviceId);
  }

  @override
  Future<List<Map<String, Object?>>> devices() async {
    deviceLoads += 1;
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
    int? value,
  }) async {
    final row = <String, Object?>{
      'id': 'submitted-${submitted.length}',
      'deviceId': deviceId,
      'commandType': type,
      'clientMutationId': clientMutationId,
      'grantId': grantId,
      'trackId': trackId,
      'sequence': submitted.length + 1,
      'status': 'pending',
    };
    submitted.add(row);
    commandRows = <Map<String, Object?>>[row, ...commandRows];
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

  @override
  void connect(
    FutureOr<void> Function(Map<String, Object?>? event) onChanged, {
    void Function(RealtimeViewState state)? onStatus,
  }) {
    listener = onChanged;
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
    'Home shows track metadata with a separate search bar above playback controls',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _FakeControlApi()..deviceRows = [_device()];
      await tester.pumpWidget(
        MaterialApp(
          theme: MusicRoomTheme.dark(),
          home: Scaffold(
            appBar: AppBar(title: const Text('Home')),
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
      await tester.tap(find.byKey(const Key('selected-playback-device')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Choose a device'), findsNothing);
      expect(
        tester
            .widget<ListTile>(
              find.descendant(
                of: find.byKey(const Key('selected-playback-device')),
                matching: find.byType(ListTile),
              ),
            )
            .onTap,
        isNull,
      );
      expect(find.byIcon(Icons.music_note_rounded), findsNothing);
      expect(find.text('Blue Hour'), findsOneWidget);
      expect(find.text('Demo Artist · 3:30'), findsOneWidget);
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
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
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
      expect(find.text('Demo Artist · 3:30'), findsNothing);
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
      expect(find.text('Live artist · 3:00'), findsOneWidget);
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
      api.failPlayback = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Playback unavailable'), findsOneWidget);
      expect(find.text('Next song'), findsNothing);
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

  testWidgets('shows queued processing success and provider failure states', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _FakeControlApi()
      ..deviceRows = [_device()]
      ..commandRows = <Map<String, Object?>>[
        for (final entry in <(String, String?)>[
          ('pending', null),
          ('processing', null),
          ('succeeded', null),
          ('failed', 'worker_lease_expired'),
        ])
          <String, Object?>{
            'id': entry.$1,
            'deviceId': 'device-id',
            'commandType': 'pause',
            'sequence': 1,
            'status': entry.$1,
            'providerErrorCode': entry.$2,
          },
      ];
    await _pump(tester, api);

    await tester.ensureVisible(
      find.byKey(const Key('control-command-activity')),
    );
    await tester.tap(find.byKey(const Key('control-command-activity')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor,
      AppColors.surface,
    );
    expect(find.textContaining('Queued'), findsOneWidget);
    expect(find.textContaining('Processing'), findsOneWidget);
    expect(find.textContaining('Succeeded'), findsOneWidget);
    expect(find.textContaining('Failed'), findsOneWidget);
    expect(
      find.textContaining(
        "couldn't confirm whether that playback command completed",
      ),
      findsOneWidget,
    );
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/control_activity.png'),
    );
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
