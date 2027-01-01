import 'event_time.dart';
import 'geo.dart';
import 'models/request_model.dart';
import 'places.dart';

bool hasAreaCoordinates(double? lat, double? lng) =>
    lat != null &&
    lng != null &&
    lat.isFinite &&
    lng.isFinite &&
    lat.abs() <= 90 &&
    lng.abs() <= 180 &&
    (lat != 0 || lng != 0);

/// Feed radius, map pins and distances use the same neighbourhood.
/// A city in another country with the same name is not a fallback.
({double lat, double lng})? listingArea(RequestModel r) {
  final lat = r.latitude, lng = r.longitude;
  if (lat != null && lng != null && (lat != 0 || lng != 0)) {
    return hasAreaCoordinates(lat, lng) ? (lat: lat, lng: lng) : null;
  }
  final place = placeByLabel(r.city.trim().isEmpty ? r.locationLabel : r.city);
  final country = r.countryCode.trim().toUpperCase();
  if (place == null || (country.isNotEmpty && place.countryCode != country)) {
    return null;
  }
  return (lat: place.latitude, lng: place.longitude);
}

double? areaDistanceKm(double? lat, double? lng, RequestModel listing) {
  if (!hasAreaCoordinates(lat, lng)) return null;
  final area = listingArea(listing);
  return area == null ? null : haversineKm(lat!, lng!, area.lat, area.lng);
}

enum MapPeriod { all, events, week }

/// Operates only on the already permitted, filtered feed.
List<RequestModel> discoverOnMap(
  Iterable<RequestModel> source, {
  required DateTime now,
  required MapPeriod period,
  String city = '',
  bool available = false,
}) {
  final end = DateTime(now.year, now.month, now.day + 7);
  final result = source.where((r) {
    if (!r.isOpen || !r.expiresAt.isAfter(now)) return false;
    if (city.isNotEmpty && r.city.trim() != city) return false;
    if (period == MapPeriod.all) return true;
    if (!r.isGroup || (available && r.isFull)) return false;
    final start = eventStart(r.description);
    if (start == null) return period == MapPeriod.events;
    return !start.isBefore(now) &&
        (period != MapPeriod.week || start.isBefore(end));
  }).toList();
  if (period != MapPeriod.all) {
    final dates = {for (final r in result) r.id: eventStart(r.description)};
    result.sort((a, b) {
      final x = dates[a.id], y = dates[b.id];
      if (x == null) return y == null ? a.id.compareTo(b.id) : 1;
      return y == null ? -1 : x.compareTo(y);
    });
  }
  return result;
}
