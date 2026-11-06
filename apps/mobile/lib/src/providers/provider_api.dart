import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/data/authenticated_http_client.dart';
import '../auth/data/client_metadata.dart';
import '../auth/domain/auth_models.dart';

abstract interface class ProviderClient {
  Future<Map<String, Object?>> configuration();
  Future<Map<String, Object?>> authorizeSpotify();
  Future<Map<String, Object?>> installation();
  Future<List<Object?>> installations();
  Future<List<Object?>> connections();
  Future<Map<String, Object?>> connectDemo();
  Future<void> disconnect(String connectionId);
  Future<List<Object?>> searchTracks(String query);
  Future<List<Object?>> syncDevices(String connectionId);
  Future<List<Object?>> devices();
  Future<Map<String, Object?>> command(
    String deviceId,
    String action, {
    String? trackId,
  });
}

/// Provider/catalog transport. Session rotation remains in AuthController.
class ProviderApi implements ProviderClient {
  ProviderApi(
    Uri baseUrl,
    ClientMetadataProvider metadata, {
    required AccessTokenReader accessToken,
    required SessionRefresh refreshSession,
    required SessionInvalidator invalidateSession,
    SessionScopeValidator? isSessionCurrent,
    http.Client? client,
  }) : _client = AuthenticatedHttpClient(
         baseUrl,
         accessToken,
         metadata,
         refreshSession: refreshSession,
         invalidateSession: invalidateSession,
         isSessionCurrent: isSessionCurrent,
         client: client,
       );

  final AuthenticatedHttpClient _client;

  @override
  Future<Map<String, Object?>> configuration() =>
      _json('GET', '/v1/providers/config');

  @override
  Future<Map<String, Object?>> authorizeSpotify() =>
      _json('POST', '/v1/providers/spotify/authorize');

  @override
  Future<Map<String, Object?>> installation() =>
      _json('POST', '/v1/installations/me');

  @override
  Future<List<Object?>> installations() => _list('GET', '/v1/installations/me');

  @override
  Future<List<Object?>> connections() =>
      _list('GET', '/v1/providers/connections');

  @override
  Future<Map<String, Object?>> connectDemo() =>
      _json('POST', '/v1/providers/connections', body: {'provider': 'demo'});

  @override
  Future<void> disconnect(String connectionId) async {
    final response = await _client.request(
      'DELETE',
      '/v1/providers/connections/$connectionId',
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiFailure(
        statusCode: response.statusCode,
        message: 'The provider connection could not be disconnected.',
      );
    }
  }

  @override
  Future<List<Object?>> searchTracks(String query) => _list(
    'GET',
    '/v1/catalog/tracks/search?q=${Uri.encodeQueryComponent(query)}',
  );

  @override
  Future<List<Object?>> syncDevices(String connectionId) =>
      _list('POST', '/v1/providers/connections/$connectionId/devices/sync');

  @override
  Future<List<Object?>> devices() => _list('GET', '/v1/playback-devices');

  @override
  Future<Map<String, Object?>> command(
    String deviceId,
    String action, {
    String? trackId,
  }) {
    final body = <String, Object?>{'action': action};
    if (trackId != null) body['trackId'] = trackId;
    return _json('POST', '/v1/playback-devices/$deviceId/commands', body: body);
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
    Map<String, Object?>? body,
  }) async {
    final text = await _request(method, path, body: body);
    final decoded = jsonDecode(text);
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
    Map<String, Object?>? body,
  }) async {
    final response = await _client.request(method, path, body: body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final decoded = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body);
      final json = decoded is Map<String, dynamic>
          ? decoded
          : <String, dynamic>{};
      throw ApiFailure(
        statusCode: response.statusCode,
        code: json['code'] as String? ?? 'REQUEST_FAILED',
        message: json['message'] as String? ?? 'The request failed.',
      );
    }
    return response.body;
  }
}
