import 'package:music_room/src/auth/data/auth_api.dart';
import 'package:music_room/src/auth/data/google_identity_gateway.dart';
import 'package:music_room/src/auth/data/session_storage.dart';
import 'package:music_room/src/auth/domain/auth_models.dart';

const testUser = UserIdentity(
  id: '61c9f48a-0f3c-4b3f-9b65-6d4a25ed98cc',
  email: 'listener@example.com',
  emailVerified: true,
  status: 'active',
  hasPassword: true,
  googleLinked: false,
);

const testTokens = AuthTokens(
  accessToken: 'access-token-kept-in-memory',
  refreshToken: 'refresh-token-kept-in-secure-storage',
  expiresIn: 900,
  user: testUser,
);

class MemorySessionStorage implements SessionStorage {
  StoredSession? session;
  String installation = 'test-installation-id';
  int clearCount = 0;
  StoredRegistration? registration;

  @override
  Future<void> clearSession() async {
    clearCount += 1;
    session = null;
  }

  @override
  Future<String> installationId() async => installation;

  @override
  Future<StoredSession?> readSession() async => session;

  @override
  Future<void> writeSession(StoredSession value) async => session = value;

  @override
  Future<StoredRegistration?> readRegistration() async => registration;

  @override
  Future<void> writeRegistration(StoredRegistration value) async =>
      registration = value;

  @override
  Future<void> clearRegistration() async => registration = null;
}

class FakeGoogleIdentityGateway implements GoogleIdentityGateway {
  @override
  bool isConfigured = true;
  String token = 'verified-google-id-token';
  int signOutCount = 0;

  @override
  Future<void> initialize() async {}

  @override
  Future<String> obtainIdToken() async => token;

  @override
  Future<void> signOut() async => signOutCount += 1;
}

class FakeAuthApi implements AuthApi {
  FakeAuthApi({this.tokens = testTokens});

  AuthTokens tokens;
  @override
  Uri baseUrl = Uri.parse('http://10.0.2.2:3000');
  ApiFailure? loginFailure;
  ApiFailure? refreshFailure;
  int refreshCount = 0;
  int logoutCount = 0;
  String? registeredEmail;
  String? resetEmail;

  @override
  Future<AuthTokens> google(String idToken, GoogleAuthIntent intent) async {
    return tokens;
  }

  @override
  Future<UserIdentity> linkGoogle(
    String accessToken,
    String idToken,
    String currentPassword,
  ) async {
    return UserIdentity(
      id: tokens.user.id,
      email: tokens.user.email,
      emailVerified: true,
      status: 'active',
      hasPassword: true,
      googleLinked: true,
    );
  }

  @override
  Future<AuthTokens> login(String email, String password) async {
    final failure = loginFailure;
    if (failure != null) throw failure;
    return tokens;
  }

  @override
  Future<void> logout(String accessToken, String refreshToken) async =>
      logoutCount += 1;

  @override
  Future<AuthTokens> refresh(String refreshToken) async {
    refreshCount += 1;
    final failure = refreshFailure;
    if (failure != null) throw failure;
    return tokens;
  }

  @override
  Future<RegistrationResult> register(String email, String password) async {
    registeredEmail = email;
    return const RegistrationResult(
      message: 'Check your email.',
      proof: 'registration-proof-for-test',
    );
  }

  @override
  Future<String> requestPasswordReset(String email) async {
    resetEmail = email;
    return 'If the account can be processed, an email will be sent.';
  }

  @override
  Future<String> resendVerification(String email, String proof) async {
    return 'If the account can be processed, an email will be sent.';
  }

  @override
  Future<String> resetPassword(String token, String newPassword) async {
    return 'Password reset completed.';
  }

  @override
  Future<UserIdentity> unlinkGoogle(
    String accessToken,
    String currentPassword,
  ) async => tokens.user;

  @override
  Future<String> verifyEmail(String token, String proof) async =>
      'Email verified.';
}
