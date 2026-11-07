import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/playlists/playlist_api.dart';
import 'package:music_room/src/playlists/playlist_screen.dart';
import 'package:music_room/src/vote_events/vote_events_api.dart';
import 'package:music_room/src/vote_events/vote_events_screen.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {};
}

void main() {
  for (final playlists in [true, false]) {
    testWidgets(
      '${playlists ? 'Playlists' : 'Events'} shows skeleton until data arrives',
      (tester) async {
        final gate = Completer<void>();
        final client = MockClient((_) async {
          await gate.future;
          return http.Response('[]', 200);
        });
        final base = Uri.parse('https://music-room.test');
        final screen = playlists
            ? PlaylistScreen(
                api: PlaylistApi(
                  base,
                  _Metadata(),
                  accessToken: () => 'token',
                  refreshSession: () async => throw StateError('refresh'),
                  invalidateSession: () async {},
                  client: client,
                ),
                currentUserId: 'user',
              )
            : VoteEventsScreen(
                api: VoteEventsApi(
                  base,
                  _Metadata(),
                  accessToken: () => 'token',
                  refreshSession: () async => throw StateError('refresh'),
                  invalidateSession: () async {},
                  client: client,
                ),
                currentUserId: 'user',
              );
        await tester.pumpWidget(MaterialApp(home: screen));
        await tester.pump();
        final placeholder = find.byKey(
          Key(playlists ? 'playlists-skeleton' : 'events-skeleton'),
        );
        expect(placeholder, findsOneWidget);
        gate.complete();
        await tester.pumpAndSettle();
        expect(placeholder, findsNothing);
      },
    );
  }
}
