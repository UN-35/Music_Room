import 'package:flutter/foundation.dart';

import '../../config/api_config.dart';
import '../data/auth_api.dart';
import '../data/google_identity_gateway.dart';
import '../data/session_storage.dart';
import '../domain/auth_models.dart';

enum AuthPhase { restoring, signedOut, verificationRequired, authenticated }

class AuthController extends ChangeNotifier {
  AuthController(this._api, this._storage, this._google);

  final AuthApi _api;
  final SessionStorage _storage;
  final GoogleIdentityGateway _google;

  AuthPhase phase = AuthPhase.restoring;
  UserIdentity? user;
  String? pendingEmail;
  String? message;
  String? error;
  List<FieldError> fieldErrors = const [];
  String? _errorCode;
  bool busy = false;
  String? _accessToken;
  String? _registrationProof;
  Future<AuthTokens>? _refreshing;
  int? _refreshVersion;
  int _sessionVersion = 0;
  int _storedSessionVersion = -1;
  Future<void> _sessionStorageWrites = Future<void>.value();
  Future<void>? _invalidating;

  Uri get baseUrl => _api.baseUrl;
  bool get googleSignInAvailable => _google.isConfigured;
  String? get accessToken => _accessToken;
  int get sessionVersion => _sessionVersion;

  Future<AuthTokens> refreshForAuthenticatedRequest() async {
    final existing = _refreshing;
    if (existing != null && _refreshVersion == _sessionVersion) return existing;
    final future = _refreshSessionOnce(_sessionVersion);
    _refreshing = future;
    _refreshVersion = _sessionVersion;
    try {
      return await future;
    } finally {
      if (identical(_refreshing, future)) _refreshing = null;
    }
  }

  Future<AuthTokens> _refreshSessionOnce(int version) async {
    try {
      final stored = await _storage.readSession();
      _requireSessionVersion(version);
      if (stored == null || stored.baseUrl != baseUrl.toString()) {
        throw const ApiFailure(
          code: 'SESSION_UNAVAILABLE',
          message: 'Your session has expired.',
          statusCode: 401,
        );
      }
      final tokens = await _api.refresh(stored.refreshToken);
      await _acceptTokens(tokens, version);
      return tokens;
    } on Object {
      // A rejection belonging to an old login/backend must not invalidate a new one.
      _requireSessionVersion(version);
      rethrow;
    }
  }

  Future<void> invalidateFromTransport() {
    final existing = _invalidating;
    if (existing != null) return existing;
    final future = _invalidateFromTransportOnce();
    _invalidating = future;
    future.whenComplete(() {
      if (identical(_invalidating, future)) _invalidating = null;
    });
    return future;
  }

  Future<void> _invalidateFromTransportOnce() async {
    final version = ++_sessionVersion;
    _accessToken = null;
    user = null;
    phase = AuthPhase.signedOut;
    notifyListeners();
    await _clearSessionSafely(version: version);
  }

  Future<void> restore() async {
    final version = ++_sessionVersion;
    phase = AuthPhase.restoring;
    notifyListeners();
    try {
      final stored = await _storage.readSession();
      _requireSessionVersion(version);
      if (stored == null || stored.baseUrl != baseUrl.toString()) {
        if (stored != null) await _clearSessionSafely(version: version);
        await _restorePendingOrSignOut(version);
        return;
      }
      final tokens = await _api.refresh(stored.refreshToken);
      await _acceptTokens(tokens, version);
    } on Object {
      if (version == _sessionVersion) {
        await _clearSessionSafely(version: version);
        await _restorePendingOrSignOut(version);
      }
    } finally {
      notifyListeners();
    }
  }

  Future<bool> register(String email, String password) async {
    return _perform(() async {
      final result = await _api.register(email, password);
      message = result.message;
      _registrationProof = result.proof;
      pendingEmail = email.trim();
      await _storage.writeRegistration(
        StoredRegistration(
          email: pendingEmail!,
          proof: result.proof,
          baseUrl: baseUrl.toString(),
        ),
      );
      phase = AuthPhase.verificationRequired;
    });
  }

  Future<bool> resendVerification() async {
    final email = pendingEmail;
    if (email == null) return false;
    final proof = _registrationProof;
    if (proof == null || proof.isEmpty) return false;
    return _perform(() async {
      message = await _api.resendVerification(email, proof);
    });
  }

