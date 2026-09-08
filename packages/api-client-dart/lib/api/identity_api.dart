//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//
// @dart=2.18

// ignore_for_file: unused_element, unused_import
// ignore_for_file: always_put_required_named_parameters_first
// ignore_for_file: constant_identifier_names
// ignore_for_file: lines_longer_than_80_chars

part of openapi.api;

class IdentityApi {
  IdentityApi([ApiClient? apiClient])
      : apiClient = apiClient ?? defaultApiClient;

  final ApiClient apiClient;

  /// Register or sign in with a verified Google identity
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [GoogleAuthDto] googleAuthDto (required):
  Future<Response> authControllerGoogleAuthenticateV1WithHttpInfo(
    GoogleAuthDto googleAuthDto,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/google';

    // ignore: prefer_final_locals
    Object? postBody = googleAuthDto;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>['application/json'];

    return apiClient.invokeAPI(
      path,
      'POST',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Register or sign in with a verified Google identity
  ///
  /// Parameters:
  ///
  /// * [GoogleAuthDto] googleAuthDto (required):
  Future<AuthTokensDto?> authControllerGoogleAuthenticateV1(
    GoogleAuthDto googleAuthDto,
  ) async {
    final response = await authControllerGoogleAuthenticateV1WithHttpInfo(
      googleAuthDto,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'AuthTokensDto',
      ) as AuthTokensDto;
    }
    return null;
  }

  /// Explicitly link Google after password confirmation
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [LinkGoogleDto] linkGoogleDto (required):
  Future<Response> authControllerLinkGoogleV1WithHttpInfo(
    LinkGoogleDto linkGoogleDto,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/google/link';

    // ignore: prefer_final_locals
    Object? postBody = linkGoogleDto;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>['application/json'];

    return apiClient.invokeAPI(
      path,
      'POST',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Explicitly link Google after password confirmation
  ///
  /// Parameters:
  ///
  /// * [LinkGoogleDto] linkGoogleDto (required):
  Future<UserIdentityDto?> authControllerLinkGoogleV1(
    LinkGoogleDto linkGoogleDto,
  ) async {
    final response = await authControllerLinkGoogleV1WithHttpInfo(
      linkGoogleDto,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'UserIdentityDto',
      ) as UserIdentityDto;
    }
    return null;
  }

  /// List the current user's session families
  ///
  /// Note: This method returns the HTTP [Response].
  Future<Response> authControllerListSessionsV1WithHttpInfo() async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/sessions';

    // ignore: prefer_final_locals
    Object? postBody;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>[];

    return apiClient.invokeAPI(
      path,
      'GET',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// List the current user's session families
  Future<SessionListDto?> authControllerListSessionsV1() async {
    final response = await authControllerListSessionsV1WithHttpInfo();
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'SessionListDto',
      ) as SessionListDto;
    }
    return null;
  }

  /// Sign in with verified email and password
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [EmailPasswordDto] emailPasswordDto (required):
  Future<Response> authControllerLoginV1WithHttpInfo(
    EmailPasswordDto emailPasswordDto,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/login';

    // ignore: prefer_final_locals
    Object? postBody = emailPasswordDto;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>['application/json'];

    return apiClient.invokeAPI(
      path,
      'POST',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Sign in with verified email and password
  ///
  /// Parameters:
  ///
  /// * [EmailPasswordDto] emailPasswordDto (required):
  Future<AuthTokensDto?> authControllerLoginV1(
    EmailPasswordDto emailPasswordDto,
  ) async {
    final response = await authControllerLoginV1WithHttpInfo(
      emailPasswordDto,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'AuthTokensDto',
      ) as AuthTokensDto;
    }
    return null;
  }

  /// Revoke the current session
  ///
  /// Note: This method returns the HTTP [Response].
  Future<Response> authControllerLogoutV1WithHttpInfo() async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/logout';

    // ignore: prefer_final_locals
    Object? postBody;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>[];

    return apiClient.invokeAPI(
      path,
      'POST',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Revoke the current session
  Future<void> authControllerLogoutV1() async {
    final response = await authControllerLogoutV1WithHttpInfo();
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
  }

  /// Return the authenticated identity
  ///
  /// Note: This method returns the HTTP [Response].
  Future<Response> authControllerMeV1WithHttpInfo() async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/me';

    // ignore: prefer_final_locals
    Object? postBody;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>[];

    return apiClient.invokeAPI(
      path,
      'GET',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Return the authenticated identity
  Future<UserIdentityDto?> authControllerMeV1() async {
    final response = await authControllerMeV1WithHttpInfo();
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'UserIdentityDto',
      ) as UserIdentityDto;
    }
    return null;
  }

  /// Rotate a refresh token and issue a new access token
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [RefreshDto] refreshDto (required):
  Future<Response> authControllerRefreshV1WithHttpInfo(
    RefreshDto refreshDto,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/refresh';

    // ignore: prefer_final_locals
    Object? postBody = refreshDto;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>['application/json'];

    return apiClient.invokeAPI(
      path,
      'POST',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Rotate a refresh token and issue a new access token
  ///
  /// Parameters:
  ///
  /// * [RefreshDto] refreshDto (required):
  Future<AuthTokensDto?> authControllerRefreshV1(
    RefreshDto refreshDto,
  ) async {
    final response = await authControllerRefreshV1WithHttpInfo(
      refreshDto,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'AuthTokensDto',
      ) as AuthTokensDto;
    }
    return null;
  }

  /// Create an email/password account
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [EmailPasswordDto] emailPasswordDto (required):
  Future<Response> authControllerRegisterV1WithHttpInfo(
    EmailPasswordDto emailPasswordDto,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/register';

    // ignore: prefer_final_locals
    Object? postBody = emailPasswordDto;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>['application/json'];

    return apiClient.invokeAPI(
      path,
      'POST',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Create an email/password account
  ///
  /// Parameters:
  ///
  /// * [EmailPasswordDto] emailPasswordDto (required):
  Future<MessageResponseDto?> authControllerRegisterV1(
    EmailPasswordDto emailPasswordDto,
  ) async {
    final response = await authControllerRegisterV1WithHttpInfo(
      emailPasswordDto,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'MessageResponseDto',
      ) as MessageResponseDto;
    }
    return null;
  }

  /// Request a non-enumerating password reset email
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [EmailOnlyDto] emailOnlyDto (required):
  Future<Response> authControllerRequestPasswordResetV1WithHttpInfo(
    EmailOnlyDto emailOnlyDto,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/password/request-reset';

    // ignore: prefer_final_locals
    Object? postBody = emailOnlyDto;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>['application/json'];

    return apiClient.invokeAPI(
      path,
      'POST',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Request a non-enumerating password reset email
  ///
  /// Parameters:
  ///
  /// * [EmailOnlyDto] emailOnlyDto (required):
  Future<MessageResponseDto?> authControllerRequestPasswordResetV1(
    EmailOnlyDto emailOnlyDto,
  ) async {
    final response = await authControllerRequestPasswordResetV1WithHttpInfo(
      emailOnlyDto,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'MessageResponseDto',
      ) as MessageResponseDto;
    }
    return null;
  }

  /// Request another verification email
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [EmailOnlyDto] emailOnlyDto (required):
  Future<Response> authControllerResendVerificationV1WithHttpInfo(
    EmailOnlyDto emailOnlyDto,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/email/resend-verification';

    // ignore: prefer_final_locals
    Object? postBody = emailOnlyDto;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>['application/json'];

    return apiClient.invokeAPI(
      path,
      'POST',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Request another verification email
  ///
  /// Parameters:
  ///
  /// * [EmailOnlyDto] emailOnlyDto (required):
  Future<MessageResponseDto?> authControllerResendVerificationV1(
    EmailOnlyDto emailOnlyDto,
  ) async {
    final response = await authControllerResendVerificationV1WithHttpInfo(
      emailOnlyDto,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'MessageResponseDto',
      ) as MessageResponseDto;
    }
    return null;
  }

  /// Complete a single-use password reset
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [ResetPasswordDto] resetPasswordDto (required):
  Future<Response> authControllerResetPasswordV1WithHttpInfo(
    ResetPasswordDto resetPasswordDto,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/password/reset';

    // ignore: prefer_final_locals
    Object? postBody = resetPasswordDto;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>['application/json'];

    return apiClient.invokeAPI(
      path,
      'POST',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Complete a single-use password reset
  ///
  /// Parameters:
  ///
  /// * [ResetPasswordDto] resetPasswordDto (required):
  Future<MessageResponseDto?> authControllerResetPasswordV1(
    ResetPasswordDto resetPasswordDto,
  ) async {
    final response = await authControllerResetPasswordV1WithHttpInfo(
      resetPasswordDto,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'MessageResponseDto',
      ) as MessageResponseDto;
    }
    return null;
  }

  /// Revoke one owned session family
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [String] sessionId (required):
  Future<Response> authControllerRevokeSessionV1WithHttpInfo(
    String sessionId,
  ) async {
    // ignore: prefer_const_declarations
    final path =
        r'/v1/auth/sessions/{sessionId}'.replaceAll('{sessionId}', sessionId);

    // ignore: prefer_final_locals
    Object? postBody;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>[];

    return apiClient.invokeAPI(
      path,
      'DELETE',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Revoke one owned session family
  ///
  /// Parameters:
  ///
  /// * [String] sessionId (required):
  Future<void> authControllerRevokeSessionV1(
    String sessionId,
  ) async {
    final response = await authControllerRevokeSessionV1WithHttpInfo(
      sessionId,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
  }

  /// Unlink Google while retaining password login
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [UnlinkGoogleDto] unlinkGoogleDto (required):
  Future<Response> authControllerUnlinkGoogleV1WithHttpInfo(
    UnlinkGoogleDto unlinkGoogleDto,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/google/link';

    // ignore: prefer_final_locals
    Object? postBody = unlinkGoogleDto;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>['application/json'];

    return apiClient.invokeAPI(
      path,
      'DELETE',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Unlink Google while retaining password login
  ///
  /// Parameters:
  ///
  /// * [UnlinkGoogleDto] unlinkGoogleDto (required):
  Future<UserIdentityDto?> authControllerUnlinkGoogleV1(
    UnlinkGoogleDto unlinkGoogleDto,
  ) async {
    final response = await authControllerUnlinkGoogleV1WithHttpInfo(
      unlinkGoogleDto,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'UserIdentityDto',
      ) as UserIdentityDto;
    }
    return null;
  }

  /// Development-friendly email verification link
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [String] token (required):
  Future<Response> authControllerVerifyEmailLinkV1WithHttpInfo(
    String token,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/email/verify';

    // ignore: prefer_final_locals
    Object? postBody;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    queryParams.addAll(_queryParams('', 'token', token));

    const contentTypes = <String>[];

    return apiClient.invokeAPI(
      path,
      'GET',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Development-friendly email verification link
  ///
  /// Parameters:
  ///
  /// * [String] token (required):
  Future<MessageResponseDto?> authControllerVerifyEmailLinkV1(
    String token,
  ) async {
    final response = await authControllerVerifyEmailLinkV1WithHttpInfo(
      token,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'MessageResponseDto',
      ) as MessageResponseDto;
    }
    return null;
  }

  /// Verify an email with a single-use token
  ///
  /// Note: This method returns the HTTP [Response].
  ///
  /// Parameters:
  ///
  /// * [TokenDto] tokenDto (required):
  Future<Response> authControllerVerifyEmailV1WithHttpInfo(
    TokenDto tokenDto,
  ) async {
    // ignore: prefer_const_declarations
    final path = r'/v1/auth/email/verify';

    // ignore: prefer_final_locals
    Object? postBody = tokenDto;

    final queryParams = <QueryParam>[];
    final headerParams = <String, String>{};
    final formParams = <String, String>{};

    const contentTypes = <String>['application/json'];

    return apiClient.invokeAPI(
      path,
      'POST',
      queryParams,
      postBody,
      headerParams,
      formParams,
      contentTypes.isEmpty ? null : contentTypes.first,
    );
  }

  /// Verify an email with a single-use token
  ///
  /// Parameters:
  ///
  /// * [TokenDto] tokenDto (required):
  Future<MessageResponseDto?> authControllerVerifyEmailV1(
    TokenDto tokenDto,
  ) async {
    final response = await authControllerVerifyEmailV1WithHttpInfo(
      tokenDto,
    );
    if (response.statusCode >= HttpStatus.badRequest) {
      throw ApiException(response.statusCode, await _decodeBodyBytes(response));
    }
    // When a remote server returns no body with a status of 204, we shall not decode it.
    // At the time of writing this, `dart:convert` will throw an "Unexpected end of input"
    // FormatException when trying to decode an empty string.
    if (response.body.isNotEmpty &&
        response.statusCode != HttpStatus.noContent) {
      return await apiClient.deserializeAsync(
        await _decodeBodyBytes(response),
        'MessageResponseDto',
      ) as MessageResponseDto;
    }
    return null;
  }
}
