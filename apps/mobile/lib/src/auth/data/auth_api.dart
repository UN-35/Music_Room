import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../domain/auth_models.dart';
import 'client_metadata.dart';

abstract interface class AuthApi {
  Uri get baseUrl;
  set baseUrl(Uri value);
  Future<RegistrationResult> register(String email, String password);
  Future<String> resendVerification(String email, String proof);
  Future<String> verifyEmail(String token, String proof);
  Future<AuthTokens> login(String email, String password);
  Future<AuthTokens> refresh(String refreshToken);
  Future<void> logout(String accessToken, String refreshToken);
  Future<String> requestPasswordReset(String email);
  Future<String> resetPassword(String token, String newPassword);
  Future<AuthTokens> google(String idToken, GoogleAuthIntent intent);
  Future<UserIdentity> linkGoogle(
    String accessToken,
    String idToken,
    String currentPassword,
  );
  Future<UserIdentity> unlinkGoogle(String accessToken, String currentPassword);
}

class HttpAuthApi implements AuthApi {
  HttpAuthApi(this.baseUrl, this._metadata, {http.Client? client})
    : _client = client ?? http.Client();

  @override
  Uri baseUrl;
  final ClientMetadataProvider _metadata;
  final http.Client _client;

  @override
  Future<RegistrationResult> register(String email, String password) async {
    final response = await _request(
      'POST',
      '/v1/auth/register',
      body: {'email': email, 'password': password},
    );
    return RegistrationResult(
      message: response.message,
      proof: response.json['registrationProof'] as String? ?? '',
    );
  }

  @override
  Future<String> resendVerification(String email, String proof) async =>
      (await _request(
        'POST',
        '/v1/auth/email/resend-verification',
        body: {'email': email, 'registrationProof': proof},
      )).message;

  @override
  Future<String> verifyEmail(String token, String proof) async =>
      (await _request(
        'POST',
        '/v1/auth/email/verify',
        body: {'token': token, 'registrationProof': proof},
      )).message;

  @override
  Future<AuthTokens> login(String email, String password) async =>
      AuthTokens.fromJson(
        (await _request(
          'POST',
          '/v1/auth/login',
          body: {'email': email, 'password': password},
        )).json,
      );

  @override
  Future<AuthTokens> refresh(String refreshToken) async => AuthTokens.fromJson(
    (await _request(
      'POST',
      '/v1/auth/refresh',
      body: {'refreshToken': refreshToken},
    )).json,
  );

  @override
  Future<void> logout(String accessToken, String refreshToken) async {
    try {
      await _request('POST', '/v1/auth/logout', accessToken: accessToken);
    } on ApiFailure catch (failure) {
      if (failure.statusCode != 401) rethrow;
      await _request(
        'POST',
        '/v1/auth/logout/refresh',
        body: {'refreshToken': refreshToken},
      );
    }
  }

  @override
  Future<String> requestPasswordReset(String email) async => (await _request(
    'POST',
    '/v1/auth/password/request-reset',
    body: {'email': email},
  )).message;

  @override
  Future<String> resetPassword(String token, String newPassword) async =>
      (await _request(
        'POST',
        '/v1/auth/password/reset',
        body: {'token': token, 'newPassword': newPassword},
      )).message;

  @override
  Future<AuthTokens> google(String idToken, GoogleAuthIntent intent) async =>
      AuthTokens.fromJson(
        (await _request(
          'POST',
          '/v1/auth/google',
          body: {
            'idToken': idToken,
            'intent': intent == GoogleAuthIntent.register
                ? 'register'
                : 'sign_in',
          },
        )).json,
      );

  @override
  Future<UserIdentity> linkGoogle(
    String accessToken,
    String idToken,
    String currentPassword,
  ) async => UserIdentity.fromJson(
    (await _request(
      'POST',
      '/v1/auth/google/link',
      accessToken: accessToken,
      body: {'idToken': idToken, 'currentPassword': currentPassword},
    )).json,
  );

  @override
  Future<UserIdentity> unlinkGoogle(
    String accessToken,
    String currentPassword,
  ) async => UserIdentity.fromJson(
    (await _request(
      'DELETE',
      '/v1/auth/google/link',
      accessToken: accessToken,
      body: {'currentPassword': currentPassword},
    )).json,
  );

  Future<_ApiResponse> _request(
    String method,
    String path, {
    String? accessToken,
    Map<String, Object?>? body,
  }) async {
    final requestBaseUrl = baseUrl;
    late final Map<String, String> headers;
    try {
      headers = await _metadata.headers();
    } on Object catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Auth client metadata setup failed: $error');
        debugPrint('$stackTrace');
      }
      throw ApiFailure(
        code: 'CLIENT_SETUP_FAILED',
        message: kDebugMode ? 'Client setup failed: $error' : 'Secure client setup failed. Open the app from localhost or HTTPS.',
      );
    }

    try {
      _requireBackend(requestBaseUrl);
      if (accessToken != null) headers['Authorization'] = 'Bearer $accessToken';
      final request = http.Request(method, requestBaseUrl.resolve(path));
      request.headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 10));
      final text = await response.stream.bytesToString();
      _requireBackend(requestBaseUrl);
      Map<String, Object?> json = <String, Object?>{};
      if (text.isNotEmpty) {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) {
          json = Map<String, Object?>.from(decoded);
        }
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiFailure(
          statusCode: response.statusCode,
          code: json['code'] as String? ?? 'REQUEST_FAILED',
          message: json['message'] as String? ?? 'The request failed.',
          fieldErrors: (json['fieldErrors'] as List<Object?>? ?? const [])
              .map(FieldError.fromJson)
              .toList(growable: false),
        );
      }
      return _ApiResponse(json, json['message'] as String? ?? '');
    } on ApiFailure {
      rethrow;
    } on Object catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Auth API request error: $error');
        debugPrint('$stackTrace');
      }
      throw ApiFailure(
        code: 'BACKEND_UNAVAILABLE',
        message: kDebugMode
            ? 'Backend request failed: $error'
            : 'The backend is unavailable.',
      );
    }
  }

  void _requireBackend(Uri requestBaseUrl) {
    if (baseUrl != requestBaseUrl) {
      throw const ApiFailure(
        code: 'SESSION_CHANGED',
        message: 'Your backend changed. Please try again.',
      );
    }
  }
}

class _ApiResponse {
  const _ApiResponse(this.json, this.message);
  final Map<String, Object?> json;
  final String message;
}
