//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//
// @dart=2.18

// ignore_for_file: unused_element, unused_import
// ignore_for_file: always_put_required_named_parameters_first
// ignore_for_file: constant_identifier_names
// ignore_for_file: lines_longer_than_80_chars

part of openapi.api;

class DependencyChecksDto {
  /// Returns a new [DependencyChecksDto] instance.
  DependencyChecksDto({
    required this.postgres,
    required this.redis,
  });

  DependencyChecksDtoPostgresEnum postgres;

  DependencyChecksDtoRedisEnum redis;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DependencyChecksDto &&
          other.postgres == postgres &&
          other.redis == redis;

  @override
  int get hashCode =>
      // ignore: unnecessary_parenthesis
      (postgres.hashCode) + (redis.hashCode);

  @override
  String toString() => 'DependencyChecksDto[postgres=$postgres, redis=$redis]';

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{};
    json[r'postgres'] = this.postgres;
    json[r'redis'] = this.redis;
    return json;
  }

  /// Returns a new [DependencyChecksDto] instance and imports its values from
  /// [value] if it's a [Map], null otherwise.
  // ignore: prefer_constructors_over_static_methods
  static DependencyChecksDto? fromJson(dynamic value) {
    if (value is Map) {
      final json = value.cast<String, dynamic>();

      // Ensure that the map contains the required keys.
      // Note 1: the values aren't checked for validity beyond being non-null.
      // Note 2: this code is stripped in release mode!
      assert(() {
        requiredKeys.forEach((key) {
          assert(json.containsKey(key),
              'Required key "DependencyChecksDto[$key]" is missing from JSON.');
          assert(json[key] != null,
              'Required key "DependencyChecksDto[$key]" has a null value in JSON.');
        });
        return true;
      }());

      return DependencyChecksDto(
        postgres: DependencyChecksDtoPostgresEnum.fromJson(json[r'postgres'])!,
        redis: DependencyChecksDtoRedisEnum.fromJson(json[r'redis'])!,
      );
    }
    return null;
  }

  static List<DependencyChecksDto> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <DependencyChecksDto>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = DependencyChecksDto.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }

  static Map<String, DependencyChecksDto> mapFromJson(dynamic json) {
    final map = <String, DependencyChecksDto>{};
    if (json is Map && json.isNotEmpty) {
      json = json.cast<String, dynamic>(); // ignore: parameter_assignments
      for (final entry in json.entries) {
        final value = DependencyChecksDto.fromJson(entry.value);
        if (value != null) {
          map[entry.key] = value;
        }
      }
    }
    return map;
  }

  // maps a json object with a list of DependencyChecksDto-objects as value to a dart map
  static Map<String, List<DependencyChecksDto>> mapListFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final map = <String, List<DependencyChecksDto>>{};
    if (json is Map && json.isNotEmpty) {
      // ignore: parameter_assignments
      json = json.cast<String, dynamic>();
      for (final entry in json.entries) {
        map[entry.key] = DependencyChecksDto.listFromJson(
          entry.value,
          growable: growable,
        );
      }
    }
    return map;
  }

  /// The list of required keys that must be present in a JSON.
  static const requiredKeys = <String>{
    'postgres',
    'redis',
  };
}

class DependencyChecksDtoPostgresEnum {
  /// Instantiate a new enum with the provided [value].
  const DependencyChecksDtoPostgresEnum._(this.value);

  /// The underlying value of this enum member.
  final String value;

  @override
  String toString() => value;

  String toJson() => value;

  static const up = DependencyChecksDtoPostgresEnum._(r'up');
  static const down = DependencyChecksDtoPostgresEnum._(r'down');

  /// List of all possible values in this [enum][DependencyChecksDtoPostgresEnum].
  static const values = <DependencyChecksDtoPostgresEnum>[
    up,
    down,
  ];

  static DependencyChecksDtoPostgresEnum? fromJson(dynamic value) =>
      DependencyChecksDtoPostgresEnumTypeTransformer().decode(value);

  static List<DependencyChecksDtoPostgresEnum> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <DependencyChecksDtoPostgresEnum>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = DependencyChecksDtoPostgresEnum.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }
}

