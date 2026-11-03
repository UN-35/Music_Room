import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../auth/application/auth_controller.dart';
import '../auth/data/client_metadata.dart';

/// Stable lowercase action codes only, mirroring the backend contract: free text
/// could carry personal data into the immutable audit log.
final RegExp telemetryNamePattern = RegExp(r'^[a-z][a-z0-9_.]{0,63}$');

enum TelemetryEventType { screenView, lifecycle, interaction }

extension on TelemetryEventType {
  String get wireName => switch (this) {
    TelemetryEventType.screenView => 'screen_view',
    TelemetryEventType.lifecycle => 'lifecycle',
    TelemetryEventType.interaction => 'interaction',
  };
}

class TelemetryEvent {
  const TelemetryEvent(this.type, this.name, this.occurredAt, this.baseUrl);

  final TelemetryEventType type;
  final String name;
  final DateTime occurredAt;

  /// Events are only delivered to the backend that was active when they happened.
  final Uri baseUrl;

  Map<String, Object?> toJson() => {
    'type': type.wireName,
    'name': name,
    'occurredAt': occurredAt.toUtc().toIso8601String(),
  };
}

/// Reports app actions that never reach the API on their own (screen views, app
/// lifecycle, local-only interactions) so the backend can log every mobile action
/// with platform, device, and app version (subject V.6).
///
/// Delivery is best effort and never interferes with the session: it reads the current
/// token but never refreshes or invalidates it. A rejected token falls back to one
/// anonymous delivery, which the backend still logs with full client metadata.
class TelemetryReporter with WidgetsBindingObserver {
  TelemetryReporter({
    required this.baseUrl,
    required this.accessToken,
    required this.metadata,
    http.Client? client,
    this.flushDelay = const Duration(seconds: 5),
    DateTime Function()? clock,
  }) : _client = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  static const int maxBatch = 25;
  static const int maxBuffered = 200;

  final Uri Function() baseUrl;
  final String? Function() accessToken;
  final ClientMetadataProvider metadata;
  final http.Client _client;
  final DateTime Function() _clock;
  final Duration flushDelay;

  final List<TelemetryEvent> _buffer = <TelemetryEvent>[];
  Timer? _timer;
  Future<void>? _flushing;
  bool _disposed = false;

  List<TelemetryEvent> get pending => List.unmodifiable(_buffer);

  void screenView(String name) => _add(TelemetryEventType.screenView, name);
  void lifecycle(String name) => _add(TelemetryEventType.lifecycle, name);
  void interaction(String name) => _add(TelemetryEventType.interaction, name);

  /// Starts lifecycle reporting. Call once after `WidgetsFlutterBinding` exists.
  void attachToBinding() {
    WidgetsBinding.instance.addObserver(this);
    lifecycle('app.started');
  }

  /// Reports the root screen whenever authentication changes what the user sees.
  void followAuth(AuthController auth) {
    AuthPhase? last;
    void report() {
      if (auth.phase == last) return;
      last = auth.phase;
      final name = switch (auth.phase) {
        AuthPhase.restoring => null,
        AuthPhase.signedOut => 'welcome',
        AuthPhase.verificationRequired => 'email_verification',
        AuthPhase.authenticated => 'home',
      };
      if (name != null) screenView(name);
    }

    auth.addListener(report);
    report();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    lifecycle('app.${state.name}');
    // The OS may suspend or kill the app next, so deliver what we have now.
    if (state != AppLifecycleState.resumed) unawaited(flush());
  }

  void _add(TelemetryEventType type, String name) {
    if (_disposed) return;
    assert(
      telemetryNamePattern.hasMatch(name),
      'Invalid telemetry name: $name',
    );
    if (!telemetryNamePattern.hasMatch(name)) return;
    _buffer.add(TelemetryEvent(type, name, _clock(), baseUrl()));
    if (_buffer.length > maxBuffered) {
      _buffer.removeRange(0, _buffer.length - maxBuffered);
    }
    if (_buffer.length >= maxBatch) {
      unawaited(flush());
    } else {
      _timer ??= Timer(flushDelay, () {
        _timer = null;
        unawaited(flush());
      });
    }
  }

  /// Sends buffered events. Concurrent calls share one in-flight delivery.
  Future<void> flush() {
    return _flushing ??= _flushAll().whenComplete(() => _flushing = null);
  }

  Future<void> _flushAll() async {
    _timer?.cancel();
    _timer = null;
    while (_buffer.isNotEmpty) {
      final current = baseUrl();
      _buffer.removeWhere((event) => event.baseUrl != current);
      if (_buffer.isEmpty) return;
      final batch = _buffer.take(maxBatch).toList();
      _buffer.removeRange(0, batch.length);
      if (!await _deliver(current, batch)) {
        // Keep undelivered events for the next attempt, oldest first.
        _buffer.insertAll(0, batch);
        if (_buffer.length > maxBuffered) {
          _buffer.removeRange(maxBuffered, _buffer.length);
        }
        return;
      }
    }
  }

  Future<bool> _deliver(Uri baseUrl, List<TelemetryEvent> batch) async {
    final token = accessToken();
    final status = await _post(baseUrl, batch, token);
    if (status == 401 && token != null) {
      return await _post(baseUrl, batch, null) == 202;
    }
    // A 4xx other than 401/429 will never succeed on retry, so drop it.
    return status == 202 ||
        (status != null && status >= 400 && status < 500 && status != 429);
  }

  Future<int?> _post(
    Uri baseUrl,
    List<TelemetryEvent> batch,
    String? token,
  ) async {
    try {
      final headers = await metadata.headers();
      if (token != null) headers['Authorization'] = 'Bearer $token';
      final response = await _client
          .post(
            baseUrl.resolve('/v1/telemetry/events'),
            headers: headers,
            body: jsonEncode({
              'events': [for (final event in batch) event.toJson()],
            }),
          )
          .timeout(const Duration(seconds: 10));
      return response.statusCode;
    } on Object {
      return null;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}

/// Reports every named page route the user opens or returns to.
class TelemetryNavigatorObserver extends NavigatorObserver {
  TelemetryNavigatorObserver(this.reporter);

  final TelemetryReporter reporter;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _report(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute && previousRoute != null) _report(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null) _report(newRoute);
  }

  void _report(Route<dynamic> route) {
    final name = route.settings.name;
    if (name == null || !telemetryNamePattern.hasMatch(name)) return;
    if (route is PageRoute) {
      reporter.screenView(name);
    } else if (route is PopupRoute) {
      reporter.interaction('dialog.$name');
    }
  }
}
