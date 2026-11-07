import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/data/authenticated_http_client.dart';
import '../auth/data/client_metadata.dart';
import '../auth/domain/auth_models.dart';

const controlPermissions = <String>[
  'play',
  'pause',
  'resume',
  'next',
  'previous',
  'shuffle',
  'repeat',
  'volume',
  'seek',
  'queue',
];

abstract interface class ControlClient {
  Future<List<Map<String, Object?>>> devices();
  Future<Map<String, Object?>> track(String id);
  Future<Map<String, Object?>> playback(String deviceId);
  Future<List<Map<String, Object?>>> issuedGrants();
  Future<List<Map<String, Object?>>> sharedGrants();
  Future<List<Map<String, Object?>>> history({String? deviceId});
  Future<List<Map<String, Object?>>> searchTracks(String query);
  Future<Map<String, Object?>> createGrant({
    required String deviceId,
    required String granteeUserId,
    required List<String> permissions,
    String? expiresAt,
  });
  Future<Map<String, Object?>> updateGrant(
    String grantId, {
    required List<String> permissions,
    String? expiresAt,
  });
  Future<void> revokeGrant(String grantId);
  Future<Map<String, Object?>> submitCommand({
    required String deviceId,
    required String type,
    required String clientMutationId,
    String? grantId,
    String? trackId,
    String? playlistId,
    int? value,
  });
}

class ControlApi implements ControlClient {
  ControlApi(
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
  Future<List<Map<String, Object?>>> devices() => _list('/v1/control/devices');

  @override
  Future<Map<String, Object?>> track(String id) =>
      _json('GET', '/v1/catalog/tracks/${Uri.encodeComponent(id)}', {});

  @override
  Future<Map<String, Object?>> playback(String deviceId) => _json(
    'GET',
    '/v1/control/devices/${Uri.encodeComponent(deviceId)}/playback',
    {},
  );

  Future<Map<String, Object?>> playPlaylist({
    required String deviceId,
    required String playlistId,
    required String clientMutationId,
    String? grantId,
  }) => _json('POST', '/v1/control/devices/$deviceId/commands', {
    'type': 'play',
    'playlistId': playlistId,
    'clientMutationId': clientMutationId,
    'grantId': grantId,
  });

  Future<Map<String, Object?>> waitForCommand(String id) async {
    for (var attempt = 0; attempt < 30; attempt++) {
      final result = await _json('GET', '/v1/control/commands/$id', {});
      if (result['status'] == 'succeeded' || result['status'] == 'failed') {
        return result;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    throw const ApiFailure(
      message: 'Playback is taking longer than expected. Check Home for the latest status.',
    );
  }

  @override
  Future<List<Map<String, Object?>>> issuedGrants() =>
      _list('/v1/control/grants/issued');

  @override
  Future<List<Map<String, Object?>>> sharedGrants() =>
      _list('/v1/control/grants/shared');

  @override
  Future<List<Map<String, Object?>>> history({String? deviceId}) => _list(
    '/v1/control/commands${deviceId == null ? '' : '?deviceId=${Uri.encodeQueryComponent(deviceId)}'}',
  );

  @override
  Future<List<Map<String, Object?>>> searchTracks(String query) =>
      _list('/v1/catalog/tracks/search?q=${Uri.encodeQueryComponent(query)}');

  @override
  Future<Map<String, Object?>> createGrant({
    required String deviceId,
    required String granteeUserId,
    required List<String> permissions,
    String? expiresAt,
  }) => _json('POST', '/v1/control/grants', {
    'deviceId': deviceId,
    'granteeUserId': granteeUserId,
    'permissions': permissions,
    'expiresAt': expiresAt,
  });

  @override
  Future<Map<String, Object?>> updateGrant(
    String grantId, {
    required List<String> permissions,
    String? expiresAt,
  }) => _json('PATCH', '/v1/control/grants/$grantId', {
    'permissions': permissions,
    'expiresAt': expiresAt,
  });

  @override
  Future<void> revokeGrant(String grantId) async {
    final response = await _client.request(
      'DELETE',
      '/v1/control/grants/$grantId',
    );
    _check(response);
  }

  @override
  Future<Map<String, Object?>> submitCommand({
    required String deviceId,
    required String type,
    required String clientMutationId,
    String? grantId,
    String? trackId,
    String? playlistId,
    int? value,
  }) => _json('POST', '/v1/control/devices/$deviceId/commands', {
    'clientMutationId': clientMutationId,
    'type': type,
    'grantId': grantId,
    'trackId': trackId,
    'playlistId': ?playlistId,
    'value': value,
  });

  Future<List<Map<String, Object?>>> _list(String path) async {
    final response = await _client.request('GET', path);
    _check(response);
    final decoded = jsonDecode(response.body);
    if (decoded is! List<dynamic>) {
      throw const ApiFailure(message: 'The backend returned an invalid list.');
    }
    return decoded
        .whereType<Map<String, dynamic>>()
        .map((row) => Map<String, Object?>.from(row))
        .toList();
  }

  Future<Map<String, Object?>> _json(
    String method,
    String path,
    Map<String, Object?> body,
  ) async {
    final response = await _client.request(method, path, body: body);
    _check(response);
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const ApiFailure(
        message: 'The backend returned an invalid response.',
      );
    }
    return Map<String, Object?>.from(decoded);
  }

  void _check(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    Map<String, dynamic> body = <String, dynamic>{};
    if (response.body.isNotEmpty) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    }
    throw ApiFailure(
      statusCode: response.statusCode,
      code: body['code'] as String? ?? 'REQUEST_FAILED',
      message: body['message'] as String? ?? 'The request failed.',
    );
  }
}
