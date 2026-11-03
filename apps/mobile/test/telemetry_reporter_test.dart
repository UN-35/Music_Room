import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/telemetry/telemetry_reporter.dart';

class _Metadata implements ClientMetadataProvider {
  @override
  Future<Map<String, String>> headers() async => {
    'Content-Type': 'application/json',
    'x-installation-id': 'installation-under-test',
    'x-client-platform': 'android',
    'x-client-device': 'emulator',
    'x-client-app-version': '0.1.0+1',
  };
}

class _Harness {
  _Harness({List<int>? statuses}) : _statuses = statuses ?? <int>[] {
    reporter = TelemetryReporter(
      baseUrl: () => baseUrl,
      accessToken: () => token,
      metadata: _Metadata(),
      client: MockClient((request) async {
        requests.add(request);
        final status = _statuses.isEmpty ? 202 : _statuses.removeAt(0);
        if (status < 0) throw http.ClientException('offline');
        return http.Response('{}', status);
      }),
      flushDelay: const Duration(hours: 1),
      clock: () => DateTime.utc(2026, 11, 3, 18),
    );
  }

  final List<int> _statuses;
  final requests = <http.Request>[];
  late final TelemetryReporter reporter;
  Uri baseUrl = Uri.parse('http://10.0.2.2:3000');
  String? token = 'access-token';

  List<Map<String, Object?>> events(int index) {
    final body = jsonDecode(requests[index].body) as Map<String, Object?>;
    return (body['events']! as List<Object?>).cast<Map<String, Object?>>();
  }
}

void main() {
  test('batches events with client metadata and the current token', () async {
    final harness = _Harness();
    harness.reporter
      ..screenView('playlists')
      ..lifecycle('app.paused')
      ..interaction('playlist.share_opened');
    await harness.reporter.flush();

    expect(harness.requests, hasLength(1));
    final request = harness.requests.single;
    expect(request.url.toString(), 'http://10.0.2.2:3000/v1/telemetry/events');
    expect(request.headers['Authorization'], 'Bearer access-token');
    expect(request.headers['x-client-platform'], 'android');
    expect(harness.events(0), [
      {
        'type': 'screen_view',
        'name': 'playlists',
        'occurredAt': '2026-11-03T18:00:00.000Z',
      },
      {
        'type': 'lifecycle',
        'name': 'app.paused',
        'occurredAt': '2026-11-03T18:00:00.000Z',
      },
      {
        'type': 'interaction',
        'name': 'playlist.share_opened',
        'occurredAt': '2026-11-03T18:00:00.000Z',
      },
    ]);
    expect(harness.reporter.pending, isEmpty);
  });

  test('sends anonymously before login', () async {
    final harness = _Harness()..token = null;
    harness.reporter.screenView('welcome');
    await harness.reporter.flush();
    expect(harness.requests.single.headers['Authorization'], isNull);
  });

  test(
    'falls back to one anonymous delivery when the token is rejected',
    () async {
      final harness = _Harness(statuses: [401, 202]);
      harness.reporter.screenView('home');
      await harness.reporter.flush();

      expect(harness.requests, hasLength(2));
      expect(harness.requests[0].headers['Authorization'], isNotNull);
      expect(harness.requests[1].headers['Authorization'], isNull);
      expect(harness.reporter.pending, isEmpty);
    },
  );

  test('keeps events after network, rate-limit, and server failures', () async {
    final harness = _Harness(statuses: [-1, 429, 503]);
    harness.reporter.screenView('home');
    for (var attempt = 0; attempt < 3; attempt++) {
      await harness.reporter.flush();
      expect(harness.reporter.pending, hasLength(1));
    }
    await harness.reporter.flush();
    expect(harness.reporter.pending, isEmpty);
    expect(harness.requests, hasLength(4));
  });

  test('drops a batch the backend will never accept', () async {
    final harness = _Harness(statuses: [400]);
    harness.reporter.screenView('home');
    await harness.reporter.flush();
    expect(harness.reporter.pending, isEmpty);
  });

  test(
    'splits large backlogs and flushes automatically at batch size',
    () async {
      final harness = _Harness(statuses: [-1]);
      for (var i = 0; i < TelemetryReporter.maxBatch; i++) {
        harness.reporter.interaction('tap.item');
      }
      await harness.reporter.flush();
      expect(harness.reporter.pending, hasLength(TelemetryReporter.maxBatch));

      for (var i = 0; i < 5; i++) {
        harness.reporter.interaction('tap.item');
      }
      await harness.reporter.flush();
      expect(harness.reporter.pending, isEmpty);
      final sizes = [
        for (var i = 1; i < harness.requests.length; i++)
          harness.events(i).length,
      ];
      expect(sizes, [TelemetryReporter.maxBatch, 5]);
    },
  );

  test(
    'never delivers events to a backend chosen after they happened',
    () async {
      final harness = _Harness();
      harness.reporter.screenView('home');
      harness.baseUrl = Uri.parse('https://staging.example');
      harness.reporter.screenView('backend_settings');
      await harness.reporter.flush();

      expect(harness.requests, hasLength(1));
      expect(harness.requests.single.url.host, 'staging.example');
      expect(harness.events(0).single['name'], 'backend_settings');
    },
  );

  testWidgets('reports named page routes and returns to them', (tester) async {
    final harness = _Harness();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        navigatorObservers: [TelemetryNavigatorObserver(harness.reporter)],
        home: const SizedBox(),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'playlists'),
        builder: (_) => const SizedBox(),
      ),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'sessions'),
        builder: (_) => const SizedBox(),
      ),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.pop();
    await tester.pumpAndSettle();

    expect(harness.reporter.pending.map((event) => event.name), [
      'playlists',
      'sessions',
      'playlists',
    ]);
    harness.reporter.dispose();
  });
}
