//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//
// @dart=2.18

// ignore_for_file: unused_element, unused_import
// ignore_for_file: always_put_required_named_parameters_first
// ignore_for_file: constant_identifier_names
// ignore_for_file: lines_longer_than_80_chars

part of openapi.api;

class GoogleAuthDto {
  /// Returns a new [GoogleAuthDto] instance.
  GoogleAuthDto({
    required this.idToken,
    required this.intent,
  });

  /// Google-issued ID token
  String idToken;

  GoogleAuthDtoIntentEnum intent;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GoogleAuthDto &&
          other.idToken == idToken &&
          other.intent == intent;

  @override
  int get hashCode =>
      // ignore: unnecessary_parenthesis
      (idToken.hashCode) + (intent.hashCode);

  @override
  String toString() => 'GoogleAuthDto[idToken=$idToken, intent=$intent]';

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{};
    json[r'idToken'] = this.idToken;
    json[r'intent'] = this.intent;
    return json;
  }

  /// Returns a new [GoogleAuthDto] instance and imports its values from
  /// [value] if it's a [Map], null otherwise.
  // ignore: prefer_constructors_over_static_methods
  static GoogleAuthDto? fromJson(dynamic value) {
    if (value is Map) {
      final json = value.cast<String, dynamic>();

      // Ensure that the map contains the required keys.
      // Note 1: the values aren't checked for validity beyond being non-null.
      // Note 2: this code is stripped in release mode!
      assert(() {
        requiredKeys.forEach((key) {
          assert(json.containsKey(key),
              'Required key "GoogleAuthDto[$key]" is missing from JSON.');
          assert(json[key] != null,
              'Required key "GoogleAuthDto[$key]" has a null value in JSON.');
        });
        return true;
      }());

      return GoogleAuthDto(
        idToken: mapValueOfType<String>(json, r'idToken')!,
        intent: GoogleAuthDtoIntentEnum.fromJson(json[r'intent'])!,
      );
    }
    return null;
  }

  static List<GoogleAuthDto> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <GoogleAuthDto>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = GoogleAuthDto.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }

  static Map<String, GoogleAuthDto> mapFromJson(dynamic json) {
    final map = <String, GoogleAuthDto>{};
    if (json is Map && json.isNotEmpty) {
      json = json.cast<String, dynamic>(); // ignore: parameter_assignments
      for (final entry in json.entries) {
        final value = GoogleAuthDto.fromJson(entry.value);
        if (value != null) {
          map[entry.key] = value;
        }
      }
    }
    return map;
  }

  // maps a json object with a list of GoogleAuthDto-objects as value to a dart map
  static Map<String, List<GoogleAuthDto>> mapListFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final map = <String, List<GoogleAuthDto>>{};
    if (json is Map && json.isNotEmpty) {
      // ignore: parameter_assignments
      json = json.cast<String, dynamic>();
      for (final entry in json.entries) {
        map[entry.key] = GoogleAuthDto.listFromJson(
          entry.value,
          growable: growable,
        );
      }
    }
    return map;
  }

  /// The list of required keys that must be present in a JSON.
  static const requiredKeys = <String>{
    'idToken',
    'intent',
  };
}

class GoogleAuthDtoIntentEnum {
  /// Instantiate a new enum with the provided [value].
  const GoogleAuthDtoIntentEnum._(this.value);

  /// The underlying value of this enum member.
  final String value;

  @override
  String toString() => value;

  String toJson() => value;

  static const signIn = GoogleAuthDtoIntentEnum._(r'sign_in');
  static const register = GoogleAuthDtoIntentEnum._(r'register');

  /// List of all possible values in this [enum][GoogleAuthDtoIntentEnum].
  static const values = <GoogleAuthDtoIntentEnum>[
    signIn,
    register,
  ];

  static GoogleAuthDtoIntentEnum? fromJson(dynamic value) =>
      GoogleAuthDtoIntentEnumTypeTransformer().decode(value);

  static List<GoogleAuthDtoIntentEnum> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <GoogleAuthDtoIntentEnum>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = GoogleAuthDtoIntentEnum.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }
}

/// Transformation class that can [encode] an instance of [GoogleAuthDtoIntentEnum] to String,
/// and [decode] dynamic data back to [GoogleAuthDtoIntentEnum].
class GoogleAuthDtoIntentEnumTypeTransformer {
  factory GoogleAuthDtoIntentEnumTypeTransformer() =>
      _instance ??= const GoogleAuthDtoIntentEnumTypeTransformer._();

  const GoogleAuthDtoIntentEnumTypeTransformer._();

  String encode(GoogleAuthDtoIntentEnum data) => data.value;

  /// Decodes a [dynamic value][data] to a GoogleAuthDtoIntentEnum.
  ///
  /// If [allowNull] is true and the [dynamic value][data] cannot be decoded successfully,
  /// then null is returned. However, if [allowNull] is false and the [dynamic value][data]
  /// cannot be decoded successfully, then an [UnimplementedError] is thrown.
  ///
  /// The [allowNull] is very handy when an API changes and a new enum value is added or removed,
  /// and users are still using an old app with the old code.
  GoogleAuthDtoIntentEnum? decode(dynamic data, {bool allowNull = true}) {
    if (data != null) {
      switch (data) {
        case r'sign_in':
          return GoogleAuthDtoIntentEnum.signIn;
        case r'register':
          return GoogleAuthDtoIntentEnum.register;
        default:
          if (!allowNull) {
            throw ArgumentError('Unknown enum value to decode: $data');
          }
      }
    }
    return null;
  }

  /// Singleton [GoogleAuthDtoIntentEnumTypeTransformer] instance.
  static GoogleAuthDtoIntentEnumTypeTransformer? _instance;
}
