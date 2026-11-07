import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/social/listener_profile_screen.dart';
import 'package:music_room/src/social/social_api.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {};
}

void main() {
  testWidgets(
    'profile handles access loss and retry without showing private data',
    (tester) async {
      var unavailable = true;
      final api = SocialApi(
        Uri.parse('https://music-room.test'),
        _Metadata(),
        accessToken: () => 'token',
        refreshSession: () async => throw StateError('refresh'),
        invalidateSession: () async {},
        client: MockClient(
          (request) async => unavailable
              ? http.Response('{"code":"PROFILE_NOT_FOUND"}', 404)
              : http.Response(
                  jsonEncode({
                    'public': {'displayName': 'Alex', 'bio': ''},
                    'private': {
                      'email': 'hidden@example.com',
                      'note': 'private note',
                    },
                  }),
                  200,
                ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ListenerProfileScreen(api: api, userId: 'listener'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This profile is unavailable'),
        findsOneWidget,
      );
      unavailable = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Alex'), findsOneWidget);
      expect(find.textContaining('hasn’t added a bio'), findsOneWidget);
      expect(find.textContaining('hidden@example.com'), findsNothing);
      expect(find.text('private note'), findsNothing);
    },
  );
}
