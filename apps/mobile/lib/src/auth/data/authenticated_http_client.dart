import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../domain/auth_models.dart';
import 'client_metadata.dart';

typedef AccessTokenReader = String? Function();
typedef SessionRefresh = Future<AuthTokens> Function();
typedef SessionInvalidator = Future<void> Function();

/// Shared authenticated transport. It owns retry coordination, not session state.
class AuthenticatedHttpClient {
  AuthenticatedHttpClient(
    this.baseUrl,
    this.accessToken,
    this.metadata, {
    required this.refreshSession,
    required this.invalidateSession,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Uri baseUrl;
  final AccessTokenReader accessToken;
  final ClientMetadataProvider metadata;
  final SessionRefresh refreshSession;
  final SessionInvalidator invalidateSession;
  final http.Client _client;
  Future<http.Response> request(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    final originalToken = accessToken();
    final response = await _send(
      method,
      path,
      body: body,
      token: originalToken,
    );
    if (response.statusCode != 401 || originalToken == null) return response;

    final currentToken = accessToken();
    String retryToken;
    if (currentToken != null && currentToken != originalToken) {
      retryToken = currentToken;
    } else {
      try {
        retryToken = (await refreshSession()).accessToken;
      } catch (error) {
        await invalidateSession();
        rethrow;
      }
    }
    final retry = await _send(method, path, body: body, token: retryToken);
    if (retry.statusCode == 401) await invalidateSession();
    return retry;
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, Object?>? body,
    String? token,
  }) async {
    try {
      final headers = await metadata.headers();
      final currentToken = token ?? accessToken();
      if (currentToken != null) {
        headers['Authorization'] = 'Bearer $currentToken';
      }
      final request = http.Request(method, baseUrl.resolve(path));
      request.headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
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
