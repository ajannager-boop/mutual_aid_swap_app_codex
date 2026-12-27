import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/models/user_model.dart';
import 'package:mutual_aid_swap_app/core/providers.dart';
import 'package:mutual_aid_swap_app/core/repositories/user_repository.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:mutual_aid_swap_app/ui/widgets/live_name.dart';
import 'package:mutual_aid_swap_app/ui/widgets/request_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUserRepository implements UserRepository {
  _FakeUserRepository(this.names);
  final Map<String, String> names;

  @override
  Future<UserModel?> getUser(String uid) async =>
      names.containsKey(uid) ? UserModel(uid: uid, name: names[uid]!) : null;

  @override
  Future<String> getDisplayName(String uid) async => names[uid] ?? '';

  @override
  Future<void> saveUser(UserModel user) async {
    names[user.uid] = user.name;
  }
}

Widget _wrap(Widget child, Map<String, String> names) {
  return ProviderScope(
    overrides: [
      userRepositoryProvider.overrideWithValue(_FakeUserRepository(names)),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  DemoStore.instance.translateMessages = false;

  group('live name resolution', () {
    testWidgets('LiveName shows current profile name over snapshot',
        (tester) async {
      await tester.pumpWidget(_wrap(
        const LiveNameText(uid: 'u1', fallback: 'Old Name'),
        {'u1': 'New Name'},
      ));
      await tester.pumpAndSettle();
      expect(find.text('New Name'), findsOneWidget);
      expect(find.text('Old Name'), findsNothing);
    });

    testWidgets('LiveName falls back when profile is unknown',
        (tester) async {
      await tester.pumpWidget(_wrap(
        const LiveNameText(uid: 'gone', fallback: 'Snapshot Name'),
        const {},
      ));
      await tester.pumpAndSettle();
      expect(find.text('Snapshot Name'), findsOneWidget);
    });

    testWidgets('listing card shows renamed owner, not stale ownerName',
        (tester) async {
      final request = RequestModel(
        id: 'r1',
        ownerId: 'u1',
        ownerName: 'Old Name',
        title: 'Ladder to lend',
        description: 'desc',
        offerCategory: 'home_repair',
        kind: 'offer',
        expiresAt: DateTime.now().add(const Duration(days: 7)),
      );
      await tester.pumpWidget(_wrap(
        RequestCard(request: request, onInterest: () {}),
        {'u1': 'New Name'},
      ));
      await tester.pumpAndSettle();
      expect(find.text('New Name'), findsOneWidget);
      expect(find.text('Old Name'), findsNothing);
    });
  });

  group('demo rename propagation', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await DemoStore.instance.init();
    });

    test('saveProfile rewrites own listings and communities', () {
      final store = DemoStore.instance;
      final before = store.profileName;
      addTearDown(() {
        store.saveProfile(
          name: before,
          email: store.profileEmail,
          locationLabel: store.profileLocation,
          skills: store.profileSkills,
        );
      });
      store.saveProfile(
        name: 'Renamed Person',
        email: store.profileEmail,
        locationLabel: store.profileLocation,
        skills: store.profileSkills,
      );
      final ownListings =
          store.requests.where((r) => r.ownerId == DemoStore.demoUid);
      expect(ownListings, isNotEmpty);
      expect(ownListings.every((r) => r.ownerName == 'Renamed Person'),
          isTrue);
      final ownCommunities =
          store.communities.where((c) => c.ownerId == DemoStore.demoUid);
      expect(ownCommunities, isNotEmpty);
      expect(
          ownCommunities.every((c) => c.ownerName == 'Renamed Person'),
          isTrue);
      // Other people's listings keep their names.
      expect(
          store.requests
              .where((r) => r.ownerId != DemoStore.demoUid)
              .every((r) => r.ownerName != 'Renamed Person'),
          isTrue);
    });
  });
}
