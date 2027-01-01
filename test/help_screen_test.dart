import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/screens/help_screen.dart';

void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    test('Document links preserve host and drop referral data $locale', () {
      final base = Uri.parse('https://example.org/get?ref=invite#section');
      final lang = locale.languageCode;
      final fragment = lang == 'tr' ? 'tr' : 'en';
      expect(documentUrl(base, lang).toString(),
          'https://example.org/privacy.html#$fragment');
      expect(documentUrl(base, lang, safety: true).toString(),
          'https://example.org/child-safety.html#$fragment');
    });

    testWidgets('Expand FAQ and return from privacy in $locale',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: const HelpScreen(),
      ));
      await tester.pumpAndSettle();
      final t = AppLocalizations.of(tester.element(find.byType(HelpScreen)))!;
      expect(find.text(t.faqPostAnswer), findsNothing);
      await tester.tap(find.text(t.faqPost));
      await tester.pumpAndSettle();
      expect(find.text(t.faqPostAnswer), findsOneWidget);
      await tester.scrollUntilVisible(find.text(t.privacyPolicy), 240);
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.privacyPolicy));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(t.faqPost), -240);
      await tester.pumpAndSettle();
      expect(find.text(t.faqPostAnswer), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
