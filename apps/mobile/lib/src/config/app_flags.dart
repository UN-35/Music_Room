import 'package:flutter/foundation.dart';

/// Compile-time switches for development-only UI.
///
/// Defaults to on in debug builds and off in release/profile builds, and can be
/// overridden with `--dart-define=SHOW_DEV_TOOLS=true|false`.
abstract final class AppFlags {
  static const bool showDevTools = bool.fromEnvironment(
    'SHOW_DEV_TOOLS',
    defaultValue: kDebugMode,
  );
}