  Future<bool> verifyEmail(String token) async {
    final proof = _registrationProof;
    if (proof == null || proof.isEmpty) return false;
    return _perform(() async {
      message = await _api.verifyEmail(token, proof);
      _registrationProof = null;
      await _clearRegistrationSafely();
      phase = AuthPhase.signedOut;
    });
  }

  Future<bool> login(String email, String password) async {
    final version = ++_sessionVersion;
    final succeeded = await _perform(() async {
      await _acceptTokens(await _api.login(email, password), version);
    });
    if (!succeeded && _errorCode == 'EMAIL_VERIFICATION_REQUIRED') {
      pendingEmail = email.trim();
      phase = AuthPhase.verificationRequired;
      notifyListeners();
    }
    return succeeded;
  }

  Future<bool> requestPasswordReset(String email) async {
    return _perform(() async {
      message = await _api.requestPasswordReset(email);
    });
  }

  Future<bool> resetPassword(String token, String newPassword) async {
    return _perform(() async {
      message = await _api.resetPassword(token, newPassword);
      ++_sessionVersion;
      await _clearSessionSafely();
      await _clearRegistrationSafely();
      _accessToken = null;
      user = null;
      phase = AuthPhase.signedOut;
    });
  }

  Future<bool> googleAuthenticate(GoogleAuthIntent intent) async {
    return _authenticateGoogle(intent, _google.obtainIdToken);
  }

  Future<void> initializeGoogleSignIn() => _google.initialize();

  Future<bool> googleAuthenticateWithToken(
    GoogleAuthIntent intent,
    String idToken,
  ) => _authenticateGoogle(intent, () async => idToken);

  Future<bool> _authenticateGoogle(
    GoogleAuthIntent intent,
    Future<String> Function() obtainToken,
  ) async {
    final version = ++_sessionVersion;
    return _perform(() async {
      final idToken = await obtainToken();
      if (idToken.trim().isEmpty) {
        throw const ApiFailure(
          code: 'GOOGLE_TOKEN_MISSING',
          message: 'Google did not return an identity token.',
        );
      }
      _requireSessionVersion(version);
      await _acceptTokens(await _api.google(idToken, intent), version);
    });
  }

  Future<bool> linkGoogle(String currentPassword) async {
    return _linkGoogle(currentPassword, _google.obtainIdToken);
  }

  Future<bool> linkGoogleWithToken(String currentPassword, String idToken) =>
      _linkGoogle(currentPassword, () async => idToken);

  Future<bool> _linkGoogle(
    String currentPassword,
    Future<String> Function() obtainToken,
  ) async {
    final accessToken = _accessToken;
    final version = _sessionVersion;
    if (accessToken == null) return false;
    return _perform(() async {
      final idToken = await obtainToken();
      _requireSessionVersion(version);
      if (idToken.trim().isEmpty) {
        throw const ApiFailure(
          code: 'GOOGLE_TOKEN_MISSING',
          message: 'Google did not return an identity token.',
        );
      }
      final linkedUser = await _changeGoogleIdentity(
        currentPassword,
        version,
        (token) => _api.linkGoogle(token, idToken, currentPassword),
      );
      _requireSessionVersion(version);
      user = linkedUser;
    });
  }

  Future<bool> unlinkGoogle(String currentPassword) async {
    if (_accessToken == null) return false;
    final version = _sessionVersion;
    return _perform(() async {
      final updatedUser = await _changeGoogleIdentity(
        currentPassword,
        version,
        (token) => _api.unlinkGoogle(token, currentPassword),
      );
      _requireSessionVersion(version);
      user = updatedUser;
      await _google.signOut();
    });
  }

  Future<UserIdentity> _changeGoogleIdentity(
    String currentPassword,
    int version,
    Future<UserIdentity> Function(String token) change,
  ) async {
    _requireSessionVersion(version);
    final account = user!;
    try {
      return await change(_accessToken!);
    } on ApiFailure catch (failure) {
      if (failure.code != 'RECENT_AUTHENTICATION_REQUIRED') rethrow;
    }

    // Refresh tokens retain the original authentication time. A password
    // sign-in is required to satisfy the server's recent-authentication check.
    _requireSessionVersion(version);
    final tokens = await _api.login(account.email, currentPassword);
    _requireSessionVersion(version);
    if (tokens.user.id != account.id) {
      throw const ApiFailure(
        code: 'ACCOUNT_MISMATCH',
        message: 'Sign in again before changing linked accounts.',
      );
    }
    await _acceptTokens(tokens, version);
    _requireSessionVersion(version);
    return change(tokens.accessToken);
  }

