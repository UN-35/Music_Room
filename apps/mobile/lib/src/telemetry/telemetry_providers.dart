import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'telemetry_reporter.dart';

/// Null in tests and fixtures, so widgets never require a live telemetry backend.
final telemetryReporterProvider = Provider<TelemetryReporter?>((ref) => null);
