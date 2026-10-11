import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
  'playbackStatus': 'paused',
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
}) async {
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ControlScreen(
        api: api,
        currentUserId: 'owner-id',
        loadFriends: () async => _friends,
        realtime: realtime,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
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
      await _pump(tester, api);

      final next = tester.widget<ActionChip>(
        find.byKey(const Key('control-next-device-id')),
      );
      expect(next.onPressed, isNull);
      await tester.tap(find.byKey(const Key('control-pause-device-id')));
      await tester.pumpAndSettle();
      expect(api.submitted.single['commandType'], 'pause');
      expect(api.submitted.single['grantId'], 'grant-id');

      await tester.tap(find.byKey(const Key('control-play-device-id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('control-track-search')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('control-track-canonical-track-id')),
      );
      await tester.pumpAndSettle();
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
    expect(find.byKey(const Key('control-pause-device-id')), findsOneWidget);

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

    expect(find.byKey(const Key('control-pause-device-id')), findsNothing);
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
