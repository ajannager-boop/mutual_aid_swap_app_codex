import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/feedback_sender.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/screens/feedback_screen.dart';

void main() {
  test('feedback fields mirror Çetele form with [Elver] subject', () {
    final fields = FeedbackSender.buildFields(
      categoryLabel: 'Hata',
      name: 'Ayşe',
      email: 'a@example.com',
      message: 'Harita açılmıyor',
      deviceInfo: 'Elver 1.0.0 · Web · tr',
    );
    expect(fields['app'], 'Elver');
    expect(fields['_subject'], '[Elver] Hata');
    expect(fields['category'], 'Hata');
    expect(fields['message'], 'Harita açılmıyor');
    expect(fields['email'], 'a@example.com');
  });

  test('empty email is omitted', () {
    final fields = FeedbackSender.buildFields(
      categoryLabel: 'Other',
      name: '',
      email: '',
      message: 'hi',
      deviceInfo: 'x',
    );
    expect(fields.containsKey('email'), isFalse);
  });

  testWidgets('feedback form renders in Turkish with categories',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('tr'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: FeedbackScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Geri bildirim gönder'), findsWidgets);
    expect(find.text('Öneri'), findsOneWidget);
    expect(find.text('Hata'), findsOneWidget);
    expect(find.text('Gönder'), findsOneWidget);
    // Empty message shows validation, no send attempt.
    await tester.ensureVisible(find.text('Gönder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gönder'));
    await tester.pumpAndSettle();
    expect(find.text('Önce birkaç kelime yaz lütfen.'), findsOneWidget);
  });
}
