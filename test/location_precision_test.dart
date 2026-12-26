import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/geo.dart';
import 'package:mutual_aid_swap_app/core/place_search.dart';
import 'package:mutual_aid_swap_app/core/places.dart';

void main() {
  group('neighbourhood-level approximate location', () {
    test('coordinates snap to the 0.005 degree (~500 m) grid', () {
      expect(approximateCoordinate(51.4416), 51.44);
      expect(approximateCoordinate(51.4431), 51.445);
      expect(approximateCoordinate(5.4697), 5.47);
      expect(approximateCoordinate(-0.1278), -0.13);
      // Legacy 2-decimal city coordinates stay valid on the grid.
      expect(approximateCoordinate(51.44), 51.44);
    });

    test('Nominatim suburb becomes the neighbourhood label', () {
      final body = jsonEncode([
        {
          'lat': '51.4431',
          'lon': '5.4620',
          'address': {
            'suburb': 'Strijp',
            'city': 'Eindhoven',
            'country_code': 'nl',
            'road': 'Strijpsestraat',
            'house_number': '42',
          },
        },
        {
          'lat': '51.4416',
          'lon': '5.4697',
          'address': {'city': 'Eindhoven', 'country_code': 'nl'},
        },
      ]);
      final places = parseNominatimResults(body);
      expect(places.length, 2);
      expect(places.first.neighborhood, 'Strijp');
      expect(places.first.areaLabel, 'Strijp, Eindhoven');
      expect(places.first.label, 'Strijp, Eindhoven, NL');
      expect(places.first.latitude, 51.445);
      expect(places.first.longitude, 5.46);
      // House number never surfaces anywhere.
      expect(places.first.label.contains('42'), isFalse);
      // City-only result keeps working (existing listings too).
      expect(places.last.neighborhood, '');
      expect(places.last.areaLabel, 'Eindhoven');
    });

    test('street name is only an area label when picked, no number', () {
      final body = jsonEncode([
        {
          'lat': '52.3676',
          'lon': '4.9041',
          'address': {
            'road': 'Herengracht',
            'house_number': '123',
            'city': 'Amsterdam',
            'country_code': 'nl',
          },
        },
      ]);
      final place = parseNominatimResults(body).single;
      expect(place.areaLabel, 'Herengracht, Amsterdam');
      expect(place.label.contains('123'), isFalse);
    });

    test('stored neighbourhood label round-trips through placeFromStored',
        () {
      final place = placeFromStored(
        city: 'Eindhoven',
        countryCode: 'NL',
        latitude: 51.445,
        longitude: 5.46,
        label: 'Strijp, Eindhoven',
      );
      expect(place.neighborhood, 'Strijp');
      expect(place.areaLabel, 'Strijp, Eindhoven');
      final legacy = placeFromStored(
        city: 'Eindhoven',
        countryCode: 'NL',
        latitude: 51.44,
        longitude: 5.47,
        label: 'Eindhoven',
      );
      expect(legacy.neighborhood, '');
      expect(legacy.areaLabel, 'Eindhoven');
    });
  });
}
