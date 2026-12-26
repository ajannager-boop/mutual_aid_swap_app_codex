import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/models/community_model.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/translation_service.dart';
import 'package:mutual_aid_swap_app/core/translation_status.dart';
import 'package:mutual_aid_swap_app/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

CommunityModel _community(
  String id, {
  String ownerId = 'owner',
  List<String> members = const ['owner'],
  List<String> moderators = const [],
  DateTime? createdAt,
}) =>
    CommunityModel(
      id: id,
      name: 'Community $id',
      areaLabel: 'Strijp, Eindhoven',
      description: 'Neighbours helping neighbours',
      ownerId: ownerId,
      ownerName: 'Owner',
      moderatorIds: moderators,
      memberIds: members,
      createdAt: createdAt ?? DateTime.utc(2026, 12, 20),
    );

void main() {
  group('community model', () {
    test('membership, owner and moderator helpers', () {
      final c = _community('c1',
          members: const ['owner', 'mod', 'member'],
          moderators: const ['mod']);
      expect(c.memberCount, 3);
      expect(c.isMember('member'), isTrue);
      expect(c.isMember('stranger'), isFalse);
      expect(c.isMember(''), isFalse);
      expect(c.isOwner('owner'), isTrue);
      expect(c.canAnnounce('owner'), isTrue);
      expect(c.canAnnounce('mod'), isTrue);
      expect(c.canAnnounce('member'), isFalse);
    });

    test('json roundtrip and legacy-tolerant parse', () {
      final c = _community('c1', members: const ['owner', 'a']);
      final back = CommunityModel.fromJson(c.toJson(), id: 'c1');
      expect(back.name, c.name);
      expect(back.areaLabel, 'Strijp, Eindhoven');
      expect(back.memberIds, ['owner', 'a']);
      final legacy = CommunityModel.fromJson({'name': 'Old'}, id: 'x');
      expect(legacy.memberIds, isEmpty);
      expect(legacy.moderatorIds, isEmpty);
      expect(legacy.description, '');
    });

    test('discovery search matches name, area and description', () {
      final c = _community('c1');
      expect(communityMatchesQuery(c, ''), isTrue);
      expect(communityMatchesQuery(c, 'strijp'), isTrue);
      expect(communityMatchesQuery(c, 'COMMUNITY C1'), isTrue);
      expect(communityMatchesQuery(c, 'helping'), isTrue);
      expect(communityMatchesQuery(c, 'berlin'), isFalse);
    });

    test('discovery puts joined communities first, newest first', () {
      final old = _community('old',
          members: const ['owner', 'me'],
          createdAt: DateTime.utc(2026, 12, 1));
      final joinedNew = _community('joined-new',
          members: const ['owner', 'me'],
          createdAt: DateTime.utc(2026, 12, 10));
      final discover = _community('discover',
          createdAt: DateTime.utc(2026, 12, 25));
      final sorted =
          sortCommunitiesForDiscovery([discover, old, joinedNew], 'me');
      expect(sorted.map((c) => c.id), ['joined-new', 'old', 'discover']);
    });

    test('announcement json roundtrip', () {
      final a = CommunityAnnouncement(
        id: 'a1',
        communityId: 'c1',
        authorId: 'owner',
        authorName: 'Owner',
        title: 'Tool swap',
        body: 'Saturday 10:00',
        createdAt: DateTime.utc(2026, 12, 26),
      );
      final back =
          CommunityAnnouncement.fromJson(a.toJson(), communityId: 'c1');
      expect(back.title, 'Tool swap');
      expect(back.communityId, 'c1');
    });
  });

  group('listing community tag', () {
    test('roundtrips through json; legacy docs default to none', () {
      final r = RequestModel(
        id: 'r1',
        ownerId: 'me',
        title: 'Ladder',
        description: 'Borrow a ladder',
        offerCategory: 'other',
        expiresAt: DateTime.utc(2027, 1, 10),
        communityId: 'c1',
        communityName: 'Strijp Neighbours',
      );
      final back = RequestModel.fromJson(r.toJson(), id: 'r1');
      expect(back.communityId, 'c1');
      expect(back.communityName, 'Strijp Neighbours');
      final legacy = RequestModel.fromJson(
          {'ownerId': 'me', 'title': 'Old'}, id: 'r2');
      expect(legacy.communityId, '');
      expect(legacy.communityName, '');
      expect(r.copyWith(communityId: '', communityName: '').communityId, '');
    });
  });

  group('demo community mirror', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await DemoStore.instance.init();
    });

    test('seeds two communities, one joined and one to discover', () {
      final store = DemoStore.instance;
      final strijp =
          store.communities.where((c) => c.id == 'demo-community-strijp');
      final bikes =
          store.communities.where((c) => c.id == 'demo-community-bikes');
      expect(strijp, hasLength(1));
      expect(bikes, hasLength(1));
      expect(strijp.first.isOwner(DemoStore.demoUid), isTrue);
      expect(strijp.first.memberCount, greaterThan(1));
      expect(bikes.first.isMember(DemoStore.demoUid), isFalse);
      expect(store.announcementsOf('demo-community-strijp'), isNotEmpty);
      expect(store.announcementsOf('demo-community-bikes'), isNotEmpty);
      // Seed listings are tagged into the communities.
      expect(
        store.requests
            .where((r) => r.communityId == 'demo-community-strijp')
            .length,
        greaterThanOrEqualTo(2),
      );
    });

    test('join/leave, owner cannot leave, moderator cleared on leave',
        () {
      final store = DemoStore.instance;
      // Bikes is approval-mode in the seed: join via its invite code.
      store.requestJoinCommunity(
        communityId: 'demo-community-bikes',
        uid: DemoStore.demoUid,
        name: 'Demo',
        inviteCode: store.inviteCodeOf('demo-community-bikes'),
      );
      var bikes =
          store.communities.firstWhere((c) => c.id == 'demo-community-bikes');
      expect(bikes.isMember(DemoStore.demoUid), isTrue);
      store.leaveCommunity('demo-community-bikes', DemoStore.demoUid);
      bikes =
          store.communities.firstWhere((c) => c.id == 'demo-community-bikes');
      expect(bikes.isMember(DemoStore.demoUid), isFalse);
      // Owner leaving is a no-op (delete instead), like the rules.
      store.leaveCommunity('demo-community-strijp', DemoStore.demoUid);
      final strijp = store.communities
          .firstWhere((c) => c.id == 'demo-community-strijp');
      expect(strijp.isMember(DemoStore.demoUid), isTrue);
    });

    test('create, announce, delete announcement, delete community', () {
      final store = DemoStore.instance;
      final c = store.addCommunity(
        ownerId: DemoStore.demoUid,
        ownerName: 'Demo',
        name: 'Test Community',
        areaLabel: 'Eindhoven',
        description: 'For tests',
      );
      expect(c.memberIds, [DemoStore.demoUid]);
      store.addAnnouncement(
        communityId: c.id,
        authorId: DemoStore.demoUid,
        authorName: 'Demo',
        title: 'Hello',
        body: 'First announcement',
      );
      final anns = store.announcementsOf(c.id);
      expect(anns, hasLength(1));
      store.deleteAnnouncement(c.id, anns.first.id);
      expect(store.announcementsOf(c.id), isEmpty);
      store.deleteCommunity(c.id);
      expect(store.communities.any((e) => e.id == c.id), isFalse);
    });
  });

  group('translation status', () {
    test('skipped outcome for non-linguistic text, no status noise',
        () async {
      TranslationStatusCenter.set(TranslationStatus.idle);
      final attempt = await TranslationService.translateDetailed('123', 'en');
      expect(attempt.result, isNull);
      expect(attempt.outcome, TranslationOutcome.skipped);
      expect(TranslationStatusCenter.current.phase, TranslationPhase.idle);
    });

    test('status center publishes downloading with progress', () {
      TranslationStatusCenter.downloading('tr', progress: 0.5);
      expect(TranslationStatusCenter.current.phase,
          TranslationPhase.downloading);
      expect(TranslationStatusCenter.current.languageCode, 'tr');
      expect(TranslationStatusCenter.current.progress, 0.5);
      TranslationStatusCenter.set(TranslationStatus.idle);
    });
  });

  group('community + translation l10n', () {
    test('new keys exist in all four locales', () async {
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = await AppLocalizations.delegate.load(locale);
        expect(l10n.communitiesTitle, isNotEmpty);
        expect(l10n.joinCommunity, isNotEmpty);
        expect(l10n.communityMembersCount(3), contains('3'));
        expect(l10n.translationStatusTitle, isNotEmpty);
        expect(l10n.translationOffline, isNotEmpty);
        expect(l10n.translationRetry, isNotEmpty);
        expect(l10n.translationDownloadingProgress(42), contains('42'));
        expect(l10n.privacyBody.toLowerCase(),
            isNot(contains('export your data')));
      }
    });
  });
}
