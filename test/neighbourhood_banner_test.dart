import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/widgets/neighbourhood_banner.dart';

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
              body: NeighbourhoodBanner(
            location: 'Eindhoven',
            ask: () => calls.add('request'),
            offer: () => calls.add('offer'),
          )),
        ));
        await tester.pumpAndSettle();
        final t = AppLocalizations.of(
            tester.element(find.byType(NeighbourhoodBanner)))!;
        expect(find.text(t.webHeadline), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text(t.webAsk));
        await tester.tap(find.text(t.webOffer));
        expect(calls, ['request', 'offer']);
      });
    }
  }
}
