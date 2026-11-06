import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/src/control/selected_device_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  SelectedDeviceController controller({
    String user = 'listener',
    String backend = 'https://music-room.test',
  }) => SelectedDeviceController(baseUrl: Uri.parse(backend), userId: user);

  test(
    'restores the most recently selected device after app recreation',
    () async {
      final first = controller();
      await first.ready;
      first.value = 'old-device';
      first.value = 'selected-device';
      await first.saved;
      first.dispose();

      final refreshed = controller();
      await refreshed.ready;
      expect(refreshed.value, 'selected-device');
      refreshed.dispose();
    },
  );

  test('keeps device preferences separate for accounts and backends', () async {
    final first = controller();
    await first.ready;
    first.value = 'selected-device';
    await first.saved;
    first.dispose();

    final anotherAccount = controller(user: 'other-listener');
    final anotherBackend = controller(backend: 'https://other.music-room.test');
    await Future.wait([anotherAccount.ready, anotherBackend.ready]);
    expect(anotherAccount.value, isNull);
    expect(anotherBackend.value, isNull);
    anotherAccount.dispose();
    anotherBackend.dispose();
  });

  test('clears a saved device when no devices remain', () async {
    final first = controller();
    await first.ready;
    first.value = 'removed-device';
    await first.saved;
    first.value = null;
    await first.saved;
    first.dispose();

    final refreshed = controller();
    await refreshed.ready;
    expect(refreshed.value, isNull);
    refreshed.dispose();
  });
}
