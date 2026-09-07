import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/app.dart';
import 'package:music_room/src/health/health_client.dart';

class FakeHealthGateway implements HealthGateway {
  Uri? requestedBaseUrl;

  @override
  Future<HealthSnapshot> check(Uri baseUrl) async {
    requestedBaseUrl = baseUrl;
    return const HealthSnapshot(
      service: 'music-room-api',
      status: 'ok',
      version: '0.1.0',
    );
  }
}

void main() {
  testWidgets('uses an editable backend URL for the health check', (
    tester,
  ) async {
    final gateway = FakeHealthGateway();
    await tester.pumpWidget(
      MusicRoomApp(
        healthGateway: gateway,
        initialBaseUrl: 'http://10.0.2.2:3000',
      ),
    );

    expect(find.text('Music Room'), findsOneWidget);
    expect(find.text('Not checked'), findsOneWidget);

    await tester.enterText(find.byType(EditableText), 'http://127.0.0.1:4100');
    await tester.tap(find.text('Check connection'));
    await tester.pumpAndSettle();

    expect(gateway.requestedBaseUrl, Uri.parse('http://127.0.0.1:4100'));
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('music-room-api 0.1.0 is ok'), findsOneWidget);
  });
}
