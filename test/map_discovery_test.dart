import 'package:flutter/material.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/event_time.dart';
import 'package:mutual_aid_swap_app/core/map_discovery.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/widgets/map_view.dart';

void main() {
  final now = DateTime(2035, 5, 10, 12);
  RequestModel sample(String id,
          {DateTime? start,
          String city = 'Eindhoven',
          bool group = true,
          bool full = false}) =>
      RequestModel(
          id: id,
          ownerId: 'owner',
          title: id,
          description: start == null ? 'Walk' : eventStamp(start),
          city: city,
          offerCategory: 'social',
          expiresAt: DateTime(2099),
          groupActivity: group,
          capacity: 1,
          participants: full ? ['a'] : []);
  final data = [
    sample('Later', start: DateTime(2035, 5, 17)),
    sample('Old', start: DateTime(2035, 5, 10, 11)),
    sample('Open date'),
    sample('Today', start: DateTime(2035, 5, 10, 14), full: true),
    sample('Offer', group: false),
    sample('Other', city: 'Utrecht', start: DateTime(2035, 5, 16, 23, 59))
  ];
  test(
      'Seven calendar days include the last evening, skip past and undated events',
      () {
    expect(
        discoverOnMap(data, now: now, period: MapPeriod.week).map((r) => r.id),
        ['Today', 'Other']);
  });
  test('City, availability and schedule compose without changing the source',
      () {
    expect(
        discoverOnMap(data,
                now: now,
                period: MapPeriod.events,
                city: 'Eindhoven',
                available: true)
            .map((r) => r.id),
        ['Later', 'Open date']);
    expect(data.first.id, 'Later');
    expect(discoverOnMap(data, now: now, period: MapPeriod.all).length, 6);
  });
  test('Closed and expired listings stay out of map results', () {
    expect(
        discoverOnMap([
          data.first.copyWith(status: 'closed'),
          data.last.copyWith(expiresAt: now)
        ], now: now, period: MapPeriod.all),
        isEmpty);
  });
  test('Distance uses the pin area, ignores invalid or conflicting locations',
      () {
    final local = sample('Local').copyWith(countryCode: 'NL');
    final area = listingArea(local)!;
    expect(areaDistanceKm(area.lat, area.lng, local), 0);
    expect(areaDistanceKm(0, 0, local), isNull);
    expect(areaDistanceKm(double.nan, 5, local), isNull);
    expect(listingArea(local.copyWith(countryCode: 'DE')), isNull);
    expect(listingArea(local.copyWith(latitude: 101, longitude: 5)), isNull);
    expect(listingArea(local.copyWith(latitude: 0, longitude: 0)), area);
    expect(listingArea(sample('No pin', city: '')), isNull);
    final remote = sample('Remote', city: 'Amsterdam');
    expect(areaDistanceKm(area.lat, area.lng, remote), greaterThan(90));
  });
  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('List stays open after loading and changing filters $locale',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 620);
      addTearDown(tester.view.reset);
      final rows = ValueNotifier([sample('First', group: false)]);
      addTearDown(rows.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body: ValueListenableBuilder<List<RequestModel>>(
          valueListenable: rows,
          builder: (_, items, child) => ListingMap(
            feedFiltered: true,
            requests: items,
            filterKey: items.isEmpty ? 'empty' : null,
            clearFeed:
                items.isEmpty ? () => rows.value = [sample('Restored')] : null,
            loadMore: items.length == 1
                ? () => rows.value = [...items, sample('Second')]
                : null,
            centerLat: 51.44,
            centerLng: 5.48,
            centerLabel: 'Eindhoven',
            onTapRequest: (_) {},
          ),
        )),
      ));
      await tester.pumpAndSettle();
      final t = AppLocalizations.of(tester.element(find.byType(ListingMap)))!;
      await tester.tap(find.text(t.mapListingsCount(1)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.arrivalMore));
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsOneWidget);
      rows.value = [];
      await tester.pumpAndSettle();
      expect(find.text('First'), findsNothing);
      expect(find.text(t.mapNoMatches), findsWidgets);
      await tester.tap(find.text(t.clearAllFilters));
      await tester.pumpAndSettle();
      expect(find.text('Restored'), findsOneWidget);
      await tester.tap(find.text(t.navMap));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.mapAreaOnly));
      await tester.pumpAndSettle();
      expect(find.text(t.mapResetArea), findsOneWidget);
      await tester.tap(find.byTooltip(t.mapZoomIn));
      await tester.pumpAndSettle();
      expect(find.text(t.mapUpdateArea), findsOneWidget);
      await tester.tap(find.text(t.mapUpdateArea));
      await tester.pumpAndSettle();
      expect(find.text(t.mapResetArea), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('Map results on phone and desktop $locale', (tester) async {
      final original = DemoStore.instance.translateMessages;
      DemoStore.instance.translateMessages = false;
      addTearDown(() => DemoStore.instance.translateMessages = original);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(350, 620);
      addTearDown(tester.view.reset);
      String? selected;
      await tester.pumpWidget(MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
              body: ListingMap(
                  requests: [
                sample('Walk',
                    start: DateTime.now().add(const Duration(days: 2))),
                sample('Full',
                    full: true,
                    city: '',
                    start: DateTime.now().add(const Duration(days: 1))),
                sample('Shelf', group: false, city: '')
              ],
                  feedFiltered: true,
                  onTapRequest: (r) => selected = r.id,
                  centerLabel: 'Eindhoven',
                  centerLat: 51.44,
                  centerLng: 5.48))));
      await tester.pump();
      final t = AppLocalizations.of(tester.element(find.byType(ListingMap)))!;
      await tester.tap(find.text(t.eventsTitle));
      await tester.pumpAndSettle();
      Finder option(String title) =>
          find.widgetWithText(CheckedPopupMenuItem<(MapPeriod, bool)>, title);
      await tester.tap(option(t.mapNextDays));
      await tester.pumpAndSettle();
      expect(find.text(t.mapListingsCount(2)), findsOneWidget);
      await tester.tap(find.text(t.durationDays(7)));
      await tester.pumpAndSettle();
      await tester.tap(option(t.eventsAvailable));
      await tester.pumpAndSettle();
      expect(find.text(t.mapListingsCount(1)), findsOneWidget);
      await tester.tap(find.text(t.mapListingsCount(1)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(t.mapFocus));
      await tester.pumpAndSettle();
      expect(find.text('Walk'), findsOneWidget);
      await tester.tap(find.byTooltip(t.mapClearLocal));
      await tester.pump();
      tester.view.physicalSize = const Size(1100, 710);
      await tester.pumpAndSettle();
      expect(find.text('Shelf'), findsOneWidget);
      expect(find.byTooltip(t.mapFocus), findsOneWidget);
      await tester.tap(find.text('Shelf'));
      expect(selected, 'Shelf');
      expect(tester.takeException(), isNull);
    });
  }
}
