import 'package:flutter/foundation.dart';

class ApiConfig {
  const ApiConfig._();

  static const configuredBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:3000',
  );

  static Uri parseBaseUrl(String value) {
    final candidate = Uri.tryParse(value.trim());
    if (candidate == null ||
        !candidate.hasScheme ||
        !candidate.hasAuthority ||
        (candidate.scheme != 'http' && candidate.scheme != 'https')) {
      throw const FormatException(
        'Use a complete HTTP or HTTPS URL, for example http://10.0.2.2:3000.',
      );
    }
    if (candidate.hasQuery || candidate.hasFragment) {
      throw const FormatException(
        'The backend URL cannot contain a query or fragment.',
      );
    }
    if (kReleaseMode && candidate.scheme != 'https') {
      throw const FormatException('Release builds require an HTTPS backend.');
    }
    if (candidate.path.isNotEmpty && candidate.path != '/') {
      throw const FormatException('The backend URL cannot contain a path.');
    }
    return candidate.replace(path: '');
  }

  static Uri healthEndpoint(Uri baseUrl) {
    return baseUrl.replace(path: '/v1/health', query: null, fragment: null);
  }
}
