import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/connections_logic.dart';
import 'package:mutual_aid_swap_app/core/listing_discovery.dart';
import 'package:mutual_aid_swap_app/core/models/application_model.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/places.dart';
import 'package:mutual_aid_swap_app/core/theme/app_theme.dart';

RequestModel _listing() => RequestModel(
      id: 'r1',
      ownerId: 'owner1',
      ownerName: 'Sanne V.',
      title: 'Bisiklet tamiri',
      description: 'Fren ve zincir bakımı yaparım',
      offerCategory: 'vehicle',
      subcategory: 'bike_repair',
      kind: 'offer',
      locationLabel: 'Utrecht',
      city: 'Utrecht',
      countryCode: 'NL',
      expiresAt: DateTime.now().add(const Duration(days: 7)),
    );

double _ratio(Color a, Color b) {
  double lum(Color c) {
    double f(double v) =>
        v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4) as double;
    return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
  }

  final la = lum(a);
  final lb = lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('search matching (Package B)', () {
    test('matches original title/description', () {
      expect(listingMatchesQuery(_listing(), 'bisiklet'), isTrue);
      expect(listingMatchesQuery(_listing(), 'zincir'), isTrue);
    });

    test('matches translated text the user sees', () {
      expect(
        listingMatchesQuery(_listing(), 'bicycle',
            translatedTitle: 'Bicycle repair'),
        isTrue,
      );
      expect(
        listingMatchesQuery(_listing(), 'brake',
            translatedDescription: 'I service brakes and chains'),
        isTrue,
      );
    });

    test('matches category/skill labels, city and owner', () {
      expect(
          listingMatchesQuery(_listing(), 'car & bicycle',
              categoryLabel: 'Car & bicycle'),
          isTrue);
      expect(
          listingMatchesQuery(_listing(), 'repair',
              skillLabel: 'Bicycle repair'),
          isTrue);
      expect(listingMatchesQuery(_listing(), 'utrecht'), isTrue);
      expect(listingMatchesQuery(_listing(), 'sanne'), isTrue);
      expect(listingMatchesQuery(_listing(), 'berlin'), isFalse);
    });
  });

  test('waitlist position is oldest-first, null when not waitlisted', () {
    ApplicationModel app(String id, String status, int day) => ApplicationModel(
          id: id,
          requestId: 'r1',
          ownerId: 'o',
          applicantId: id,
          status: status,
          createdAt: DateTime(2026, 12, day),
        );
    final apps = [
      app('b', 'waitlisted', 3),
      app('a', 'waitlisted', 1),
      app('c', 'active', 2),
    ];
    int? pos(String id) => waitlistPosition(apps, id,
        idOf: (a) => a.id,
        statusOf: (a) => a.status,
        createdAtOf: (a) => a.createdAt);
    expect(pos('a'), 1);
    expect(pos('b'), 2);
    expect(pos('c'), isNull);
  });

  test('profile stats count live interests and completed helps only', () {
    ApplicationModel app(String applicant, String owner, String status) =>
        ApplicationModel(
          id: '$applicant-$owner-$status',
          requestId: 'r',
          ownerId: owner,
          applicantId: applicant,
          status: status,
        );
    final stats = profileStats(
      [
        app('me', 'x', 'pending'),
        app('me', 'y', 'withdrawn'),
        app('me', 'z', 'completed'),
        app('other', 'me', 'completed'),
        app('other2', 'me', 'pending'),
        app('a', 'b', 'completed'),
      ],
      uid: 'me',
      applicantIdOf: (a) => a.applicantId,
      ownerIdOf: (a) => a.ownerId,
      statusOf: (a) => a.status,
      storedHelpGiven: 99,
    );
    expect(stats.interests, 2);
    expect(stats.helps, 2);
  });

  test('placeFromStored never invents Eindhoven for unknown cities', () {
    final place = placeFromStored(city: 'Konya', countryCode: 'TR');
    expect(place.city, 'Konya');
    expect(place.latitude, 0);
    final known = placeFromStored(city: 'Berlin', countryCode: 'DE');
    expect(known.city, 'Berlin');
    expect(known.latitude, isNot(0));
  });

  group('contrast palette (AA)', () {
    test('white on primary and primary on cream pass AA', () {
      expect(
          _ratio(Colors.white, AppColors.primary), greaterThanOrEqualTo(4.5));
      expect(_ratio(AppColors.primary, AppColors.background),
          greaterThanOrEqualTo(4.5));
    });

    test('amber text and badge pass AA', () {
      expect(_ratio(AppColors.amberText, AppColors.background),
          greaterThanOrEqualTo(4.5));
      expect(
          _ratio(AppColors.amberText, Colors.white), greaterThanOrEqualTo(4.5));
      expect(
          _ratio(Colors.white, AppColors.badgeRed), greaterThanOrEqualTo(4.5));
      expect(
          _ratio(Colors.white, AppColors.amberDeep), greaterThanOrEqualTo(4.5));
    });
  });
}
