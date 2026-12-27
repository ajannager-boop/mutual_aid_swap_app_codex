import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/widgets/request_card.dart';

void main() {
  DemoStore.instance.translateMessages = false;

  test('capacityCountLabel never renders the 0 sentinel', () {
    final unlimited = RequestModel(
      id: 'u',
      ownerId: 'o',
      title: 't',
      description: 'd',
      offerCategory: 'other',
      kind: 'offer',
      capacity: 0,
      participants: const ['o', 'a', 'b'],
      expiresAt: DateTime.now().add(const Duration(days: 7)),
    );
    expect(unlimited.capacityCountLabel, '2/∞');
    expect(unlimited.copyWith(capacity: 10).capacityCountLabel, '2/10');
  });

  testWidgets('unlimited group card shows ∞, not /0', (tester) async {
    final request = RequestModel(
      id: 'u1',
      ownerId: 'o1',
      ownerName: 'Owner',
      title: 'Soup distribution',
      description: 'desc',
      offerCategory: 'food',
      kind: 'offer',
      capacity: 0,
      groupActivity: true,
      participants: const ['o1', 'a'],
      expiresAt: DateTime.now().add(const Duration(days: 7)),
    );
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body: SingleChildScrollView(
                child: RequestCard(request: request, onInterest: () {}))),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('1/∞'), findsOneWidget);
    expect(find.textContaining('/0'), findsNothing);
    expect(find.textContaining('0 people'), findsNothing);
  });
}
