/// Compile-time switches for development-only UI.
///
/// Defaults to off in every build. Enable explicitly with
/// `--dart-define=SHOW_DEV_TOOLS=true`.
abstract final class AppFlags {
  static const bool showDevTools = bool.fromEnvironment(
    'SHOW_DEV_TOOLS',
    defaultValue: false,
  );
}
