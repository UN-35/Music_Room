import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../auth/data/authenticated_http_client.dart';
import '../auth/data/client_metadata.dart';
import '../auth/domain/auth_models.dart';

class VoteEventsApi {
  VoteEventsApi(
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
  Future<List<Object?>> events() => _list('GET', '/v1/vote-events');
  Future<Map<String, Object?>> create(
    String title, {
    String visibility = 'public',
    String votingPolicy = 'everyone',
    Map<String, Object?>? location,
    String? playbackDeviceId,
  }) => _json('POST', '/v1/vote-events', {
    'title': title,
    'visibility': visibility,
    'votingPolicy': votingPolicy,
    ...?location,
    ...?(playbackDeviceId == null
        ? null
        : <String, Object?>{'playbackDeviceId': playbackDeviceId}),
  });
  Future<Map<String, Object?>> event(String id) =>
      _json('GET', '/v1/vote-events/$id', {});
  Future<Map<String, Object?>> updateEvent(
    String id,
    Map<String, Object?> body,
  ) => _json('PATCH', '/v1/vote-events/$id', body);
  Future<void> deleteEvent(String id) async {
    final response = await _client.request('DELETE', '/v1/vote-events/$id');
    _check(response);
  }

  Future<Map<String, Object?>> queue(String id) =>
      _json('GET', '/v1/vote-events/$id/queue', {});
  Future<Map<String, Object?>> suggest(
    String eventId,
    String trackId, {
    Map<String, Object?>? location,
  }) => _json('POST', '/v1/vote-events/$eventId/suggestions', {
    'canonicalTrackId': trackId,
    ...?(location == null ? null : <String, Object?>{'location': location}),
  });
  Future<Map<String, Object?>> vote(
    String eventId,
    String suggestionId, {
    Map<String, Object?>? location,
  }) => _json(
    'POST',
    '/v1/vote-events/$eventId/suggestions/$suggestionId/votes',
    {
      ...?(location == null ? null : <String, Object?>{'location': location}),
    },
  );
  Future<List<Object?>> invitations(String eventId) =>
      _list('GET', '/v1/vote-events/$eventId/invitations');
  Future<void> invite(String eventId, String userId) async {
    final response = await _client.request(
      'POST',
      '/v1/vote-events/$eventId/invitations/$userId',
    );
    _check(response);
  }

  Future<void> removeInvitation(String eventId, String userId) async {
    final response = await _client.request(
      'DELETE',
      '/v1/vote-events/$eventId/invitations/$userId',
    );
    _check(response);
  }

  Future<Map<String, Object?>> advance(
    String eventId, {
    String? clientMutationId,
  }) => _json('POST', '/v1/vote-events/$eventId/advance', {
    'clientMutationId': clientMutationId ?? const Uuid().v4(),
  });

  /// Host only: start the #1 track and keep playing the live #1 as each
  /// song ends.
  Future<Map<String, Object?>> startAutoplay(
    String eventId, {
    String? clientMutationId,
  }) => _json('POST', '/v1/vote-events/$eventId/autoplay', {
    'clientMutationId': clientMutationId ?? const Uuid().v4(),
  });

  /// Host only: stop queue playback and pause the event's device.
  Future<Map<String, Object?>> stopAutoplay(String eventId) =>
      _json('DELETE', '/v1/vote-events/$eventId/autoplay', {});
  Future<Map<String, Object?>> retryPlayback(
    String eventId,
    String advanceId,
  ) => _json(
    'POST',
    '/v1/vote-events/$eventId/advances/$advanceId/retry-playback',
    {},
  );
  Future<List<Object?>> searchTracks(String query) => _list(
    'GET',
    '/v1/catalog/tracks/search?q=${Uri.encodeQueryComponent(query)}',
  );
  Future<List<Object?>> _list(String method, String path) async {
    final response = await _client.request(method, path);
    _check(response);
    final value = jsonDecode(response.body);
    if (value is! List<dynamic>) {
      throw const ApiFailure(message: 'The backend returned an invalid list.');
    }
    return List<Object?>.from(value);
  }

  Future<Map<String, Object?>> _json(
    String method,
    String path,
    Map<String, Object?> body,
  ) async {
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
      throw ApiFailure(
        statusCode: response.statusCode,
        message: 'The request failed.',
      );
    }
  }
}
