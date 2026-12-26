import 'package:geolocator/geolocator.dart';

import 'geo.dart';

/// Outcome of a "Use my location" tap. Coordinates are snapped to
/// the ~500 m grid before they leave this function, so the exact
/// position is never stored, shown, or sent anywhere (the reverse
/// geocode also only receives the snapped point).
sealed class DeviceLocationResult {
  const DeviceLocationResult();
}

class DeviceLocationFound extends DeviceLocationResult {
  final double latitude;
  final double longitude;
  const DeviceLocationFound(this.latitude, this.longitude);
}

/// Permission refused (or permanently refused): the picker keeps
/// manual search available and says so, without nagging.
class DeviceLocationDenied extends DeviceLocationResult {
  const DeviceLocationDenied();
}

/// Location services off, timeout, or platform without support.
class DeviceLocationUnavailable extends DeviceLocationResult {
  const DeviceLocationUnavailable();
}

Future<DeviceLocationResult> getDeviceLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return const DeviceLocationUnavailable();
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return const DeviceLocationDenied();
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        // Street-area accuracy is plenty; we snap to ~500 m anyway.
        accuracy: LocationAccuracy.low,
        timeLimit: Duration(seconds: 15),
      ),
    );
    return DeviceLocationFound(
      approximateCoordinate(position.latitude),
      approximateCoordinate(position.longitude),
    );
  } catch (_) {
    return const DeviceLocationUnavailable();
  }
}
