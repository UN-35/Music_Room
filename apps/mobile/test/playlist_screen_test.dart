import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/playlists/playlist_api.dart';
import 'package:music_room/src/playlists/playlist_screen.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => <String, String>{
    'x-installation-id': 'playlist-screen-test',
    'x-client-platform': 'android',
    'x-client-device': 'test',
    'x-client-app-version': 'test',
  };
}

void main() {
  testWidgets('uses a phone-width list-to-editor workflow', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final playlist = <String, Object?>{
      'id': 'playlist-id',
      'ownerUserId': 'owner-id',
      'title': 'Road trip',
      'description': 'Songs for the highway',
      'visibility': 'public',
      'editPolicy': 'everyone',
      'canEdit': true,
      'currentRevision': 2,
      'items': <Object?>[
        <String, Object?>{
          'id': 'item-id',
          'canonicalTrackId': 'track-id',
          'title': 'Signal Bloom',
          'artists': <String>['Demo Artist'],
        },
      ],
    };
    final api = PlaylistApi(
      Uri.parse('https://music-room.test'),
      _Metadata(),
      accessToken: () => 'access-token',
      refreshSession: () async => throw StateError('Unexpected refresh'),
      invalidateSession: () async {},
      client: MockClient((request) async {
        if (request.url.path == '/v1/playlists/mine') {
          return http.Response(jsonEncode(<Object?>[playlist]), 200);
        }
        if (request.url.path == '/v1/playlists/discover') {
          return http.Response('[]', 200);
        }
        if (request.url.path == '/v1/playlists/playlist-id') {
          return http.Response(jsonEncode(playlist), 200);
        }
        if (request.url.path == '/v1/playlists/playlist-id/invitations') {
          return http.Response('[]', 200);
        }
        return http.Response('Not found', 404);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PlaylistScreen(api: api, currentUserId: 'owner-id'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Road trip'), findsOneWidget);
    expect(find.text('Signal Bloom'), findsNothing);
    await tester.tap(find.text('Road trip'));
    await tester.pumpAndSettle();

    expect(find.text('All playlists'), findsOneWidget);
    expect(find.text('Signal Bloom'), findsOneWidget);
    expect(find.byTooltip('Edit playlist'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/playlist_editor.png'),
    );
    await tester.tap(find.text('All playlists'));
    await tester.pumpAndSettle();
    expect(find.text('My playlists'), findsOneWidget);
  });
}