/// Transformation class that can [encode] an instance of [DependencyChecksDtoPostgresEnum] to String,
/// and [decode] dynamic data back to [DependencyChecksDtoPostgresEnum].
class DependencyChecksDtoPostgresEnumTypeTransformer {
  factory DependencyChecksDtoPostgresEnumTypeTransformer() =>
      _instance ??= const DependencyChecksDtoPostgresEnumTypeTransformer._();

  const DependencyChecksDtoPostgresEnumTypeTransformer._();

  String encode(DependencyChecksDtoPostgresEnum data) => data.value;

  /// Decodes a [dynamic value][data] to a DependencyChecksDtoPostgresEnum.
  ///
  /// If [allowNull] is true and the [dynamic value][data] cannot be decoded successfully,
  /// then null is returned. However, if [allowNull] is false and the [dynamic value][data]
  /// cannot be decoded successfully, then an [UnimplementedError] is thrown.
  ///
  /// The [allowNull] is very handy when an API changes and a new enum value is added or removed,
  /// and users are still using an old app with the old code.
  DependencyChecksDtoPostgresEnum? decode(dynamic data,
      {bool allowNull = true}) {
    if (data != null) {
      switch (data) {
        case r'up':
          return DependencyChecksDtoPostgresEnum.up;
        case r'down':
          return DependencyChecksDtoPostgresEnum.down;
        default:
          if (!allowNull) {
            throw ArgumentError('Unknown enum value to decode: $data');
          }
      }
    }
    return null;
  }

  /// Singleton [DependencyChecksDtoPostgresEnumTypeTransformer] instance.
  static DependencyChecksDtoPostgresEnumTypeTransformer? _instance;
}

class DependencyChecksDtoRedisEnum {
  /// Instantiate a new enum with the provided [value].
  const DependencyChecksDtoRedisEnum._(this.value);

  /// The underlying value of this enum member.
  final String value;

  @override
  String toString() => value;

  String toJson() => value;

  static const up = DependencyChecksDtoRedisEnum._(r'up');
  static const down = DependencyChecksDtoRedisEnum._(r'down');

  /// List of all possible values in this [enum][DependencyChecksDtoRedisEnum].
  static const values = <DependencyChecksDtoRedisEnum>[
    up,
    down,
  ];

  static DependencyChecksDtoRedisEnum? fromJson(dynamic value) =>
      DependencyChecksDtoRedisEnumTypeTransformer().decode(value);

  static List<DependencyChecksDtoRedisEnum> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <DependencyChecksDtoRedisEnum>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = DependencyChecksDtoRedisEnum.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }
}

/// Transformation class that can [encode] an instance of [DependencyChecksDtoRedisEnum] to String,
/// and [decode] dynamic data back to [DependencyChecksDtoRedisEnum].
class DependencyChecksDtoRedisEnumTypeTransformer {
  factory DependencyChecksDtoRedisEnumTypeTransformer() =>
      _instance ??= const DependencyChecksDtoRedisEnumTypeTransformer._();

  const DependencyChecksDtoRedisEnumTypeTransformer._();

  String encode(DependencyChecksDtoRedisEnum data) => data.value;

  /// Decodes a [dynamic value][data] to a DependencyChecksDtoRedisEnum.
  ///
  /// If [allowNull] is true and the [dynamic value][data] cannot be decoded successfully,
  /// then null is returned. However, if [allowNull] is false and the [dynamic value][data]
  /// cannot be decoded successfully, then an [UnimplementedError] is thrown.
  ///
  /// The [allowNull] is very handy when an API changes and a new enum value is added or removed,
  /// and users are still using an old app with the old code.
  DependencyChecksDtoRedisEnum? decode(dynamic data, {bool allowNull = true}) {
    if (data != null) {
      switch (data) {
        case r'up':
          return DependencyChecksDtoRedisEnum.up;
        case r'down':
          return DependencyChecksDtoRedisEnum.down;
        default:
          if (!allowNull) {
            throw ArgumentError('Unknown enum value to decode: $data');
          }
      }
    }
    return null;
  }

  /// Singleton [DependencyChecksDtoRedisEnumTypeTransformer] instance.
  static DependencyChecksDtoRedisEnumTypeTransformer? _instance;
}
