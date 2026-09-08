//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//
// @dart=2.18

// ignore_for_file: unused_element, unused_import
// ignore_for_file: always_put_required_named_parameters_first
// ignore_for_file: constant_identifier_names
// ignore_for_file: lines_longer_than_80_chars

part of openapi.api;

class SessionDto {
  /// Returns a new [SessionDto] instance.
  SessionDto({
    required this.id,
    required this.installationId,
    required this.platform,
    required this.device,
    required this.appVersion,
    required this.createdAt,
    required this.lastUsedAt,
    required this.expiresAt,
    this.revokedAt,
  });

  String id;

  String installationId;

  String platform;

  String device;

  String appVersion;

  DateTime createdAt;

  DateTime lastUsedAt;

  DateTime expiresAt;

  Object? revokedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SessionDto &&
          other.id == id &&
          other.installationId == installationId &&
          other.platform == platform &&
          other.device == device &&
          other.appVersion == appVersion &&
          other.createdAt == createdAt &&
          other.lastUsedAt == lastUsedAt &&
          other.expiresAt == expiresAt &&
          other.revokedAt == revokedAt;

  @override
  int get hashCode =>
      // ignore: unnecessary_parenthesis
      (id.hashCode) +
      (installationId.hashCode) +
      (platform.hashCode) +
      (device.hashCode) +
      (appVersion.hashCode) +
      (createdAt.hashCode) +
      (lastUsedAt.hashCode) +
      (expiresAt.hashCode) +
      (revokedAt == null ? 0 : revokedAt!.hashCode);

  @override
  String toString() =>
      'SessionDto[id=$id, installationId=$installationId, platform=$platform, device=$device, appVersion=$appVersion, createdAt=$createdAt, lastUsedAt=$lastUsedAt, expiresAt=$expiresAt, revokedAt=$revokedAt]';

  Map<String, dynamic> toJson() {
    final json = <String, dynamic>{};
    json[r'id'] = this.id;
    json[r'installationId'] = this.installationId;
    json[r'platform'] = this.platform;
    json[r'device'] = this.device;
    json[r'appVersion'] = this.appVersion;
    json[r'createdAt'] = this.createdAt.toUtc().toIso8601String();
    json[r'lastUsedAt'] = this.lastUsedAt.toUtc().toIso8601String();
    json[r'expiresAt'] = this.expiresAt.toUtc().toIso8601String();
    if (this.revokedAt != null) {
      json[r'revokedAt'] = this.revokedAt;
    } else {
      json[r'revokedAt'] = null;
    }
    return json;
  }

  /// Returns a new [SessionDto] instance and imports its values from
  /// [value] if it's a [Map], null otherwise.
  // ignore: prefer_constructors_over_static_methods
  static SessionDto? fromJson(dynamic value) {
    if (value is Map) {
      final json = value.cast<String, dynamic>();

      // Ensure that the map contains the required keys.
      // Note 1: the values aren't checked for validity beyond being non-null.
      // Note 2: this code is stripped in release mode!
      assert(() {
        requiredKeys.forEach((key) {
          assert(json.containsKey(key),
              'Required key "SessionDto[$key]" is missing from JSON.');
          assert(json[key] != null,
              'Required key "SessionDto[$key]" has a null value in JSON.');
        });
        return true;
      }());

      return SessionDto(
        id: mapValueOfType<String>(json, r'id')!,
        installationId: mapValueOfType<String>(json, r'installationId')!,
        platform: mapValueOfType<String>(json, r'platform')!,
        device: mapValueOfType<String>(json, r'device')!,
        appVersion: mapValueOfType<String>(json, r'appVersion')!,
        createdAt: mapDateTime(json, r'createdAt', r'')!,
        lastUsedAt: mapDateTime(json, r'lastUsedAt', r'')!,
        expiresAt: mapDateTime(json, r'expiresAt', r'')!,
        revokedAt: mapValueOfType<Object>(json, r'revokedAt'),
      );
    }
    return null;
  }

  static List<SessionDto> listFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final result = <SessionDto>[];
    if (json is List && json.isNotEmpty) {
      for (final row in json) {
        final value = SessionDto.fromJson(row);
        if (value != null) {
          result.add(value);
        }
      }
    }
    return result.toList(growable: growable);
  }

  static Map<String, SessionDto> mapFromJson(dynamic json) {
    final map = <String, SessionDto>{};
    if (json is Map && json.isNotEmpty) {
      json = json.cast<String, dynamic>(); // ignore: parameter_assignments
      for (final entry in json.entries) {
        final value = SessionDto.fromJson(entry.value);
        if (value != null) {
          map[entry.key] = value;
        }
      }
    }
    return map;
  }

  // maps a json object with a list of SessionDto-objects as value to a dart map
  static Map<String, List<SessionDto>> mapListFromJson(
    dynamic json, {
    bool growable = false,
  }) {
    final map = <String, List<SessionDto>>{};
    if (json is Map && json.isNotEmpty) {
      // ignore: parameter_assignments
      json = json.cast<String, dynamic>();
      for (final entry in json.entries) {
        map[entry.key] = SessionDto.listFromJson(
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
    'installationId',
    'platform',
    'device',
    'appVersion',
    'createdAt',
    'lastUsedAt',
    'expiresAt',
  };
}
