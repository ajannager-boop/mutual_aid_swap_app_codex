import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/widgets/elver_feed.dart';

void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    for (final width in [320.0, 390.0, 1024.0]) {
      testWidgets('neighbourhood actions $locale at $width', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.reset);
        final calls = <String>[];
        await tester.pumpWidget(MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
              body: Column(children: [
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: ElverTopBar(
                        onDemo: () => calls.add('demo'),
                        city: 'Eindhoven',
                        unread: 2,
                        location: () => calls.add('location'),
                        notifications: () => calls.add('bell'))),
                const FeedHero(),
                FeedTabs(selected: 'all', onSelect: calls.add),
              ]),
              bottomNavigationBar: FeedNavigation(
                  tab: 0,
                  unread: 1,
                  select: (i) => calls.add('tab$i'),
                  create: () => calls.add('create'))),
        ));
        await tester.pumpAndSettle();
        final t = AppLocalizations.of(tester.element(find.byType(FeedHero)))!;
        expect(find.text(t.feedSlogan), findsOneWidget);
        expect(
            tester.getSize(find.byType(FeedNavigation)).height, lessThan(90));
        expect(tester.takeException(), isNull);
        await tester.tap(find.text(t.feedRequests));
        await tester.tap(find.text(t.filterOffers));
        await tester.tap(find.byTooltip(t.addRequest));
        await tester.tap(find.text(t.navConnections));
        await tester.tap(find.text('Eindhoven'));
        await tester.tap(find.text('Demo'));
        expect(
            calls, ['request', 'offer', 'create', 'tab2', 'location', 'demo']);
      });
    }
  }
}
