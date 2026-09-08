import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/config/api_config.dart';

void main() {
  group('ApiConfig', () {
    test('accepts a complete HTTP backend URL', () {
      final uri = ApiConfig.parseBaseUrl(' http://127.0.0.1:4100 ');

      expect(uri, Uri.parse('http://127.0.0.1:4100'));
      expect(
        ApiConfig.healthEndpoint(uri),
        Uri.parse('http://127.0.0.1:4100/v1/health'),
      );
      expect(
        ApiConfig.parseBaseUrl('http://127.0.0.1:4100/'),
        Uri.parse('http://127.0.0.1:4100'),
      );
    });

    test('rejects unsafe or incomplete backend URLs', () {
      expect(
        () => ApiConfig.parseBaseUrl('localhost:3000'),
        throwsFormatException,
      );
      expect(
        () => ApiConfig.parseBaseUrl('ftp://example.com'),
        throwsFormatException,
      );
      expect(
        () => ApiConfig.parseBaseUrl('https://example.com?token=value'),
        throwsFormatException,
      );
      expect(
        () => ApiConfig.parseBaseUrl('https://example.com/api'),
        throwsFormatException,
      );
    });
  });
}
