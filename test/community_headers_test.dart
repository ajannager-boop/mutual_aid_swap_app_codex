import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/widgets/community_headers.dart';

void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    for (final width in [320.0, 1024.0]) {
      testWidgets('profile edit and connections header $locale at $width',
          (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 900);
        addTearDown(tester.view.reset);
        var edited = false;
        await tester.pumpWidget(MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
              body: MediaQuery(
            data: MediaQueryData(
                size: Size(width, 900),
                textScaler: const TextScaler.linear(1.3)),
            child: SingleChildScrollView(
                child: Column(children: [
              const ConnectionsCover(),
              Padding(
                  padding: const EdgeInsets.all(14),
                  child: ProfileCover(
                    name: 'Zoë van de Water',
                    location: 'Strijp, Eindhoven',
                    email: 'a.long.address.for.testing@example.com',
                    verified: true,
                    onEdit: () => edited = true,
                  )),
            ])),
          )),
        ));
        await tester.pumpAndSettle();
        final t =
            AppLocalizations.of(tester.element(find.byType(ProfileCover)))!;
        expect(find.text(t.navConnections), findsOneWidget);
        expect(find.text(t.verifiedBadge), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.text(t.editProfile));
        await tester.tap(find.text(t.editProfile));
        expect(edited, isTrue);
      });
    }
  }
}
