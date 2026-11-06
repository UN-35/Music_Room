import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/playlists/playlist_api.dart';
import 'package:music_room/src/playlists/playlist_screen.dart';
import 'package:music_room/src/ui/music_room_ui.dart';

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
    var addRequests = 0;
    final api = PlaylistApi(
      Uri.parse('https://music-room.test'),
      _Metadata(),
      accessToken: () => 'access-token',
      refreshSession: () async => throw StateError('Unexpected refresh'),
      invalidateSession: () async {},
      client: MockClient((request) async {
        if (request.url.path == '/v1/catalog/tracks/search') {
          expect(request.url.queryParameters['q'], 'Midnight');
          return http.Response(
            jsonEncode([
              {
                'id': 'track-id',
                'title': 'Signal Bloom',
                'artists': ['Demo Artist'],
              },
              {
                'id': 'new-track',
                'title': 'Midnight Drive',
                'artists': ['Artist One', 'Artist Two'],
              },
            ]),
            200,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/v1/playlists/playlist-id/items') {
          final body = jsonDecode(request.body) as Map;
          addRequests++;
          expect(addRequests, 1);
          expect(body['baseRevision'], 2);
          expect(body['canonicalTrackId'], 'new-track');
          (playlist['items'] as List).add({
            'id': 'new-item',
            'canonicalTrackId': 'new-track',
            'title': 'Midnight Drive',
            'artists': ['Artist One', 'Artist Two'],
          });
          playlist['currentRevision'] = 3;
          return http.Response(jsonEncode(playlist), 200);
        }
        if (request.method == 'POST' &&
            request.url.path ==
                '/v1/playlists/playlist-id/items/item-id/move') {
          final body = jsonDecode(request.body) as Map;
          expect(body['baseRevision'], 3);
          expect(body['position'], 1);
          final items = playlist['items'] as List;
          items.insert(1, items.removeAt(0));
          playlist['currentRevision'] = 4;
          return http.Response(jsonEncode(playlist), 200);
        }
        if (request.url.path == '/v1/playlists/mine') {
          return http.Response(jsonEncode(<Object?>[playlist]), 200);
        }
        if (request.url.path == '/v1/playlists/discover') {
          return http.Response('[]', 200);
        }
        if (request.method == 'PATCH' &&
            request.url.path == '/v1/playlists/playlist-id') {
          final body = jsonDecode(request.body) as Map;
          expect(body['baseRevision'], 4);
          expect(body['title'], 'Road trip evenings');
          expect(body['visibility'], 'private');
          expect(body['editPolicy'], 'invited_only');
          for (final field in [
            'title',
            'description',
            'visibility',
            'editPolicy',
          ]) {
            playlist[field] = body[field];
          }
          playlist['currentRevision'] = 5;
          return http.Response(jsonEncode(playlist), 200);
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
        theme: MusicRoomTheme.dark(),
        home: PlaylistScreen(api: api, currentUserId: 'owner-id'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Road trip'), findsOneWidget);
    expect(find.text('Signal Bloom'), findsNothing);
    await tester.tap(find.text('Road trip'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('MY PLAYLISTS'), findsNothing);
    expect(find.text('Signal Bloom'), findsOneWidget);
    expect(find.byTooltip('Playlist options'), findsOneWidget);
    expect(find.byTooltip('Create playlist'), findsNothing);
    expect(find.byKey(const Key('playlist-add-track')), findsOneWidget);
    expect(find.text('Demo Artist'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/playlist_editor.png'),
    );
    await tester.tap(find.byKey(const Key('playlist-add-track')));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(TextField, 'Search songs, artists, or albums'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'Midnight');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Artist One, Artist Two'), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Signal Bloom'),
      ),
      findsNothing,
    );
    expect(find.widgetWithText(OutlinedButton, 'Add'), findsNothing);
    await tester.tap(find.text('Midnight Drive'));
    await tester.tap(find.text('Midnight Drive'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Midnight Drive'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(addRequests, 1);
    await tester.tap(find.byKey(const Key('playlist-add-track')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Midnight');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Midnight Drive'),
      ),
      findsNothing,
    );
    expect(find.text('No matches found.'), findsOneWidget);
    expect(addRequests, 1);
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Track options').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move later'));
    await tester.pumpAndSettle();
    expect(playlist['currentRevision'], 4);
    final trackTiles = tester
        .widgetList<Container>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.key is ValueKey<String> &&
                (widget.key as ValueKey<String>).value.startsWith(
                  'playlist-track-',
                ),
          ),
        )
        .toList();
    expect(trackTiles.first.key, const ValueKey('playlist-track-new-item'));
    await tester.tap(find.byTooltip('Playlist options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit details'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('VISIBILITY'), findsOneWidget);
    expect(find.text('WHO CAN EDIT'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save changes'),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(find.widgetWithText(TextField, 'Playlist name'), '');
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save changes'),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Playlist name'),
      'Road trip evenings',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Private'));
    await tester.tap(find.text('Private'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Invited'));
    await tester.tap(find.text('Invited'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Road trip evenings'), findsOneWidget);
    expect(find.text('Private'), findsOneWidget);
    expect(find.text('Invited can edit'), findsOneWidget);
    expect(playlist['currentRevision'], 5);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('MY PLAYLISTS'), findsOneWidget);
    expect(find.byTooltip('Create playlist'), findsOneWidget);
    expect(tester.takeException(), isNull);

    playlist['canEdit'] = false;
    playlist['ownerUserId'] = 'another-owner';
    await tester.tap(find.text('Road trip evenings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('View only'), findsOneWidget);
    expect(find.byKey(const Key('playlist-add-track')), findsNothing);
    expect(find.byTooltip('Playlist options'), findsNothing);
    expect(find.byTooltip('Track options'), findsNothing);
    expect(find.byType(ReorderableDragStartListener), findsNothing);
    expect(find.text('Midnight Drive'), findsOneWidget);
    expect(find.text('MY PLAYLISTS'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
