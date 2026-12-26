import 'dart:convert';

import 'package:http/http.dart' as http;

import 'geo.dart';
import 'places.dart';

/// Worldwide place search via OpenStreetMap Nominatim.
///
/// Only the query the user types is sent; no account or device
/// identifiers. Results are reduced to neighbourhood-level
/// [Place]s (neighbourhood/district when available, city, country
/// code, grid-snapped coordinates) — exact addresses and house
/// numbers are never read or stored, matching the map's
/// approximate-pin privacy model. A street name may appear as the
/// area label only when the user picks that street-area result.
/// Nominatim usage policy: low volume, debounced by the picker UI,
/// results cached by the caller only for the current query.
Future<List<Place>> searchPlaces(String query,
    {String languageCode = 'en'}) async {
  final q = query.trim();
  if (q.length < 3) return const [];
  final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
    'q': q,
    'format': 'jsonv2',
    'addressdetails': '1',
    'limit': '10',
    'accept-language': languageCode,
  });
  final response = await http.get(uri, headers: const {
    'User-Agent': 'com.nagerlabs.mutualaid (Paylas mutual aid app)',
  }).timeout(const Duration(seconds: 10));
  if (response.statusCode != 200) {
    throw StateError('Place search failed: ${response.statusCode}');
  }
  return parseNominatimResults(response.body);
}

/// Pure parser, unit-tested with fixture JSON.
List<Place> parseNominatimResults(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! List) return const [];
  final seen = <String>{};
  final places = <Place>[];
  for (final item in decoded) {
    if (item is! Map) continue;
    final address = item['address'];
    if (address is! Map) continue;
    final city = (address['city'] ??
            address['town'] ??
            address['village'] ??
            address['municipality'] ??
            '')
        .toString()
        .trim();
    final countryCode =
        (address['country_code'] ?? '').toString().trim().toUpperCase();
    final lat = double.tryParse((item['lat'] ?? '').toString());
    final lng = double.tryParse((item['lon'] ?? '').toString());
    if (city.isEmpty || countryCode.length != 2 || lat == null || lng == null) {
      continue;
    }
    // Neighbourhood/district first; a street name only as the area
    // label of a result the user explicitly picks. house_number is
    // deliberately never read.
    var neighborhood = (address['suburb'] ??
            address['neighbourhood'] ??
            address['quarter'] ??
            address['city_district'] ??
            address['district'] ??
            '')
        .toString()
        .trim();
    if (neighborhood.isEmpty) {
      neighborhood = (address['road'] ?? '').toString().trim();
    }
    if (neighborhood == city) neighborhood = '';
    final id = '${countryCode.toLowerCase()}-${city.toLowerCase()}'
        '${neighborhood.isEmpty ? '' : '-${neighborhood.toLowerCase()}'}';
    if (!seen.add(id)) continue;
    places.add(Place(id, city, countryCode, approximateCoordinate(lat),
        approximateCoordinate(lng),
        neighborhood: neighborhood));
    if (places.length >= 8) break;
  }
  return places;
}
