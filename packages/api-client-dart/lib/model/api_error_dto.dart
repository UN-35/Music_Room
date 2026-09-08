//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//
// @dart=2.18

// ignore_for_file: unused_element, unused_import
// ignore_for_file: always_put_required_named_parameters_first
// ignore_for_file: constant_identifier_names
// ignore_for_file: lines_longer_than_80_chars

part of openapi.api;

class ApiErrorDto {
  /// Returns a new [ApiErrorDto] instance.
  ApiErrorDto({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  num statusCode;

  String code;

  String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ApiErrorDto &&
          other.statusCode == statusCode &&
          other.code == code &&
          other.message == message;

  @override
  int get hashCode =>
      // ignore: unnecessary_parenthesis
      (statusCode.hashCode) + (code.hashCode) + (message.hashCode);

  @override
  String toString() =>
      'ApiErrorDto[statusCode=$statusCode, code=$code, message=$message]';

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{};
    json[r'statusCode'] = this.statusCode;
    json[r'code'] = this.code;
    json[r'message'] = this.message;
    return json;
  }

  /// Returns a new [ApiErrorDto] instance and imports its values from
  /// [value] if it's a [Map], null otherwise.
  // ignore: prefer_constructors_over_static_methods
  static ApiErrorDto? fromJson(dynamic value) {
    if (value is Map) {
      final json = value.cast<String, dynamic>();

      // Ensure that the map contains the required keys.
      // Note 1: the values aren't checked for validity beyond being non-null.
      // Note 2: this code is stripped in release mode!
      assert(() {
        requiredKeys.forEach((key) {
          assert(json.containsKey(key),
              'Required key "ApiErrorDto[$key]" is missing from JSON.');
          assert(json[key] != null,
              'Required key "ApiErrorDto[$key]" has a null value in JSON.');
        });
        return true;
      }());

      return ApiErrorDto(
        statusCode: num.parse('${json[r'statusCode']}'),
        code: mapValueOfType<String>(json, r'code')!,
        message: mapValueOfType<String>(json, r'message')!,
      );
    }
    return null;
  }

  static List<ApiErrorDto> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <ApiErrorDto>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = ApiErrorDto.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }

  static Map<String, ApiErrorDto> mapFromJson(dynamic json) {
    final map = <String, ApiErrorDto>{};
    if (json is Map && json.isNotEmpty) {
      json = json.cast<String, dynamic>(); // ignore: parameter_assignments
      for (final entry in json.entries) {
        final value = ApiErrorDto.fromJson(entry.value);
        if (value != null) {
          map[entry.key] = value;
        }
      }
    }
    return map;
  }

  // maps a json object with a list of ApiErrorDto-objects as value to a dart map
  static Map<String, List<ApiErrorDto>> mapListFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final map = <String, List<ApiErrorDto>>{};
    if (json is Map && json.isNotEmpty) {
      // ignore: parameter_assignments
      json = json.cast<String, dynamic>();
      for (final entry in json.entries) {
        map[entry.key] = ApiErrorDto.listFromJson(
          entry.value,
          growable: growable,
        );
      }
    }
    return map;
  }

  /// The list of required keys that must be present in a JSON.
  static const requiredKeys = <String>{
    'statusCode',
    'code',
    'message',
  };
}
