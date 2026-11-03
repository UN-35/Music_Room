import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../auth/data/authenticated_http_client.dart';
import '../auth/data/client_metadata.dart';
import '../auth/domain/auth_models.dart';

class PlaylistApi {
  PlaylistApi(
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

  Future<List<Map<String, Object?>>> mine() => _list('/v1/playlists/mine');
  Future<List<Map<String, Object?>>> discover() =>
      _list('/v1/playlists/discover');
  Future<Map<String, Object?>> get(String id) =>
      _json('GET', '/v1/playlists/$id');
  Future<Map<String, Object?>> create(
    String title, {
    String? description,
    String visibility = 'public',
    String editPolicy = 'everyone',
  }) => _json('POST', '/v1/playlists', {
    'title': title,
    'description': ?description,
    'visibility': visibility,
    'editPolicy': editPolicy,
  });

  Future<void> delete(String id) async {
    final response = await _client.request('DELETE', '/v1/playlists/$id');
    _check(response);
  }

  Future<Map<String, Object?>> update(
    String id, {
    required int baseRevision,
    String? clientMutationId,
    String? title,
    String? description,
    String? visibility,
    String? editPolicy,
  }) => _mutation('PATCH', '/v1/playlists/$id', {
    'baseRevision': baseRevision,
    'clientMutationId': clientMutationId ?? const Uuid().v4(),
    'title': ?title,
    'description': ?description,
    'visibility': ?visibility,
    'editPolicy': ?editPolicy,
  });

  Future<List<Map<String, Object?>>> invitations(String playlistId) =>
      _list('/v1/playlists/$playlistId/invitations');

  Future<Map<String, Object?>> invite(
    String playlistId,
    String userId, {
    required int baseRevision,
    String? clientMutationId,
  }) => _mutation('POST', '/v1/playlists/$playlistId/invitations/$userId', {
    'baseRevision': baseRevision,
    'clientMutationId': clientMutationId ?? const Uuid().v4(),
  });

  Future<Map<String, Object?>> removeInvitation(
    String playlistId,
    String userId, {
    required int baseRevision,
    String? clientMutationId,
  }) => _mutation('DELETE', '/v1/playlists/$playlistId/invitations/$userId', {
    'baseRevision': baseRevision,
    'clientMutationId': clientMutationId ?? const Uuid().v4(),
  });

  Future<Map<String, Object?>> addItem(
    String playlistId,
    String canonicalTrackId, {
    required int baseRevision,
    int? position,
    String? clientMutationId,
  }) => _mutation('POST', '/v1/playlists/$playlistId/items', {
    'baseRevision': baseRevision,
    'clientMutationId': clientMutationId ?? const Uuid().v4(),
    'canonicalTrackId': canonicalTrackId,
    'position': ?position,
  });

  Future<Map<String, Object?>> removeItem(
    String playlistId,
    String itemId, {
    required int baseRevision,
    String? clientMutationId,
  }) => _mutation('DELETE', '/v1/playlists/$playlistId/items/$itemId', {
    'baseRevision': baseRevision,
    'clientMutationId': clientMutationId ?? const Uuid().v4(),
  });

  Future<Map<String, Object?>> moveItem(
    String playlistId,
    String itemId,
    int position, {
    required int baseRevision,
    String? clientMutationId,
  }) => _mutation('POST', '/v1/playlists/$playlistId/items/$itemId/move', {
    'baseRevision': baseRevision,
    'clientMutationId': clientMutationId ?? const Uuid().v4(),
    'position': position,
  });

  Future<List<Object?>> searchTracks(String query) async {
    final response = await _client.request(
      'GET',
      '/v1/catalog/tracks/search?q=${Uri.encodeQueryComponent(query)}',
    );
    _check(response);
    final value = jsonDecode(response.body);
    if (value is! List<dynamic>) {
      throw const ApiFailure(message: 'The backend returned an invalid list.');
    }
    return List<Object?>.from(value);
  }

  Future<List<Map<String, Object?>>> _list(String path) async {
    final response = await _client.request('GET', path);
    _check(response);
    final value = jsonDecode(response.body);
    if (value is! List<dynamic>) {
      throw const ApiFailure(message: 'The backend returned an invalid list.');
    }
    return value
        .whereType<Map<String, dynamic>>()
        .map((item) => Map<String, Object?>.from(item))
        .toList();
  }

  Future<Map<String, Object?>> _mutation(
    String method,
    String path,
    Map<String, Object?> body,
  ) => _json(method, path, body);

  Future<Map<String, Object?>> _json(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final response = await _client.request(method, path, body: body);
    _check(response);
    final value = jsonDecode(response.body);
    if (value is! Map<String, dynamic>) {
      throw const ApiFailure(
        message: 'The backend returned an invalid response.',
      );
    }
    return Map<String, Object?>.from(value);
  }

  void _check(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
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
}
