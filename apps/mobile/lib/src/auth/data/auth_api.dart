import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:music_room_api/api.dart' as generated;

import '../domain/auth_models.dart';
import 'client_metadata.dart';

abstract interface class AuthApi {
  Uri get baseUrl;

  set baseUrl(Uri value);

  Future<String> register(String email, String password);
  Future<String> resendVerification(String email);
  Future<String> verifyEmail(String token);
  Future<AuthTokens> login(String email, String password);
  Future<AuthTokens> refresh(String refreshToken);
  Future<void> logout(String accessToken);
  Future<String> requestPasswordReset(String email);
  Future<String> resetPassword(String token, String newPassword);
  Future<AuthTokens> google(String idToken, GoogleAuthIntent intent);
  Future<UserIdentity> linkGoogle(
    String accessToken,
    String idToken,
    String currentPassword,
  );
  Future<UserIdentity> unlinkGoogle(String accessToken, String currentPassword);
}

class HttpAuthApi implements AuthApi {
  HttpAuthApi(this.baseUrl, this._metadata, {http.Client? client})
    : _httpClient = client;

  @override
  Uri baseUrl;
  final ClientMetadataProvider _metadata;
  final http.Client? _httpClient;

  @override
  Future<String> register(String email, String password) async {
    final result = await _call(
      (api) => api.authControllerRegisterV1(
        generated.EmailPasswordDto(email: email, password: password),
      ),
    );
    return result.message;
  }

  @override
  Future<String> resendVerification(String email) async {
    final result = await _call(
      (api) => api.authControllerResendVerificationV1(
        generated.EmailOnlyDto(email: email),
      ),
    );
    return result.message;
  }

  @override
  Future<String> verifyEmail(String token) async {
    final result = await _call(
      (api) =>
          api.authControllerVerifyEmailV1(generated.TokenDto(token: token)),
    );
    return result.message;
  }

  @override
  Future<AuthTokens> login(String email, String password) async {
    final result = await _call(
      (api) => api.authControllerLoginV1(
        generated.EmailPasswordDto(email: email, password: password),
      ),
    );
    return _tokens(result);
  }

  @override
  Future<AuthTokens> refresh(String refreshToken) async {
    final result = await _call(
      (api) => api.authControllerRefreshV1(
        generated.RefreshDto(refreshToken: refreshToken),
      ),
    );
    return _tokens(result);
  }

  @override
  Future<void> logout(String accessToken) {
    return _callVoid(
      (api) => api.authControllerLogoutV1(),
      accessToken: accessToken,
    );
  }

  @override
  Future<String> requestPasswordReset(String email) async {
    final result = await _call(
      (api) => api.authControllerRequestPasswordResetV1(
        generated.EmailOnlyDto(email: email),
      ),
    );
    return result.message;
  }

  @override
  Future<String> resetPassword(String token, String newPassword) async {
    final result = await _call(
      (api) => api.authControllerResetPasswordV1(
        generated.ResetPasswordDto(token: token, newPassword: newPassword),
      ),
    );
    return result.message;
  }

  @override
  Future<AuthTokens> google(String idToken, GoogleAuthIntent intent) async {
    final result = await _call(
      (api) => api.authControllerGoogleAuthenticateV1(
        generated.GoogleAuthDto(
          idToken: idToken,
          intent: intent == GoogleAuthIntent.register
              ? generated.GoogleAuthDtoIntentEnum.register
              : generated.GoogleAuthDtoIntentEnum.signIn,
        ),
      ),
    );
    return _tokens(result);
  }

  @override
  Future<UserIdentity> linkGoogle(
    String accessToken,
    String idToken,
    String currentPassword,
  ) async {
    final result = await _call(
      (api) => api.authControllerLinkGoogleV1(
        generated.LinkGoogleDto(
          idToken: idToken,
          currentPassword: currentPassword,
        ),
      ),
      accessToken: accessToken,
    );
    return _user(result);
  }

  @override
  Future<UserIdentity> unlinkGoogle(
    String accessToken,
    String currentPassword,
  ) async {
    final result = await _call(
      (api) => api.authControllerUnlinkGoogleV1(
        generated.UnlinkGoogleDto(currentPassword: currentPassword),
      ),
      accessToken: accessToken,
    );
    return _user(result);
  }

  Future<T> _call<T>(
    Future<T?> Function(generated.IdentityApi api) operation, {
    String? accessToken,
  }) async {
    try {
      final result = await operation(await _identityApi(accessToken))
          .timeout(const Duration(seconds: 10));
      if (result == null) {
        throw const ApiFailure(message: 'The backend response was incomplete.');
      }
      return result;
    } on generated.ApiException catch (error) {
      throw _mapFailure(error);
    } on ApiFailure {
      rethrow;
    } on Object {
      throw const ApiFailure(message: 'The backend is unavailable.');
    }
  }

  Future<void> _callVoid(
    Future<void> Function(generated.IdentityApi api) operation, {
    String? accessToken,
  }) async {
    try {
      await operation(await _identityApi(accessToken))
          .timeout(const Duration(seconds: 10));
    } on generated.ApiException catch (error) {
      throw _mapFailure(error);
    } on Object {
      throw const ApiFailure(message: 'The backend is unavailable.');
    }
  }

  Future<generated.IdentityApi> _identityApi(String? accessToken) async {
    final authentication = generated.HttpBearerAuth();
    if (accessToken != null) authentication.accessToken = accessToken;
    final client = generated.ApiClient(
      basePath: baseUrl.toString(),
      authentication: authentication,
    );
    final injectedClient = _httpClient;
    if (injectedClient != null) client.client = injectedClient;
    (await _metadata.headers()).forEach(client.addDefaultHeader);
    return generated.IdentityApi(client);
  }

  ApiFailure _mapFailure(generated.ApiException error) {
    try {
      final decoded = jsonDecode(error.message ?? '');
      if (decoded is Map<String, Object?>) {
        return ApiFailure(
          statusCode: error.code,
          code: decoded['code'] as String? ?? 'REQUEST_FAILED',
          message: decoded['message'] as String? ?? 'The request failed.',
        );
      }
    } on FormatException {
      // Fall through to a stable transport-level error.
    }
    return ApiFailure(
      statusCode: error.code,
      message: error.code == 400
          ? 'The backend is unavailable.'
          : 'The request failed with HTTP ${error.code}.',
    );
  }

  AuthTokens _tokens(generated.AuthTokensDto dto) {
    return AuthTokens(
      accessToken: dto.accessToken,
      refreshToken: dto.refreshToken,
      expiresIn: dto.expiresIn.toInt(),
      user: _user(dto.user),
    );
  }

  UserIdentity _user(generated.UserIdentityDto dto) {
    return UserIdentity(
      id: dto.id,
      email: dto.email,
      emailVerified: dto.emailVerified,
      status: dto.status.value,
      hasPassword: dto.hasPassword,
      googleLinked: dto.googleLinked,
    );
  }
}
