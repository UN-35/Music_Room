import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/providers/provider_api.dart';
import 'package:music_room/src/ui/app_colors.dart';
import 'package:music_room/src/ui/music_room_ui.dart';
import 'package:music_room/src/vote_events/vote_events_api.dart';
import 'package:music_room/src/vote_events/vote_events_screen.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {};
}

Map<String, Object?> _track(String id, String status, int votes) => {
  'id': id,
  'canonicalTrackId': id,
  'title': 'Song $id',
  'artists': ['Artist $id'],
  'voteCount': votes,
  'hasVoted': false,
  'status': status,
};

Future<List<String>> _pumpEvent(
  WidgetTester tester, {
  required String currentUserId,
  String? playbackDeviceId = 'device-1',
  List<Map<String, Object?>>? patches,
}) async {
  final calls = <String>[];
  var autoplay = false;
  final suggestions = [_track('a', 'queued', 2), _track('b', 'queued', 1)];
  Map<String, Object?>? nowPlaying;
  Map<String, Object?> queue() => {
    'suggestions': suggestions,
    'autoplayEnabled': autoplay,
    'nowPlaying': nowPlaying,
  };
  final client = MockClient((request) async {
    final path = request.url.path;
    Object response = <Object?>[];
    if (path == '/v1/playback-devices') {
      return http.Response(
        jsonEncode([
          {'id': 'device-1', 'displayName': 'Phone', 'isAvailable': true},
          {'id': 'device-2', 'displayName': 'Speaker', 'isAvailable': true},
          {'id': 'device-3', 'displayName': 'Offline', 'isAvailable': false},
        ]),
        200,
      );
    }
    if (path == '/v1/vote-events/event-1' && request.method == 'PATCH') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      patches?.add(Map<String, Object?>.from(body));
      if (body.containsKey('playbackDeviceId')) {
        playbackDeviceId = body['playbackDeviceId'] as String?;
      }
    }
    final event = {
      'id': 'event-1',
      'title': 'Party',
      'hostUserId': 'host',
      'playbackDeviceId': playbackDeviceId,
    };
    if (path == '/v1/vote-events') {
      response = [event];
    } else if (path == '/v1/vote-events/event-1') {
      response = event;
    } else if (path.endsWith('/queue')) {
      response = queue();
    } else if (path.endsWith('/autoplay')) {
      calls.add(request.method);
      if (request.method == 'POST') {
        autoplay = true;
        suggestions.first['status'] = 'selected';
        nowPlaying = suggestions.first;
        response = {'advanceId': 'advance-1', 'queue': queue()};
      } else {
        autoplay = false;
        response = queue();
      }
    }
    return http.Response(jsonEncode(response), 200);
  });
  AppColors.useLight = false;
  final baseUrl = Uri.parse('https://fixture.music-room.test');
  await tester.pumpWidget(
    MaterialApp(
      theme: MusicRoomTheme.dark(),
      home: VoteEventsScreen(
        api: VoteEventsApi(
          Uri.parse('https://fixture.music-room.test'),
          _Metadata(),
          accessToken: () => 'token',
          refreshSession: () async => throw StateError('refresh'),
          invalidateSession: () async {},
          client: client,
        ),
        currentUserId: currentUserId,
        providerApi: ProviderApi(
          baseUrl,
          _Metadata(),
          accessToken: () => 'token',
          refreshSession: () async => throw StateError('refresh'),
          invalidateSession: () async {},
          client: client,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('vote-event-event-1')));
  await tester.pumpAndSettle();
  return calls;
}

void main() {
  testWidgets('host plays the queue live and stops it', (tester) async {
    final calls = await _pumpEvent(tester, currentUserId: 'host');
    expect(find.text('NOTHING PLAYING'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Play'), findsOneWidget);

    await tester.tap(find.byKey(const Key('event-autoplay')));
    await tester.pumpAndSettle();
    expect(calls, ['POST']);
    expect(find.text('NOW PLAYING'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('event-now-playing'))).data,
      'Song a',
    );
    expect(find.text('Live · the top-voted track plays next'), findsOneWidget);
    // The playing song left "Up next"; only the waiting one is ranked.
    expect(find.text('Song b'), findsOneWidget);
    expect(find.text('Song a'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Stop'));
    await tester.pumpAndSettle();
    expect(calls, ['POST', 'DELETE']);
    expect(find.widgetWithText(FilledButton, 'Play'), findsOneWidget);
  });

  testWidgets('Play is disabled for an event without a playback device', (
    tester,
  ) async {
    await _pumpEvent(tester, currentUserId: 'host', playbackDeviceId: null);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Play'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
    expect(
      find.text('No playback device: pick one when creating the event'),
      findsOneWidget,
    );
  });

  testWidgets('guests see playback state but no Play button', (tester) async {
    await _pumpEvent(tester, currentUserId: 'guest');
    expect(find.byKey(const Key('event-autoplay')), findsNothing);
    expect(find.text('Waiting for the host to press play'), findsOneWidget);
  });

  testWidgets('host picks a playback device in Edit event', (tester) async {
    final patches = <Map<String, Object?>>[];
    await _pumpEvent(
      tester,
      currentUserId: 'host',
      playbackDeviceId: null,
      patches: patches,
    );
    await tester.tap(find.byTooltip('Event options').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit event').last);
    await tester.pumpAndSettle();
    expect(find.text('PLAYBACK DEVICE'), findsOneWidget);
    await tester.tap(find.byKey(const Key('edit-event-device')));
    await tester.pumpAndSettle();
    // Offline devices are not offered.
    expect(find.text('Offline'), findsNothing);
    await tester.tap(find.text('Speaker').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(patches.single['playbackDeviceId'], 'device-2');
    // With a device set, Play is now enabled.
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Play'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('saving without touching the device leaves it unchanged', (
    tester,
  ) async {
    final patches = <Map<String, Object?>>[];
    await _pumpEvent(tester, currentUserId: 'host', patches: patches);
    await tester.tap(find.byTooltip('Event options').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit event').last);
    await tester.pumpAndSettle();
    expect(find.text('Phone'), findsOneWidget);
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(patches.single.containsKey('playbackDeviceId'), isFalse);
  });
}
