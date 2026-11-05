import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../domain/auth_models.dart';
import 'client_metadata.dart';

typedef AccessTokenReader = String? Function();
typedef SessionRefresh = Future<AuthTokens> Function();
typedef SessionInvalidator = Future<void> Function();
typedef SessionScopeValidator = bool Function();

/// Shared authenticated transport. It owns retry coordination, not session state.
class AuthenticatedHttpClient {
  AuthenticatedHttpClient(
    this.baseUrl,
    this.accessToken,
    this.metadata, {
    required this.refreshSession,
    required this.invalidateSession,
    this.isSessionCurrent,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Uri baseUrl;
  final AccessTokenReader accessToken;
  final ClientMetadataProvider metadata;
  final SessionRefresh refreshSession;
  final SessionInvalidator invalidateSession;
  final SessionScopeValidator? isSessionCurrent;
  final http.Client _client;

  void _requireCurrentSession(Uri expectedBaseUrl) {
    if (baseUrl != expectedBaseUrl || isSessionCurrent?.call() == false) {
      throw const ApiFailure(
        code: 'SESSION_CHANGED',
        message: 'Your session changed. Please try again.',
      );
    }
  }

  Future<http.Response> request(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    final requestBaseUrl = baseUrl;
    _requireCurrentSession(requestBaseUrl);
    final originalToken = accessToken();
    final response = await _send(
      method,
      path,
      requestBaseUrl: requestBaseUrl,
      body: body,
      token: originalToken,
    );
    _requireCurrentSession(requestBaseUrl);
    if (response.statusCode != 401 || originalToken == null) return response;

    final currentToken = accessToken();
    String retryToken;
    if (currentToken != null && currentToken != originalToken) {
      retryToken = currentToken;
    } else {
      try {
        retryToken = (await refreshSession()).accessToken;
      } catch (error) {
        _requireCurrentSession(requestBaseUrl);
        if (error is ApiFailure && error.statusCode == 401) {
          await invalidateSession();
        }
        rethrow;
      }
    }
    _requireCurrentSession(requestBaseUrl);
    final retry = await _send(
      method,
      path,
      requestBaseUrl: requestBaseUrl,
      body: body,
      token: retryToken,
    );
    _requireCurrentSession(requestBaseUrl);
    if (retry.statusCode == 401) await invalidateSession();
    return retry;
  }

  Future<http.Response> _send(
    String method,
    String path, {
    required Uri requestBaseUrl,
    Map<String, Object?>? body,
    String? token,
  }) async {
    try {
      final headers = await metadata.headers();
      _requireCurrentSession(requestBaseUrl);
      if (token != null) {
        headers['Authorization'] = 'Bearer $token';
      }
      final request = http.Request(method, requestBaseUrl.resolve(path));
      request.headers.addAll(headers);
      final methodWithoutBody =
          method.toUpperCase() == 'GET' || method.toUpperCase() == 'HEAD';
      if (body != null && !methodWithoutBody) {
        request.body = jsonEncode(body);
      }
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 10));
      return await http.Response.fromStream(streamed);
    } on ApiFailure {
      rethrow;
    } on Object catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Authenticated HTTP request error: $error');
        debugPrint('$stackTrace');
      }
      throw const ApiFailure(message: 'The backend is unavailable.');
    }
  }
}
