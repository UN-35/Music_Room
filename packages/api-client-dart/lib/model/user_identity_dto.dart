//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//
// @dart=2.18

// ignore_for_file: unused_element, unused_import
// ignore_for_file: always_put_required_named_parameters_first
// ignore_for_file: constant_identifier_names
// ignore_for_file: lines_longer_than_80_chars

part of openapi.api;

class UserIdentityDto {
  /// Returns a new [UserIdentityDto] instance.
  UserIdentityDto({
    required this.id,
    required this.email,
    required this.emailVerified,
    required this.status,
    required this.hasPassword,
    required this.googleLinked,
  });

  String id;

  String email;

  bool emailVerified;

  UserIdentityDtoStatusEnum status;

  bool hasPassword;

  bool googleLinked;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserIdentityDto &&
          other.id == id &&
          other.email == email &&
          other.emailVerified == emailVerified &&
          other.status == status &&
          other.hasPassword == hasPassword &&
          other.googleLinked == googleLinked;

  @override
  int get hashCode =>
      // ignore: unnecessary_parenthesis
      (id.hashCode) +
      (email.hashCode) +
      (emailVerified.hashCode) +
      (status.hashCode) +
      (hasPassword.hashCode) +
      (googleLinked.hashCode);

  @override
  String toString() =>
      'UserIdentityDto[id=$id, email=$email, emailVerified=$emailVerified, status=$status, hasPassword=$hasPassword, googleLinked=$googleLinked]';

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{};
    json[r'id'] = this.id;
    json[r'email'] = this.email;
    json[r'emailVerified'] = this.emailVerified;
    json[r'status'] = this.status;
    json[r'hasPassword'] = this.hasPassword;
    json[r'googleLinked'] = this.googleLinked;
    return json;
  }

  /// Returns a new [UserIdentityDto] instance and imports its values from
  /// [value] if it's a [Map], null otherwise.
  // ignore: prefer_constructors_over_static_methods
  static UserIdentityDto? fromJson(dynamic value) {
    if (value is Map) {
      final json = value.cast<String, dynamic>();

      // Ensure that the map contains the required keys.
      // Note 1: the values aren't checked for validity beyond being non-null.
      // Note 2: this code is stripped in release mode!
      assert(() {
        requiredKeys.forEach((key) {
          assert(json.containsKey(key),
              'Required key "UserIdentityDto[$key]" is missing from JSON.');
          assert(json[key] != null,
              'Required key "UserIdentityDto[$key]" has a null value in JSON.');
        });
        return true;
      }());

      return UserIdentityDto(
        id: mapValueOfType<String>(json, r'id')!,
        email: mapValueOfType<String>(json, r'email')!,
        emailVerified: mapValueOfType<bool>(json, r'emailVerified')!,
        status: UserIdentityDtoStatusEnum.fromJson(json[r'status'])!,
        hasPassword: mapValueOfType<bool>(json, r'hasPassword')!,
        googleLinked: mapValueOfType<bool>(json, r'googleLinked')!,
      );
    }
    return null;
  }

  static List<UserIdentityDto> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <UserIdentityDto>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = UserIdentityDto.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }

  static Map<String, UserIdentityDto> mapFromJson(dynamic json) {
    final map = <String, UserIdentityDto>{};
    if (json is Map && json.isNotEmpty) {
      json = json.cast<String, dynamic>(); // ignore: parameter_assignments
      for (final entry in json.entries) {
        final value = UserIdentityDto.fromJson(entry.value);
        if (value != null) {
          map[entry.key] = value;
        }
      }
    }
    return map;
  }

  // maps a json object with a list of UserIdentityDto-objects as value to a dart map
  static Map<String, List<UserIdentityDto>> mapListFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final map = <String, List<UserIdentityDto>>{};
    if (json is Map && json.isNotEmpty) {
      // ignore: parameter_assignments
      json = json.cast<String, dynamic>();
      for (final entry in json.entries) {
        map[entry.key] = UserIdentityDto.listFromJson(
          entry.value,
          growable: growable,
        );
      }
    }
    return map;
  }

  /// The list of required keys that must be present in a JSON.
  static const requiredKeys = <String>{
    'id',
    'email',
    'emailVerified',
    'status',
    'hasPassword',
    'googleLinked',
  };
}

class UserIdentityDtoStatusEnum {
  /// Instantiate a new enum with the provided [value].
  const UserIdentityDtoStatusEnum._(this.value);

  /// The underlying value of this enum member.
  final String value;

  @override
  String toString() => value;

  String toJson() => value;

  static const active = UserIdentityDtoStatusEnum._(r'active');
  static const disabled = UserIdentityDtoStatusEnum._(r'disabled');

  /// List of all possible values in this [enum][UserIdentityDtoStatusEnum].
  static const values = <UserIdentityDtoStatusEnum>[
    active,
    disabled,
  ];

  static UserIdentityDtoStatusEnum? fromJson(dynamic value) =>
      UserIdentityDtoStatusEnumTypeTransformer().decode(value);

  static List<UserIdentityDtoStatusEnum> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <UserIdentityDtoStatusEnum>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = UserIdentityDtoStatusEnum.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }
}

/// Transformation class that can [encode] an instance of [UserIdentityDtoStatusEnum] to String,
/// and [decode] dynamic data back to [UserIdentityDtoStatusEnum].
class UserIdentityDtoStatusEnumTypeTransformer {
  factory UserIdentityDtoStatusEnumTypeTransformer() =>
      _instance ??= const UserIdentityDtoStatusEnumTypeTransformer._();

  const UserIdentityDtoStatusEnumTypeTransformer._();

  String encode(UserIdentityDtoStatusEnum data) => data.value;

  /// Decodes a [dynamic value][data] to a UserIdentityDtoStatusEnum.
  ///
  /// If [allowNull] is true and the [dynamic value][data] cannot be decoded successfully,
  /// then null is returned. However, if [allowNull] is false and the [dynamic value][data]
  /// cannot be decoded successfully, then an [UnimplementedError] is thrown.
  ///
  /// The [allowNull] is very handy when an API changes and a new enum value is added or removed,
  /// and users are still using an old app with the old code.
  UserIdentityDtoStatusEnum? decode(dynamic data, {bool allowNull = true}) {
    if (data != null) {
      switch (data) {
        case r'active':
          return UserIdentityDtoStatusEnum.active;
        case r'disabled':
          return UserIdentityDtoStatusEnum.disabled;
        default:
          if (!allowNull) {
            throw ArgumentError('Unknown enum value to decode: $data');
          }
      }
    }
    return null;
  }

  /// Singleton [UserIdentityDtoStatusEnumTypeTransformer] instance.
  static UserIdentityDtoStatusEnumTypeTransformer? _instance;
}
