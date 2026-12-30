import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/theme/app_theme.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/screens/language_select_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/login_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/signup_screen.dart';
import 'package:mutual_aid_swap_app/ui/screens/request_form.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'demo_mode': true});
    await DemoStore.instance.init();
  });

  Future<void> show(
      WidgetTester tester, Widget screen, Locale locale, double width) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 780);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      locale: locale,
      theme: AppTheme.light(),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: screen,
    )));
    await tester.pumpAndSettle();
  }

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('Account screens $locale', (tester) async {
      for (final width in [320.0, 1100.0]) {
        for (final page in const [
          LanguageSelectScreen(useEntryFrame: true),
          LoginScreen(useEntryFrame: true),
          SignupScreen(useEntryFrame: true)
        ]) {
          await show(tester, page, locale, width);
          expect(find.text('Elver'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    });
  }
  testWidgets('Validate, preview and revise a listing without posting',
      (tester) async {
    await show(
        tester, const RequestFormDialog(guided: true), const Locale('tr'), 390);
    final t =
        AppLocalizations.of(tester.element(find.byType(RequestFormDialog)))!;
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap(t.commonNext);
    expect(find.text(t.listingStepDetails), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Bisiklet tamiri');
    await tester.enterText(find.byType(TextField).at(1),
        'Frenleri ayarlamak için yardıma ihtiyacım var.');
    await tap(t.commonNext);
    expect(find.text(t.listingStepPlace), findsOneWidget);
    await tap(t.commonNext);
    expect(find.text(t.publishListing), findsOneWidget);
    expect(find.text('Bisiklet tamiri'), findsOneWidget);
    await tap(t.listingBack);
    await tap(t.listingBack);
    expect(find.text('Bisiklet tamiri'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
