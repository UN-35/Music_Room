import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/playlists/playlist_api.dart';
import 'package:music_room/src/social/social_api.dart';
import 'package:music_room/src/ui/app_colors.dart';
import 'package:music_room/src/ui/music_room_ui.dart';
import 'package:music_room/src/vote_events/vote_events_api.dart';
import 'package:music_room/src/vote_events/vote_events_screen.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {};
}

void main() {
  for (final duringCreation in [false, true]) {
    testWidgets(
      'playlist seeds event ${duringCreation ? 'at creation' : 'from empty queue'} and votes change color',
      (tester) async {
        final suggestions = <Map<String, Object?>>[];
        final voted = <String>{};
        var advances = 0;
        final client = MockClient((request) async {
          final path = request.url.path;
          Object response = <Object?>[];
          if (path == '/v1/playlists/mine') {
            response = [
              {'id': 'playlist-1', 'title': 'Evening mix'},
            ];
          } else if (path == '/v1/playlists/playlist-1') {
            response = {
              'items': [
                {'canonicalTrackId': 'track-1'},
                {'canonicalTrackId': 'track-2'},
              ],
            };
          } else if (path == '/v1/vote-events') {
            if (request.method == 'POST') {
              response = {
                'id': 'event-1',
                'title': 'Listening party',
                'hostUserId': 'host',
              };
            } else {
              response = [
                {
                  'id': 'event-1',
                  'title': 'Listening party',
                  'hostUserId': 'host',
                },
              ];
            }
          } else if (path == '/v1/vote-events/event-1') {
            response = {
              'id': 'event-1',
              'title': 'Listening party',
              'hostUserId': 'host',
            };
          } else if (path.endsWith('/advance')) {
            advances++;
            response = {'advanceId': 'advance-1'};
          } else if (path.endsWith('/queue')) {
            response = {
              'suggestions': suggestions,
              'playbackStatus': 'succeeded',
            };
          } else if (path.endsWith('/suggestions')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final id = body['canonicalTrackId'] as String;
            suggestions.add({
              'id': id,
              'canonicalTrackId': id,
              'title': id,
              'voteCount': 0,
              'hasVoted': false,
            });
            response = suggestions.last;
          } else if (path.endsWith('/votes')) {
            final id = request.url.pathSegments[4];
            voted.add(id);
            final item = suggestions.firstWhere((item) => item['id'] == id);
            item['hasVoted'] = true;
            item['voteCount'] = 1;
            response = item;
          }
          return http.Response(jsonEncode(response), 200);
        });
        final baseUrl = Uri.parse('https://fixture.music-room.test');
        final metadata = _Metadata();
        final events = VoteEventsApi(
          baseUrl,
          metadata,
          accessToken: () => 'token',
          refreshSession: () async => throw StateError('refresh'),
          invalidateSession: () async {},
          client: client,
        );
        final playlists = PlaylistApi(
          baseUrl,
          metadata,
          accessToken: () => 'token',
          refreshSession: () async => throw StateError('refresh'),
          invalidateSession: () async {},
          client: client,
        );
        AppColors.useLight = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: MusicRoomTheme.dark(),
            home: VoteEventsScreen(
              api: events,
              socialApi: SocialApi(
                baseUrl,
                metadata,
                accessToken: () => 'token',
                refreshSession: () async => throw StateError('refresh'),
                invalidateSession: () async {},
                client: client,
              ),
              playlistApi: playlists,
              currentUserId: 'host',
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (duringCreation) {
          await tester.tap(find.byKey(const Key('create-event-open')));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byType(TextField).first,
            'Listening party',
          );
          await tester.tap(find.text('Empty queue'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Evening mix'));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('create-event-submit')));
        } else {
          await tester.tap(find.byKey(const Key('vote-event-event-1')));
          await tester.pumpAndSettle();
          // Suggesting is available even before the queue has tracks.
          expect(find.byKey(const Key('event-suggest-track')), findsOneWidget);
          await tester.tap(find.byKey(const Key('event-start-playlist')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Evening mix'));
        }
        await tester.pumpAndSettle();
        expect(find.text('No listeners invited yet.'), findsOneWidget);
        expect(
          find.widgetWithText(OutlinedButton, 'Find listeners'),
          findsNothing,
        );
        await tester.tap(find.byKey(const Key('event-find-listeners')));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(suggestions.length, 2);
        expect(find.byKey(const Key('event-start-playlist')), findsNothing);
        expect(find.byKey(const Key('event-suggest-track')), findsOneWidget);
        await tester.tap(find.byTooltip('Event options').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit event').last);
        await tester.pumpAndSettle();
        Finder option(String label) => find
            .ancestor(
              of: find.descendant(
                of: find.byType(BottomSheet),
                matching: find.text(label),
              ),
              matching: find.byType(InkWell),
            )
            .first;
        expect(
          tester.getSize(option('Public')).width,
          tester.getSize(option('Private')).width,
        );
        expect(
          tester.getSize(option('Everyone')).width,
          tester.getSize(option('Invited')).width,
        );
        expect(tester.getSize(option('Public')).width, greaterThan(140));
        expect(find.byType(ChoiceChip), findsNothing);
        await tester.tap(option('Private'));
        await tester.pumpAndSettle();
        await tester.tap(option('Invited'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close editor'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Playback:'), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('event-suggest-track')),
            matching: find.byIcon(Icons.music_note_rounded),
          ),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(OutlinedButton, 'Suggest a track'),
          findsNothing,
        );
        expect(
          find.widgetWithText(FilledButton, 'Advance next winner'),
          findsNothing,
        );
        expect(
          tester.getCenter(find.byKey(const Key('event-suggest-track'))).dy,
          tester.getCenter(find.byKey(const Key('event-advance'))).dy,
        );
        await tester.tap(find.byKey(const Key('event-advance')));
        await tester.pumpAndSettle();
        expect(advances, 1);
        await tester.tap(find.byKey(const Key('event-suggest-track')));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        final votes = find.byIcon(Icons.keyboard_arrow_up_rounded);
        await tester.ensureVisible(votes.first);
        expect(tester.widget<Icon>(votes.first).color, AppColors.textMuted);
        await tester.tap(votes.first);
        await tester.pumpAndSettle();
        expect(voted, {'track-1'});
        expect(
          find.byIcon(Icons.keyboard_double_arrow_up_rounded),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Icon>(find.byIcon(Icons.keyboard_double_arrow_up_rounded))
              .color,
          AppColors.accent,
        );
      },
    );
  }
}
