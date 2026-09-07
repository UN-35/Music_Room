import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';

class HealthSnapshot {
  const HealthSnapshot({
    required this.service,
    required this.status,
    required this.version,
  });

  final String service;
  final String status;
  final String version;
}

class HealthCheckException implements Exception {
  const HealthCheckException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class HealthGateway {
  Future<HealthSnapshot> check(Uri baseUrl);
}

class HttpHealthGateway implements HealthGateway {
  HttpHealthGateway({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<HealthSnapshot> check(Uri baseUrl) async {
    final response = await _client
        .get(
          ApiConfig.healthEndpoint(baseUrl),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 5));

    if (response.statusCode != 200) {
      throw HealthCheckException(
        'Backend returned HTTP ${response.statusCode}.',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const HealthCheckException('Backend returned invalid JSON.');
    }

    if (decoded is! Map<String, dynamic> ||
        decoded['status'] is! String ||
        decoded['service'] is! String ||
        decoded['version'] is! String) {
      throw const HealthCheckException(
        'Backend health response is incomplete.',
      );
    }

    return HealthSnapshot(
      service: decoded['service'] as String,
      status: decoded['status'] as String,
      version: decoded['version'] as String,
    );
  }
}
