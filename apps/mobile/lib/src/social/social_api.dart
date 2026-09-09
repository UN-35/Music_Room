import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/data/client_metadata.dart';
import '../auth/domain/auth_models.dart';

class SocialApi {
  SocialApi(
    this.baseUrl,
    this.accessToken,
    this.metadata, {
    http.Client? client,
  }) : _client = client ?? http.Client();

  Uri baseUrl;
  final String accessToken;
  final ClientMetadataProvider metadata;
  final http.Client _client;

  Future<Map<String, Object?>> myProfile() =>
      _json('GET', '/v1/users/me/profile');
  Future<Map<String, Object?>> profile(String id) =>
      _json('GET', '/v1/users/$id/profile');
  Future<Map<String, Object?>> updateProfile(Map<String, String> body) =>
      _json('PATCH', '/v1/users/me/profile', body: body);
  Future<Map<String, Object?>> preferences() => _json('GET', '/v1/preferences');
  Future<Map<String, Object?>> addPreference(String kind, String value) =>
      _json('POST', '/v1/preferences', body: {'kind': kind, 'value': value});
  Future<Map<String, Object?>> removePreference(String kind, String value) =>
      _json('DELETE', '/v1/preferences', body: {'kind': kind, 'value': value});
  Future<List<Object?>> discovery() =>
      _list('GET', '/v1/users/discovery/taste');
  Future<List<Object?>> friends() => _list('GET', '/v1/friends');
  Future<List<Object?>> incomingRequests() =>
      _list('GET', '/v1/friends/requests/incoming');
  Future<List<Object?>> outgoingRequests() =>
      _list('GET', '/v1/friends/requests/outgoing');
  Future<List<Object?>> blockedUsers() => _list('GET', '/v1/friends/blocks');
  Future<List<Object?>> searchUsers(String query) =>
      _list('GET', '/v1/users/search?q=${Uri.encodeQueryComponent(query)}');
  Future<void> requestFriend(String id) =>
      _empty('POST', '/v1/friends/requests/$id');
  Future<void> acceptFriend(String id) =>
      _empty('POST', '/v1/friends/requests/$id/accept');
  Future<void> rejectFriend(String id) =>
      _empty('POST', '/v1/friends/requests/$id/reject');
  Future<void> cancelFriend(String id) =>
      _empty('DELETE', '/v1/friends/requests/$id/cancel');
  Future<void> removeFriend(String id) => _empty('DELETE', '/v1/friends/$id');
  Future<void> block(String id) => _empty('POST', '/v1/friends/blocks/$id');
  Future<void> unblock(String id) => _empty('DELETE', '/v1/friends/blocks/$id');

  Future<void> _empty(String method, String path) async {
    await _request(method, path);
  }

  Future<List<Object?>> _list(String method, String path) async {
    final text = await _request(method, path);
    final decoded = jsonDecode(text);
    if (decoded is! List<dynamic>) {
      throw const ApiFailure(message: 'The backend returned an invalid list.');
    }
    return List<Object?>.from(decoded);
  }

  Future<Map<String, Object?>> _json(
    String method,
    String path, {
    Map<String, String>? body,
  }) async {
    final response = await _request(method, path, body: body);
    if (response.isEmpty) {
      return <String, Object?>{};
    }
    final decoded = jsonDecode(response);
    if (decoded is! Map<String, dynamic>) {
      throw const ApiFailure(
        message: 'The backend returned an invalid response.',
      );
    }
    return Map<String, Object?>.from(decoded);
  }

  Future<String> _request(
    String method,
    String path, {
    Map<String, String>? body,
  }) async {
    try {
      final headers = await metadata.headers();
      headers['Authorization'] = 'Bearer $accessToken';
      final request = http.Request(method, baseUrl.resolve(path));
      request.headers.addAll(headers);
      if (body != null) request.body = jsonEncode(body);
      final response = await _client
          .send(request)
          .timeout(const Duration(seconds: 10));
      final text = await response.stream.bytesToString();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
        final json = decoded is Map<String, dynamic>
            ? decoded
            : <String, dynamic>{};
        throw ApiFailure(
          statusCode: response.statusCode,
          code: json['code'] as String? ?? 'REQUEST_FAILED',
          message: json['message'] as String? ?? 'The request failed.',
        );
      }
      return text;
    } on ApiFailure {
      rethrow;
    } on Object {
      throw const ApiFailure(message: 'The backend is unavailable.');
    }
  }
}
