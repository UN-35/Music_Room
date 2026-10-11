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
  String? _errorCode;
  bool busy = false;
  String? _accessToken;
  String? _registrationProof;
  Future<AuthTokens>? _refreshing;
  Future<void>? _invalidating;

  Uri get baseUrl => _api.baseUrl;
  String? get accessToken => _accessToken;

  Future<AuthTokens> refreshForAuthenticatedRequest() async {
    final existing = _refreshing;
    if (existing != null) return existing;
    final future = _refreshSessionOnce();
    _refreshing = future;
    return future;
  }

  Future<AuthTokens> _refreshSessionOnce() async {
    try {
      final stored = await _storage.readSession();
      if (stored == null || stored.baseUrl != baseUrl.toString()) {
        throw const ApiFailure(
          code: 'SESSION_UNAVAILABLE',
          message: 'Your session has expired.',
          statusCode: 401,
        );
      }
      final tokens = await _api.refresh(stored.refreshToken);
      await _acceptTokens(tokens);
      return tokens;
    } finally {
      _refreshing = null;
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
    await _clearSessionSafely();
    _accessToken = null;
    user = null;
    phase = AuthPhase.signedOut;
    notifyListeners();
  }

  Future<void> restore() async {
    phase = AuthPhase.restoring;
    notifyListeners();
    try {
      final stored = await _storage.readSession();
      if (stored == null || stored.baseUrl != baseUrl.toString()) {
        if (stored != null) await _storage.clearSession();
        await _restorePendingOrSignOut();
        return;
      }
      final tokens = await _api.refresh(stored.refreshToken);
      await _acceptTokens(tokens);
    } on Object {
      await _clearSessionSafely();
      await _restorePendingOrSignOut();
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
    final succeeded = await _perform(() async {
      await _acceptTokens(await _api.login(email, password));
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
      await _clearSessionSafely();
      await _clearRegistrationSafely();
      _accessToken = null;
      user = null;
      phase = AuthPhase.signedOut;
    });
  }

  Future<bool> googleAuthenticate(GoogleAuthIntent intent) async {
    return _perform(() async {
      final idToken = await _google.obtainIdToken();
      await _acceptTokens(await _api.google(idToken, intent));
    });
  }

  Future<bool> linkGoogle(String currentPassword) async {
    final accessToken = _accessToken;
    if (accessToken == null) return false;
    return _perform(() async {
      final idToken = await _google.obtainIdToken();
      user = await _api.linkGoogle(accessToken, idToken, currentPassword);
    });
  }

  Future<bool> unlinkGoogle(String currentPassword) async {
    final accessToken = _accessToken;
    if (accessToken == null) return false;
    return _perform(() async {
      user = await _api.unlinkGoogle(accessToken, currentPassword);
      await _google.signOut();
    });
  }

  Future<void> logout() async {
    final accessToken = _accessToken;
    final storedSession = await _storage.readSession();
    busy = true;
    notifyListeners();
    try {
      if (accessToken != null && storedSession != null) {
        await _api.logout(accessToken, storedSession.refreshToken);
      }
    } on Object {
      // Local credentials are removed even when the backend is unavailable.
    } finally {
      _accessToken = null;
      user = null;
      pendingEmail = null;
      _registrationProof = null;
      busy = false;
      phase = AuthPhase.signedOut;
      await _clearSessionSafely();
      await _clearRegistrationSafely();
      notifyListeners();
    }
  }

  Future<void> changeBackendUrl(String value) async {
    final parsed = ApiConfig.parseBaseUrl(value);
    if (parsed == baseUrl) return;
    await _clearSessionSafely();
    await _clearRegistrationSafely();
    _accessToken = null;
    user = null;
    pendingEmail = null;
    _api.baseUrl = parsed;
    phase = AuthPhase.signedOut;
    message = 'Backend changed. Sign in again for this environment.';
    error = null;
    _errorCode = null;
    notifyListeners();
  }

  void clearFeedback() {
    message = null;
    error = null;
    _errorCode = null;
    notifyListeners();
  }

  Future<void> cancelVerification() async {
    phase = AuthPhase.signedOut;
    pendingEmail = null;
    _registrationProof = null;
    await _clearRegistrationSafely();
    error = null;
    _errorCode = null;
    notifyListeners();
  }

  Future<void> _acceptTokens(AuthTokens tokens) async {
    await _storage.writeSession(
      StoredSession(
        refreshToken: tokens.refreshToken,
        baseUrl: baseUrl.toString(),
      ),
    );
    _accessToken = tokens.accessToken;
    user = tokens.user;
    phase = AuthPhase.authenticated;
    pendingEmail = null;
    _registrationProof = null;
    await _clearRegistrationSafely();
  }

  Future<void> _clearSessionSafely() async {
    try {
      await _storage.clearSession();
    } on Object {
      // Authentication remains fail-closed even if platform storage is unavailable.
    }
  }

  Future<void> _clearRegistrationSafely() async {
    try {
      await _storage.clearRegistration();
    } on Object {
      // Authentication remains fail-closed if secure storage is unavailable.
    }
  }

  Future<void> _restorePendingOrSignOut() async {
    try {
      final pending = await _storage.readRegistration();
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
    phase = AuthPhase.signedOut;
  }

  Future<bool> _perform(Future<void> Function() action) async {
    busy = true;
    error = null;
    _errorCode = null;
    message = null;
    notifyListeners();
    try {
      await action();
      return true;
    } on ApiFailure catch (failure) {
      error = failure.message;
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
