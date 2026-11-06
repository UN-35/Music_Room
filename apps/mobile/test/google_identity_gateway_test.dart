import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/auth/data/google_identity_gateway.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';

void main() {
  test('Google is unavailable without a client ID', () async {
    for (final clientId in ['', '   ']) {
      final gateway = NativeGoogleIdentityGateway(serverClientId: clientId);
      expect(gateway.isConfigured, isFalse);
      await expectLater(
        gateway.obtainIdToken(),
        throwsA(
          isA<ApiFailure>().having(
            (failure) => failure.code,
            'code',
            'GOOGLE_NOT_CONFIGURED',
          ),
        ),
      );
    }
  });

  test('Google is available with a client ID', () {
    final gateway = NativeGoogleIdentityGateway(
      serverClientId: 'configured.apps.googleusercontent.com',
    );
    expect(gateway.isConfigured, isTrue);
  });
}
