enum GoogleAuthIntent { signIn, register }

class UserIdentity {
  const UserIdentity({
    required this.id,
    required this.email,
    required this.emailVerified,
    required this.status,
    required this.hasPassword,
    required this.googleLinked,
  });

  factory UserIdentity.fromJson(Map<String, Object?> json) {
    return UserIdentity(
      id: json['id']! as String,
      email: json['email']! as String,
      emailVerified: json['emailVerified']! as bool,
      status: json['status']! as String,
      hasPassword: json['hasPassword']! as bool,
      googleLinked: json['googleLinked']! as bool,
    );
  }

  final String id;
  final String email;
  final bool emailVerified;
  final String status;
  final bool hasPassword;
  final bool googleLinked;
}

class RegistrationResult {
  const RegistrationResult({required this.message, required this.proof});

  final String message;
  final String proof;
}

class AuthTokens {
  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.user,
  });

  factory AuthTokens.fromJson(Map<String, Object?> json) {
    return AuthTokens(
      accessToken: json['accessToken']! as String,
      refreshToken: json['refreshToken']! as String,
      expiresIn: json['expiresIn']! as int,
      user: UserIdentity.fromJson(json['user']! as Map<String, Object?>),
    );
  }

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final UserIdentity user;
}

class FieldError {
  const FieldError({required this.field, required this.message});

  factory FieldError.fromJson(Object? json) {
    final map = json is Map<String, Object?> ? json : const <String, Object?>{};
    return FieldError(
      field: map['field'] as String? ?? '',
      message: map['message'] as String? ?? '',
    );
  }

  final String field;
  final String message;
}

class ApiFailure implements Exception {
  const ApiFailure({
    required this.message,
    this.code = 'REQUEST_FAILED',
    this.statusCode,
    this.fieldErrors = const [],
  });

  final String code;
  final String message;
  final int? statusCode;
  final List<FieldError> fieldErrors;

  @override
  String toString() => message;
}
