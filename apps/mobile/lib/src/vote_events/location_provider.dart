import 'package:geolocator/geolocator.dart';

abstract interface class CurrentLocationProvider {
  Future<Map<String, Object?>> current();
}

enum LocationAccessProblem { servicesDisabled, denied, permanentlyDenied }

class LocationAccessException implements Exception {
  const LocationAccessException(this.problem);

  final LocationAccessProblem problem;

  @override
  String toString() => locationAccessMessage(problem);
}

String locationAccessMessage(LocationAccessProblem problem) =>
    switch (problem) {
      LocationAccessProblem.servicesDisabled => 'Location services are turned off. Enable them to use location-constrained voting.',
      LocationAccessProblem.denied => 'Location permission was denied. Other Music Room features remain available.',
      LocationAccessProblem.permanentlyDenied => 'Location permission is blocked. Enable it in system settings to use location-constrained voting.',
    };

Future<bool> openLocationSettings(LocationAccessProblem problem) =>
    problem == LocationAccessProblem.servicesDisabled
    ? Geolocator.openLocationSettings()
    : Geolocator.openAppSettings();

class GeolocatorLocationProvider implements CurrentLocationProvider {
  @override
  Future<Map<String, Object?>> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LocationAccessException(
        LocationAccessProblem.servicesDisabled,
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const LocationAccessException(LocationAccessProblem.denied);
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationAccessException(
        LocationAccessProblem.permanentlyDenied,
      );
    }
    final position = await Geolocator.getCurrentPosition();
    return {
      'latitude': position.latitude,
      'longitude': position.longitude,
      'accuracy': position.accuracy,
      'capturedAt': DateTime.now().toUtc().toIso8601String(),
    };
  }
}
