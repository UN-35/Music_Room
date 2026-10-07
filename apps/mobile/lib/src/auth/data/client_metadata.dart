import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:uuid/uuid.dart';

import 'session_storage.dart';

abstract interface class ClientMetadataProvider {
  Future<Map<String, String>> headers();
}

class PlatformClientMetadataProvider implements ClientMetadataProvider {
  PlatformClientMetadataProvider(this._storage);

  final SessionStorage _storage;

  @override
  Future<Map<String, String>> headers() async {
    final installationId = await _storage.installationId();
    final package = await PackageInfo.fromPlatform();
    var platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
    var device = kIsWeb ? 'browser' : 'unknown';
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final android = await DeviceInfoPlugin().androidInfo;
      platform = 'android';
      device =
          '${android.manufacturer} ${android.model} / Android '
          '${android.version.release}';
    }
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'x-installation-id': installationId,
      'x-client-platform': platform,
      'x-client-device': device,
      'x-client-app-version': '${package.version}+${package.buildNumber}',
      'x-request-id': const Uuid().v4(),
    };
  }
}
