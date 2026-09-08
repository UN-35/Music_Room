import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

class StoredSession {
  const StoredSession({required this.refreshToken, required this.baseUrl});

  final String refreshToken;
  final String baseUrl;
}

abstract interface class SessionStorage {
  Future<StoredSession?> readSession();
  Future<void> writeSession(StoredSession session);
  Future<void> clearSession();
  Future<String> installationId();
}

class SecureSessionStorage implements SessionStorage {
  SecureSessionStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _refreshTokenKey = 'auth.refresh_token';
  static const _baseUrlKey = 'auth.base_url';
  static const _installationIdKey = 'client.installation_id';

  final FlutterSecureStorage _storage;

  @override
  Future<StoredSession?> readSession() async {
    final values = await Future.wait([
      _storage.read(key: _refreshTokenKey),
      _storage.read(key: _baseUrlKey),
    ]);
    if (values[0] == null || values[1] == null) return null;
    return StoredSession(refreshToken: values[0]!, baseUrl: values[1]!);
  }

  @override
  Future<void> writeSession(StoredSession session) async {
    await _storage.write(key: _refreshTokenKey, value: session.refreshToken);
    await _storage.write(key: _baseUrlKey, value: session.baseUrl);
  }

  @override
  Future<void> clearSession() async {
    await Future.wait([
      _storage.delete(key: _refreshTokenKey),
      _storage.delete(key: _baseUrlKey),
    ]);
  }

  @override
  Future<String> installationId() async {
    final existing = await _storage.read(key: _installationIdKey);
    if (existing != null) return existing;
    final created = const Uuid().v4();
    await _storage.write(key: _installationIdKey, value: created);
    return created;
  }
}
