import 'package:google_sign_in/google_sign_in.dart';

import '../domain/auth_models.dart';

abstract interface class GoogleIdentityGateway {
  bool get isConfigured;
  Future<String> obtainIdToken();
  Future<void> signOut();
}

class NativeGoogleIdentityGateway implements GoogleIdentityGateway {
  NativeGoogleIdentityGateway({
    this.serverClientId = const String.fromEnvironment(
      'GOOGLE_SERVER_CLIENT_ID',
    ),
  });

  final String serverClientId;
  Future<void>? _initialization;

  @override
  bool get isConfigured => serverClientId.trim().isNotEmpty;

  Future<void> _initialize() {
    if (!isConfigured) {
      throw const ApiFailure(
        code: 'GOOGLE_NOT_CONFIGURED',
        message: 'Google sign-in is not configured for this build.',
      );
    }
    return _initialization ??= GoogleSignIn.instance.initialize(
      serverClientId: serverClientId,
    );
  }

  @override
  Future<String> obtainIdToken() async {
    await _initialize();
    final account = await GoogleSignIn.instance.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw const ApiFailure(
        code: 'GOOGLE_TOKEN_MISSING',
        message: 'Google did not return an identity token.',
      );
    }
    return idToken;
  }

  @override
  Future<void> signOut() async {
    if (_initialization == null) return;
    await GoogleSignIn.instance.signOut();
  }
}
