import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Stores the playback choice for one account on one backend.
class SelectedDeviceController extends ValueNotifier<String?> {
  SelectedDeviceController({
    required Uri baseUrl,
    required String userId,
    FlutterSecureStorage? storage,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _key =
           'playback.selected_device.${Uri.encodeComponent(baseUrl.toString())}.$userId',
       super(null) {
    ready = _restore();
    addListener(_save);
  }

  final FlutterSecureStorage _storage;
  final String _key;
  late final Future<void> ready;
  Future<void> _pendingSave = Future.value();
  bool _restored = false;
  bool _disposed = false;

  Future<void> get saved => _pendingSave;

  Future<void> _restore() async {
    try {
      final deviceId = await _storage.read(key: _key);
      if (!_disposed) value = deviceId;
    } catch (_) {
      // Device selection still works if local storage is unavailable.
    } finally {
      _restored = true;
    }
  }

  void _save() {
    if (!_restored) return;
    final deviceId = value;
    // Preserve selection order when the user changes devices quickly.
    _pendingSave = _pendingSave.then((_) async {
      try {
        if (deviceId == null) {
          await _storage.delete(key: _key);
        } else {
          await _storage.write(key: _key, value: deviceId);
        }
      } catch (_) {
        // Keep the current choice usable if saving fails.
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
