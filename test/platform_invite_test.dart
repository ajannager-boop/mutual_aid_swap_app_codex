import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mutual_aid_swap_app/core/invite.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/screens/invite_screen.dart';
import 'package:mutual_aid_swap_app/ui/widgets/platform_card.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

void main() {
  test('Play Store URL is empty until the listing is published', () {
    expect(kPlayStoreUrl, isEmpty);
    expect(inviteUrl(), 'https://paylas-yardimlasma.web.app/get?ref=invite');
  });

  testWidgets('InviteScreen QR encodes the /get invite link and shows '
      'platform buttons', (tester) async {
    tester.view.physicalSize = const Size(420, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const InviteScreen()));
    await tester.pumpAndSettle();

    // QrImageView keeps its payload private; the screen sets
    // semanticsLabel to the encoded URL for screen readers.
    final qr = tester.widget<QrImageView>(find.byType(QrImageView));
    expect(qr.semanticsLabel, inviteUrl());
    expect(qr.semanticsLabel,
        'https://paylas-yardimlasma.web.app/get?ref=invite');

    // Platform buttons under the QR: Play coming soon (disabled)
    // and iPhone/Web.
    expect(find.textContaining('Google Play'), findsOneWidget);
    expect(find.textContaining('iPhone / Web'), findsOneWidget);
    final playButton = tester.widget<OutlinedButton>(find.ancestor(
        of: find.textContaining('Google Play'),
        matching: find.byType(OutlinedButton)));
    expect(playButton.onPressed, isNull,
        reason: 'Play button disabled while kPlayStoreUrl is empty');
  });

  testWidgets('PlatformCard (settings/login) offers QR/share + platforms and '
      'opens the InviteScreen', (tester) async {
    tester.view.physicalSize = const Size(420, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        _app(const Scaffold(body: PlatformCard())));
    await tester.pumpAndSettle();

    expect(find.byType(PlatformCard), findsOneWidget);
    expect(find.text('Invite friends'), findsOneWidget);
    expect(find.textContaining('Google Play'), findsOneWidget);
    expect(find.textContaining('iPhone / Web'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.share_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(InviteScreen), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
  });
}