  Future<void> logout() async {
    final version = ++_sessionVersion;
    final accessToken = _accessToken;
    _accessToken = null;
    user = null;
    pendingEmail = null;
    _registrationProof = null;
    phase = AuthPhase.signedOut;
    busy = true;
    notifyListeners();
    try {
      final storedSession = await _storage.readSession();
      if (version == _sessionVersion &&
          accessToken != null &&
          storedSession != null) {
        await _api.logout(accessToken, storedSession.refreshToken);
      }
    } on Object {
      // Local credentials are removed even when the backend is unavailable.
    } finally {
      await _clearSessionSafely(version: version);
      if (version == _sessionVersion) {
        busy = false;
        await _clearRegistrationSafely();
        notifyListeners();
      }
    }
  }

  Future<void> changeBackendUrl(String value) async {
    final parsed = ApiConfig.parseBaseUrl(value);
    if (parsed == baseUrl) return;
    final version = ++_sessionVersion;
    await _clearSessionSafely(version: version);
    await _clearRegistrationSafely();
    _requireSessionVersion(version);
    _accessToken = null;
    user = null;
    pendingEmail = null;
    _api.baseUrl = parsed;
    phase = AuthPhase.signedOut;
    message = 'Backend changed. Sign in again for this environment.';
    error = null;
    fieldErrors = const [];
    _errorCode = null;
    notifyListeners();
  }

  void clearFeedback() {
    message = null;
    error = null;
    fieldErrors = const [];
    _errorCode = null;
    notifyListeners();
  }

  Future<void> cancelVerification() async {
    phase = AuthPhase.signedOut;
    pendingEmail = null;
    _registrationProof = null;
    await _clearRegistrationSafely();
    error = null;
    fieldErrors = const [];
    _errorCode = null;
    notifyListeners();
  }

  void _requireSessionVersion(int version) {
    if (version != _sessionVersion) {
      throw const ApiFailure(
        code: 'SESSION_CHANGED',
        message: 'Your session changed. Please try again.',
      );
    }
  }

  Future<void> _writeSessionStorage(Future<void> Function() action) {
    final result = _sessionStorageWrites.then((_) => action());
    // Keep the queue usable after a failed write; the caller still receives its error.
    _sessionStorageWrites = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _acceptTokens(AuthTokens tokens, int version) =>
      _writeSessionStorage(() async {
        _requireSessionVersion(version);
        await _storage.writeSession(
          StoredSession(
            refreshToken: tokens.refreshToken,
            baseUrl: baseUrl.toString(),
          ),
        );
        _storedSessionVersion = version;
        await _clearRegistrationSafely();
        _requireSessionVersion(version);
        _accessToken = tokens.accessToken;
        user = tokens.user;
        phase = AuthPhase.authenticated;
        pendingEmail = null;
        _registrationProof = null;
      });

  Future<void> _clearSessionSafely({int? version}) => _writeSessionStorage(
    () async {
      // A delayed clear may remove older credentials, but never a newer login.
      if (version != null && _storedSessionVersion > version) return;
      try {
        await _storage.clearSession();
      } on Object {
        // Authentication remains fail-closed even if platform storage is unavailable.
      }
    },
  );

  Future<void> _clearRegistrationSafely() async {
    try {
      await _storage.clearRegistration();
    } on Object {
      // Authentication remains fail-closed if secure storage is unavailable.
    }
  }

  Future<void> _restorePendingOrSignOut(int version) async {
    try {
      final pending = await _storage.readRegistration();
      if (version != _sessionVersion) return;
      if (pending != null && pending.baseUrl == baseUrl.toString()) {
        pendingEmail = pending.email;
        _registrationProof = pending.proof;
        phase = AuthPhase.verificationRequired;
        return;
      }
      if (pending != null) await _storage.clearRegistration();
    } on Object {
      // Ignore unavailable pending state and remain signed out.
    }
    if (version == _sessionVersion) phase = AuthPhase.signedOut;
  }

  Future<bool> _perform(Future<void> Function() action) async {
    busy = true;
    error = null;
    fieldErrors = const [];
    _errorCode = null;
    message = null;
    notifyListeners();
    try {
      await action();
      return true;
    } on ApiFailure catch (failure) {
      error = failure.message;
      fieldErrors = failure.fieldErrors;
      _errorCode = failure.code;
      return false;
    } on Object {
      error = 'The request could not be completed.';
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }
}
