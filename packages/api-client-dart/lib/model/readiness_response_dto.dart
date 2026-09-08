//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//
// @dart=2.18

// ignore_for_file: unused_element, unused_import
// ignore_for_file: always_put_required_named_parameters_first
// ignore_for_file: constant_identifier_names
// ignore_for_file: lines_longer_than_80_chars

part of openapi.api;

class ReadinessResponseDto {
  /// Returns a new [ReadinessResponseDto] instance.
  ReadinessResponseDto({
    required this.status,
    required this.checks,
  });

  ReadinessResponseDtoStatusEnum status;

  DependencyChecksDto checks;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReadinessResponseDto &&
          other.status == status &&
          other.checks == checks;

  @override
  int get hashCode =>
      // ignore: unnecessary_parenthesis
      (status.hashCode) + (checks.hashCode);

  @override
  String toString() => 'ReadinessResponseDto[status=$status, checks=$checks]';

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{};
    json[r'status'] = this.status;
    json[r'checks'] = this.checks;
    return json;
  }

  /// Returns a new [ReadinessResponseDto] instance and imports its values from
  /// [value] if it's a [Map], null otherwise.
  // ignore: prefer_constructors_over_static_methods
  static ReadinessResponseDto? fromJson(dynamic value) {
    if (value is Map) {
      final json = value.cast<String, dynamic>();

      // Ensure that the map contains the required keys.
      // Note 1: the values aren't checked for validity beyond being non-null.
      // Note 2: this code is stripped in release mode!
      assert(() {
        requiredKeys.forEach((key) {
          assert(json.containsKey(key),
              'Required key "ReadinessResponseDto[$key]" is missing from JSON.');
          assert(json[key] != null,
              'Required key "ReadinessResponseDto[$key]" has a null value in JSON.');
        });
        return true;
      }());

      return ReadinessResponseDto(
        status: ReadinessResponseDtoStatusEnum.fromJson(json[r'status'])!,
        checks: DependencyChecksDto.fromJson(json[r'checks'])!,
      );
    }
    return null;
  }

  static List<ReadinessResponseDto> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <ReadinessResponseDto>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = ReadinessResponseDto.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }

  static Map<String, ReadinessResponseDto> mapFromJson(dynamic json) {
    final map = <String, ReadinessResponseDto>{};
    if (json is Map && json.isNotEmpty) {
      json = json.cast<String, dynamic>(); // ignore: parameter_assignments
      for (final entry in json.entries) {
        final value = ReadinessResponseDto.fromJson(entry.value);
        if (value != null) {
          map[entry.key] = value;
        }
      }
    }
    return map;
  }

  // maps a json object with a list of ReadinessResponseDto-objects as value to a dart map
  static Map<String, List<ReadinessResponseDto>> mapListFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final map = <String, List<ReadinessResponseDto>>{};
    if (json is Map && json.isNotEmpty) {
      // ignore: parameter_assignments
      json = json.cast<String, dynamic>();
      for (final entry in json.entries) {
        map[entry.key] = ReadinessResponseDto.listFromJson(
          entry.value,
          growable: growable,
        );
      }
    }
    return map;
  }

  /// The list of required keys that must be present in a JSON.
  static const requiredKeys = <String>{
    'status',
    'checks',
  };
}

class ReadinessResponseDtoStatusEnum {
  /// Instantiate a new enum with the provided [value].
  const ReadinessResponseDtoStatusEnum._(this.value);

  /// The underlying value of this enum member.
  final String value;

  @override
  String toString() => value;

  String toJson() => value;

  static const ok = ReadinessResponseDtoStatusEnum._(r'ok');
  static const degraded = ReadinessResponseDtoStatusEnum._(r'degraded');

  /// List of all possible values in this [enum][ReadinessResponseDtoStatusEnum].
  static const values = <ReadinessResponseDtoStatusEnum>[
    ok,
    degraded,
  ];

  static ReadinessResponseDtoStatusEnum? fromJson(dynamic value) =>
      ReadinessResponseDtoStatusEnumTypeTransformer().decode(value);

  static List<ReadinessResponseDtoStatusEnum> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <ReadinessResponseDtoStatusEnum>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = ReadinessResponseDtoStatusEnum.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }
}

/// Transformation class that can [encode] an instance of [ReadinessResponseDtoStatusEnum] to String,
/// and [decode] dynamic data back to [ReadinessResponseDtoStatusEnum].
class ReadinessResponseDtoStatusEnumTypeTransformer {
  factory ReadinessResponseDtoStatusEnumTypeTransformer() =>
      _instance ??= const ReadinessResponseDtoStatusEnumTypeTransformer._();

  const ReadinessResponseDtoStatusEnumTypeTransformer._();

  String encode(ReadinessResponseDtoStatusEnum data) => data.value;

  /// Decodes a [dynamic value][data] to a ReadinessResponseDtoStatusEnum.
  ///
  /// If [allowNull] is true and the [dynamic value][data] cannot be decoded successfully,
  /// then null is returned. However, if [allowNull] is false and the [dynamic value][data]
  /// cannot be decoded successfully, then an [UnimplementedError] is thrown.
  ///
  /// The [allowNull] is very handy when an API changes and a new enum value is added or removed,
  /// and users are still using an old app with the old code.
  ReadinessResponseDtoStatusEnum? decode(dynamic data,
      {bool allowNull = true}) {
    if (data != null) {
      switch (data) {
        case r'ok':
          return ReadinessResponseDtoStatusEnum.ok;
        case r'degraded':
          return ReadinessResponseDtoStatusEnum.degraded;
        default:
          if (!allowNull) {
            throw ArgumentError('Unknown enum value to decode: $data');
          }
      }
    }
    return null;
  }

  /// Singleton [ReadinessResponseDtoStatusEnumTypeTransformer] instance.
  static ReadinessResponseDtoStatusEnumTypeTransformer? _instance;
}
