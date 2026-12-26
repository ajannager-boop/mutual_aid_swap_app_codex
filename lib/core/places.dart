import 'geo.dart';

/// A selectable city with the structured location fields stored on
/// requests and profiles. locationLabel stays as the human-readable
/// city name for display; countryCode/city/coordinates are the
/// machine-readable truth used for nearby matching and (later) radius
/// search. The picker list is a seed set for the first launch regions;
/// free-text / geocoded places replace it when real location search lands.
class Place {
  final String id; // e.g. 'nl-eindhoven' or 'nl-eindhoven-strijp'
  final String city;
  final String countryCode; // ISO 3166-1 alpha-2
  final double latitude;
  final double longitude;

  /// Area name the user picked: a street ("Kerkstraat"), a
  /// neighbourhood or a district ("Strijp");
  /// '' for city-level places. Never contains a house number —
  /// a street label is the street area only, coordinates stay
  /// grid-snapped and map pins offset.
  final String neighborhood;

  /// 'street' | 'neighbourhood' | 'district' | 'city' ('' for
  /// seed/legacy places; derived from [neighborhood] then).
  final String areaKind;

  const Place(this.id, this.city, this.countryCode, this.latitude,
      this.longitude,
      {this.neighborhood = '', this.areaKind = ''});

  bool get isStreet => areaKind == 'street';

  /// "Street/Neighbourhood/District, City" or just "City" —
  /// stored as locationLabel.
  String get areaLabel =>
      neighborhood.isEmpty ? city : '$neighborhood, $city';

  String get label => '$areaLabel, $countryCode';
}

const List<Place> kPlaces = [
  Place('nl-eindhoven', 'Eindhoven', 'NL', 51.4416, 5.4697),
  Place('nl-amsterdam', 'Amsterdam', 'NL', 52.3676, 4.9041),
  Place('nl-rotterdam', 'Rotterdam', 'NL', 51.9244, 4.4777),
  Place('nl-utrecht', 'Utrecht', 'NL', 52.0907, 5.1214),
  Place('nl-den-haag', 'Den Haag', 'NL', 52.0705, 4.3007),
  Place('de-berlin', 'Berlin', 'DE', 52.5200, 13.4050),
  Place('de-munich', 'Munich', 'DE', 48.1351, 11.5820),
  Place('de-hamburg', 'Hamburg', 'DE', 53.5511, 9.9937),
  Place('de-cologne', 'Cologne', 'DE', 50.9375, 6.9603),
  Place('tr-istanbul', 'Istanbul', 'TR', 41.0082, 28.9784),
  Place('tr-ankara', 'Ankara', 'TR', 39.9334, 32.8597),
  Place('tr-izmir', 'Izmir', 'TR', 38.4237, 27.1428),
  Place('tr-antalya', 'Antalya', 'TR', 36.8969, 30.7133),
  Place('be-brussels', 'Brussels', 'BE', 50.8503, 4.3517),
  Place('be-antwerp', 'Antwerp', 'BE', 51.2194, 4.4025),
  Place('gb-london', 'London', 'GB', 51.5074, -0.1278),
  Place('fr-paris', 'Paris', 'FR', 48.8566, 2.3522),
];

/// Istanbul districts used by the pre-2026-12-25 location picker.
const Set<String> _legacyIstanbulDistricts = {
  'Kadıköy',
  'Beşiktaş',
  'Ataşehir',
  'Üsküdar',
  'Bakırköy',
  'Şişli',
  'Maltepe',
};

Place? placeById(String? id) {
  for (final p in kPlaces) {
    if (p.id == id) return p;
  }
  return null;
}

/// Resolves a stored location label (city name, "City, CC", or a legacy
/// Istanbul district) to a known place, or null if unknown.
Place? placeByLabel(String? label) {
  final v = (label ?? '').trim();
  if (v.isEmpty) return null;
  if (_legacyIstanbulDistricts.contains(v)) return placeById('tr-istanbul');
  for (final p in kPlaces) {
    if (p.city == v || p.label == v) return p;
  }
  return null;
}

/// Legacy helper kept for seed/demo resolution only. UI pickers
/// must not use this: inventing Eindhoven for a user elsewhere is
/// exactly the silent-default bug Package B removed.
Place placeOrDefault(String? label) =>
    placeByLabel(label) ?? placeById('nl-eindhoven')!;

/// Rebuilds the picker place from stored structured fields, preserving
/// geocoded cities that are not in the seed list. Incomplete fields
/// keep the stored city name with unknown (0,0) coordinates rather
/// than silently relocating the user to a default city; callers
/// only invoke this when a city is actually stored.
Place placeFromStored({
  String? city,
  String? countryCode,
  double? latitude,
  double? longitude,
  String? label,
}) {
  final c = (city ?? '').trim();
  final cc = (countryCode ?? '').trim().toUpperCase();
  if (c.isNotEmpty && cc.length == 2 && latitude != null && longitude != null) {
    // Stored label may be "Neighbourhood, City" (or legacy "City").
    var neighborhood = '';
    final parts = (label ?? '').split(',').map((e) => e.trim()).toList();
    if (parts.length >= 2 && parts.last == c) {
      neighborhood = parts.sublist(0, parts.length - 1).join(', ');
    }
    if (neighborhood.isEmpty) {
      final known = placeByLabel(c);
      if (known != null) return known;
    }
    return Place(
      '${cc.toLowerCase()}-${c.toLowerCase()}'
      '${neighborhood.isEmpty ? '' : '-${neighborhood.toLowerCase()}'}',
      c,
      cc,
      approximateCoordinate(latitude),
      approximateCoordinate(longitude),
      neighborhood: neighborhood,
    );
  }
  final known = placeByLabel(label ?? city);
  if (known != null) return known;
  final name = c.isNotEmpty ? c : (label ?? '').trim();
  return Place(
    '${cc.toLowerCase()}-${name.toLowerCase()}',
    name,
    cc,
    latitude ?? 0,
    longitude ?? 0,
  );
}
