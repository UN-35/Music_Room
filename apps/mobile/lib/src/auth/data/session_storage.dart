import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

class StoredSession {
  const StoredSession({required this.refreshToken, required this.baseUrl});

  final String refreshToken;
  final String baseUrl;
}

class StoredRegistration {
  const StoredRegistration({
    required this.email,
    required this.proof,
    required this.baseUrl,
  });

  final String email;
  final String proof;
  final String baseUrl;
}

abstract interface class SessionStorage {
  Future<StoredSession?> readSession();
  Future<void> writeSession(StoredSession session);
  Future<void> clearSession();
  Future<StoredRegistration?> readRegistration();
  Future<void> writeRegistration(StoredRegistration registration);
  Future<void> clearRegistration();
  Future<String> installationId();
}

class SecureSessionStorage implements SessionStorage {
  SecureSessionStorage({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _refreshTokenKey = 'auth.refresh_token';
  static const _baseUrlKey = 'auth.base_url';
  static const _installationIdKey = 'client.installation_id';
  static const _registrationEmailKey = 'auth.registration_email';
  static const _registrationProofKey = 'auth.registration_proof';
  static const _registrationBaseUrlKey = 'auth.registration_base_url';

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
  Future<StoredRegistration?> readRegistration() async {
    final values = await Future.wait([
      _storage.read(key: _registrationEmailKey),
      _storage.read(key: _registrationProofKey),
      _storage.read(key: _registrationBaseUrlKey),
    ]);
    if (values.any((value) => value == null)) return null;
    return StoredRegistration(
      email: values[0]!,
      proof: values[1]!,
      baseUrl: values[2]!,
    );
  }

  @override
  Future<void> writeRegistration(StoredRegistration registration) async {
    await Future.wait([
      _storage.write(key: _registrationEmailKey, value: registration.email),
      _storage.write(key: _registrationProofKey, value: registration.proof),
      _storage.write(key: _registrationBaseUrlKey, value: registration.baseUrl),
    ]);
  }

  @override
  Future<void> clearRegistration() async {
    await Future.wait([
      _storage.delete(key: _registrationEmailKey),
      _storage.delete(key: _registrationProofKey),
      _storage.delete(key: _registrationBaseUrlKey),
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
