import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/deleted_listings.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/providers.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/screens/my_requests_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  DemoStore.instance.translateMessages = false;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await DemoStore.instance.init();
    DemoStore.instance.demoMode = true;
    DemoStore.instance.translateMessages = false;
  });

  tearDown(() => DeletedListings.clear());

  test('tombstone mark/contains/unmark', () {
    expect(DeletedListings.contains('x'), isFalse);
    DeletedListings.mark('x');
    expect(DeletedListings.contains('x'), isTrue);
    DeletedListings.unmark('x');
    expect(DeletedListings.contains('x'), isFalse);
  });

  testWidgets('deleting own listing removes the card immediately',
      (tester) async {
    final store = DemoStore.instance;
    final listing = store.addRequest(
      ownerId: DemoStore.demoUid,
      ownerName: store.profileName,
      title: 'Delete me please',
      description: 'desc',
      offerCategory: 'other',
      validDays: 7,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [demoModeProvider.overrideWith((ref) => true)],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MyRequestsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete me please'), findsOneWidget);

    final deleteButton = find.byIcon(Icons.delete_outline_rounded).first;
    await tester.ensureVisible(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    // Confirm dialog.
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Delete me please'), findsNothing);
    expect(DeletedListings.contains(listing.id), isTrue);
    expect(store.requests.any((r) => r.id == listing.id), isFalse);
    // Let the success SnackBar timer finish.
    await tester.pump(const Duration(seconds: 5));
  });
}
