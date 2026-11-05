import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AppSettingsController extends ChangeNotifier {
  AppSettingsController({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _appearanceKey = 'settings.appearance';
  static const _notificationsKey = 'settings.notifications';
  final FlutterSecureStorage _storage;
  bool _disposed = false;

  bool lightMode = false;
  bool notificationsEnabled = true;

  Future<void> load() async {
    try {
      final values = await Future.wait([
        _storage.read(key: _appearanceKey),
        _storage.read(key: _notificationsKey),
      ]);
      if (_disposed) return;
      lightMode = values[0] == 'light';
      notificationsEnabled = values[1] != 'false';
      notifyListeners();
    } on Object {
      // The default settings remain usable when local storage is unavailable.
    }
  }

  Future<void> setLightMode(bool value) async {
    lightMode = value;
    notifyListeners();
    await _storage.write(key: _appearanceKey, value: value ? 'light' : 'dark');
  }

  Future<void> setNotificationsEnabled(bool value) async {
    notificationsEnabled = value;
    notifyListeners();
    await _storage.write(key: _notificationsKey, value: value.toString());
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class AppSettingsScope extends InheritedNotifier<AppSettingsController> {
  const AppSettingsScope({
    required super.notifier,
    required super.child,
    super.key,
  });

  static AppSettingsController of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AppSettingsScope>();
    assert(scope != null, 'AppSettingsScope is required above Settings.');
    return scope!.notifier!;
  }
}
