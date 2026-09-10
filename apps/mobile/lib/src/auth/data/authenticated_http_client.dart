import 'dart:convert';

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
  Future<AuthTokens>? _refreshing;

  Future<http.Response> request(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    final response = await _send(method, path, body: body);
    if (response.statusCode != 401 || accessToken() == null) return response;

    final tokens = await _refreshOnce();
    return _send(method, path, body: body, token: tokens.accessToken);
  }

  Future<AuthTokens> _refreshOnce() {
    final existing = _refreshing;
    if (existing != null) return existing;
    final future = _runRefresh();
    _refreshing = future;
    return future;
  }

  Future<AuthTokens> _runRefresh() async {
    try {
      return await refreshSession();
    } catch (error) {
      await invalidateSession();
      rethrow;
    } finally {
      _refreshing = null;
    }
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
    } on Object {
      throw const ApiFailure(message: 'The backend is unavailable.');
    }
  }
}
