//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//
// @dart=2.18

// ignore_for_file: unused_element, unused_import
// ignore_for_file: always_put_required_named_parameters_first
// ignore_for_file: constant_identifier_names
// ignore_for_file: lines_longer_than_80_chars

part of openapi.api;

class MessageResponseDto {
  /// Returns a new [MessageResponseDto] instance.
  MessageResponseDto({
    required this.message,
  });

  String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MessageResponseDto && other.message == message;

  @override
  int get hashCode =>
      // ignore: unnecessary_parenthesis
      (message.hashCode);

  @override
  String toString() => 'MessageResponseDto[message=$message]';

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{};
    json[r'message'] = this.message;
    return json;
  }

  /// Returns a new [MessageResponseDto] instance and imports its values from
  /// [value] if it's a [Map], null otherwise.
  // ignore: prefer_constructors_over_static_methods
  static MessageResponseDto? fromJson(dynamic value) {
    if (value is Map) {
      final json = value.cast<String, dynamic>();

      // Ensure that the map contains the required keys.
      // Note 1: the values aren't checked for validity beyond being non-null.
      // Note 2: this code is stripped in release mode!
      assert(() {
        requiredKeys.forEach((key) {
          assert(json.containsKey(key),
              'Required key "MessageResponseDto[$key]" is missing from JSON.');
          assert(json[key] != null,
              'Required key "MessageResponseDto[$key]" has a null value in JSON.');
        });
        return true;
      }());

      return MessageResponseDto(
        message: mapValueOfType<String>(json, r'message')!,
      );
    }
    return null;
  }

  static List<MessageResponseDto> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <MessageResponseDto>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = MessageResponseDto.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }

  static Map<String, MessageResponseDto> mapFromJson(dynamic json) {
    final map = <String, MessageResponseDto>{};
    if (json is Map && json.isNotEmpty) {
      json = json.cast<String, dynamic>(); // ignore: parameter_assignments
      for (final entry in json.entries) {
        final value = MessageResponseDto.fromJson(entry.value);
        if (value != null) {
          map[entry.key] = value;
        }
      }
    }
    return map;
  }

  // maps a json object with a list of MessageResponseDto-objects as value to a dart map
  static Map<String, List<MessageResponseDto>> mapListFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final map = <String, List<MessageResponseDto>>{};
    if (json is Map && json.isNotEmpty) {
      // ignore: parameter_assignments
      json = json.cast<String, dynamic>();
      for (final entry in json.entries) {
        map[entry.key] = MessageResponseDto.listFromJson(
          entry.value,
          growable: growable,
        );
      }
    }
    return map;
  }

  /// The list of required keys that must be present in a JSON.
  static const requiredKeys = <String>{
    'message',
  };
}
