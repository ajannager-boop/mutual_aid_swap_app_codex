import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/screens/request_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

RequestModel listing({
  String id = 'r1',
  String ownerId = 'owner1',
  bool photo = false,
  String visibility = 'public',
  String communityId = '',
  int capacity = 1,
}) {
  return RequestModel(
    id: id,
    ownerId: ownerId,
    ownerName: 'Elif D.',
    title: 'Ladder to lend this weekend',
    description: 'A sturdy ladder, pick up in the neighbourhood.',
    offerCategory: 'tools',
    kind: 'offer',
    city: 'Eindhoven',
    countryCode: 'NL',
    locationLabel: 'Strijp, Eindhoven',
    capacity: capacity,
    participants: [ownerId],
    visibility: visibility,
    communityId: communityId,
    hasPhoto: photo,
    photoCount: photo ? 1 : 0,
    expiresAt: DateTime.now().add(const Duration(days: 20)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    DemoStore.instance.demoMode = true;
    DemoStore.instance.translateMessages = false;
    await DemoStore.instance.init();
    DemoStore.instance.demoMode = true;
  });

  Future<void> pumpDetail(WidgetTester tester, RequestModel r) async {
    DemoStore.instance.translateMessages = false;
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: RequestDetailScreen(key: UniqueKey(), request: r),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('detail plain listing renders', (tester) async {
    await pumpDetail(tester, listing());
    expect(find.text('Ladder to lend this weekend'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail own listing renders', (tester) async {
    await pumpDetail(tester, listing(ownerId: DemoStore.demoUid));
    expect(find.text('Ladder to lend this weekend'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail photo listing renders', (tester) async {
    await pumpDetail(tester, listing(photo: true));
    expect(find.text('Ladder to lend this weekend'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail community listing renders for member',
      (tester) async {
    final community = DemoStore.instance.communities.first;
    await pumpDetail(
        tester,
        listing(
            visibility: 'community', communityId: community.id));
    expect(find.text('Ladder to lend this weekend'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail seeded demo listings all render', (tester) async {
    for (final r in DemoStore.instance.requests) {
      await pumpDetail(tester, r);
      final ex = tester.takeException();
      expect(ex, isNull, reason: 'listing ${r.id} ${r.title}: $ex');
      expect(find.text(r.title), findsWidgets,
          reason: 'listing ${r.id} title visible');
    }
  });
}

// (unlimited detail badge covered in known_risks_test model tests;
// the seeded unlimited offer renders through the loop above.)
