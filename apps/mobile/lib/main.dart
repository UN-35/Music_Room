import 'package:flutter/material.dart';

import 'src/app.dart';
import 'src/auth/application/auth_controller.dart';
import 'src/auth/data/auth_api.dart';
import 'src/auth/data/client_metadata.dart';
import 'src/auth/data/google_identity_gateway.dart';
import 'src/auth/data/session_storage.dart';
import 'src/config/api_config.dart';
import 'src/telemetry/telemetry_reporter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = SecureSessionStorage();
  final api = HttpAuthApi(
    ApiConfig.parseBaseUrl(ApiConfig.configuredBaseUrl),
    PlatformClientMetadataProvider(storage),
  );
  final auth = AuthController(api, storage, NativeGoogleIdentityGateway());
  final telemetry = TelemetryReporter(
    baseUrl: () => auth.baseUrl,
    accessToken: () => auth.accessToken,
    metadata: PlatformClientMetadataProvider(storage),
  )..attachToBinding();
  await auth.restore();
  telemetry.followAuth(auth);
  runApp(MusicRoomApp(authController: auth, telemetry: telemetry));
}
