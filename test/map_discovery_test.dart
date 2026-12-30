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
  for (final locale in AppLocalizations.supportedLocales) {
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
      await tester.pump();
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
