import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/auth_models.dart';
import 'authenticated_http_client.dart';
import 'client_metadata.dart';

enum UserSessionStatus { active, revoked, expired }

class UserSession {
  const UserSession({
    required this.id,
    required this.installationId,
    required this.platform,
    required this.device,
    required this.appVersion,
    required this.createdAt,
    required this.lastUsedAt,
    required this.expiresAt,
    required this.revokedAt,
    required this.current,
    required this.status,
  });

  factory UserSession.fromJson(Map<String, Object?> json) => UserSession(
    id: json['id']! as String,
    installationId: json['installationId']! as String,
    platform: json['platform']! as String,
    device: json['device']! as String,
    appVersion: json['appVersion']! as String,
    createdAt: DateTime.parse(json['createdAt']! as String),
    lastUsedAt: DateTime.parse(json['lastUsedAt']! as String),
    expiresAt: DateTime.parse(json['expiresAt']! as String),
    revokedAt: json['revokedAt'] == null
        ? null
        : DateTime.parse(json['revokedAt']! as String),
    current: json['current']! as bool,
    status: UserSessionStatus.values.byName(json['status']! as String),
  );

  final String id;
  final String installationId;
  final String platform;
  final String device;
  final String appVersion;
  final DateTime createdAt;
  final DateTime lastUsedAt;
  final DateTime expiresAt;
  final DateTime? revokedAt;
  final bool current;
  final UserSessionStatus status;
}

abstract interface class SessionsClient {
  Future<List<UserSession>> list();
  Future<void> revoke(String sessionId);
  Future<int> revokeOthers();
}

class SessionApi implements SessionsClient {
  SessionApi(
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
  Future<List<UserSession>> list() async {
    final json = await _json('GET', '/v1/auth/sessions');
    final rows = json['sessions'];
    if (rows is! List<dynamic>) {
      throw const ApiFailure(message: 'The backend returned invalid sessions.');
    }
    return rows
        .map(
          (row) => UserSession.fromJson(Map<String, Object?>.from(row as Map)),
        )
        .toList(growable: false);
  }

  @override
  Future<void> revoke(String sessionId) async {
    await _request('DELETE', '/v1/auth/sessions/$sessionId');
  }

  @override
  Future<int> revokeOthers() async {
    final json = await _json('POST', '/v1/auth/sessions/revoke-others');
    return json['revokedCount']! as int;
  }

  Future<Map<String, Object?>> _json(String method, String path) async {
    final response = await _request(method, path);
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const ApiFailure(
        message: 'The backend returned an invalid response.',
      );
    }
    return Map<String, Object?>.from(decoded);
  }

  Future<http.Response> _request(String method, String path) async {
    final response = await _client.request(method, path);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    final json = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{};
    throw ApiFailure(
      statusCode: response.statusCode,
      code: json['code'] as String? ?? 'REQUEST_FAILED',
      message: json['message'] as String? ?? 'The request failed.',
    );
  }
}
