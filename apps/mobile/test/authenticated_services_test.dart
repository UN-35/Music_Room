import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/app/authenticated_services.dart';
import 'package:music_room/src/auth/application/auth_controller.dart';
import 'package:music_room/src/auth/data/client_metadata.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';

import 'support/auth_fakes.dart';

class _Metadata implements ClientMetadataProvider {
  var calls = 0;

  @override
  Future<Map<String, String>> headers() async {
    calls++;
    return {};
  }
}

void main() {
  for (final transition in ['backend switch', 'new login', 'dispose']) {
    test('old feature clients reject requests after $transition', () async {
      final auth = AuthController(
        FakeAuthApi(),
        MemorySessionStorage(),
        FakeGoogleIdentityGateway(),
      );
      await auth.login(testUser.email, 'test-password');
      final metadata = _Metadata();
      final services = AuthenticatedServices(auth, metadata: metadata);
      final originalBase = services.baseUrl;
      if (transition == 'backend switch') {
        await auth.changeBackendUrl('https://new.music-room.test');
        await auth.login(testUser.email, 'test-password');
      } else if (transition == 'new login') {
        await auth.logout();
        await auth.login(testUser.email, 'test-password');
      } else {
        services.dispose();
      }

      final changed = isA<ApiFailure>().having(
        (e) => e.code,
        'code',
        'SESSION_CHANGED',
      );
      for (final request in <Future<Object?> Function()>[
        services.social.myProfile,
        services.providers.devices,
        services.voteEvents.events,
        services.playlists.mine,
        services.control.devices,
        services.sessions.list,
      ]) {
        await expectLater(request(), throwsA(changed));
      }
      expect(metadata.calls, 0);
      expect(services.baseUrl, originalBase);
      expect(services.voteRealtime, throwsA(changed));
      expect(services.playlistRealtime, throwsA(changed));
      expect(services.controlRealtime, throwsA(changed));
      services.dispose();
      auth.dispose();
    });
  }
}
