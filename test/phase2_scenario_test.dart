import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/listing_discovery.dart';
import 'package:mutual_aid_swap_app/core/model_parse.dart';
import 'package:mutual_aid_swap_app/core/models/application_model.dart';
import 'package:mutual_aid_swap_app/core/models/community_model.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/models/reward_model.dart';
import 'package:mutual_aid_swap_app/core/models/user_model.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/repositories/community_repository.dart';
import 'package:mutual_aid_swap_app/core/saved_search.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phase-2 overnight scenario audit (2026-12-27): legacy
/// fail-closed defaults beyond community visibility, Turkish
/// search folding, and saved-search batch progression.
void main() {
  group('legacy id lists fail closed', () {
    test('null/non-string/blank/duplicate entries never become uids', () {
      expect(
        parseStringList(['u1', null, 42, '', '  ', 'u1', ' u2 ']),
        ['u1', 'u2'],
      );
      expect(parseStringList(null), isEmpty);
      expect(parseStringList('only-me'), ['only-me']);
    });

    test('duplicate participants do not eat capacity', () {
      final r = RequestModel.fromJson({
        'ownerId': 'o',
        'title': 't',
        'description': 'd',
        'offerCategory': 'food',
        'capacity': 2,
        'participants': ['o', 'a', 'a', null, ''],
        'expiresAt': '2027-01-03T10:00:00.000Z',
      }, id: 'r1');
      expect(r.participants, ['o', 'a']);
      expect(r.acceptedCount, 1);
      expect(r.isFull, isFalse);
    });

    test('duplicate members do not inflate member count', () {
      final c = CommunityModel.fromJson({
        'name': 'Mahalle',
        'ownerId': 'o',
        'memberIds': ['o', 'a', 'a', null],
        'moderatorIds': ['a', 'a'],
        'createdAt': '2026-12-20T10:00:00.000Z',
      }, id: 'c1');
      expect(c.memberCount, 2);
      expect(c.moderatorIds, ['a']);
    });
  });

  group('legacy status/value defaults fail closed', () {
    test('unknown listing status reads closed, missing reads open', () {
      RequestModel withStatus(Object? s) => RequestModel.fromJson({
            'ownerId': 'o',
            'title': 't',
            'description': 'd',
            'offerCategory': 'food',
            if (s != null) 'status': s,
            'expiresAt': '2027-01-03T10:00:00.000Z',
          }, id: 'r');
      expect(withStatus(null).status, 'open');
      expect(withStatus('').status, 'open');
      expect(withStatus('archived-v2').status, 'closed');
      expect(withStatus('completed').status, 'completed');
    });

    test('repeatDays clamps to the rules range', () {
      final r = RequestModel.fromJson({
        'ownerId': 'o',
        'title': 't',
        'description': 'd',
        'offerCategory': 'food',
        'repeatDays': 9999,
        'expiresAt': '2027-01-03T10:00:00.000Z',
      }, id: 'r');
      expect(r.repeatDays, 90);
    });

    test('unknown join-request status reads rejected, missing pending', () {
      CommunityJoinRequest jr(Object? s) => CommunityJoinRequest.fromJson({
            'uid': 'u',
            if (s != null) 'status': s,
            'createdAt': '2026-12-20T10:00:00.000Z',
          }, id: 'u');
      expect(jr(null).status, 'pending');
      expect(jr('banned').status, 'rejected');
      expect(jr('approved').status, 'approved');
    });

    test('profile coords round, rating/counts clamp', () {
      final u = UserModel.fromJson({
        'name': 'A',
        'latitude': 51.441642,
        'longitude': 5.469722,
        'rating': 99,
        'helpGiven': -3,
        'helpReceived': '7',
      }, uid: 'u');
      expect(u.latitude, 51.44);
      expect(u.longitude, 5.47);
      expect(u.rating, 5);
      expect(u.helpGiven, 0);
      expect(u.helpReceived, 7);
    });

    test('missing reward stars read 0, never an invented 5', () {
      final r = RewardModel.fromJson(
          {'requestId': 'r', 'fromUid': 'a', 'toUid': 'b'},
          id: 'x');
      expect(r.stars, 0);
      final r2 = RewardModel.fromJson(
          {'requestId': 'r', 'fromUid': 'a', 'toUid': 'b', 'stars': 42},
          id: 'y');
      expect(r2.stars, 5);
    });

    test('notification stars and application rsvp normalize', () {
      final n = AppNotification.fromJson({'type': 'help_completed', 'stars': 9},
          id: 'n');
      expect(n.stars, 5);
      final a = ApplicationModel.fromJson({
        'requestId': 'r',
        'ownerId': 'o',
        'applicantId': 'b',
        'status': 'active',
        'rsvp': 'maybe',
      }, id: 'r_b');
      expect(a.rsvp, '');
    });
  });

  group('Turkish search folding', () {
    RequestModel listing(String title) => RequestModel(
          id: 'r',
          ownerId: 'o',
          title: title,
          description: '',
          offerCategory: 'other',
          expiresAt: DateTime.utc(2027, 2, 1),
        );

    test('I/İ/ı variants find each other', () {
      expect(listingMatchesQuery(listing('Işık tamiri'), 'IŞIK'), isTrue);
      expect(listingMatchesQuery(listing('IŞIK'), 'ışık'), isTrue);
      expect(listingMatchesQuery(listing('İstanbul buluşması'), 'istanbul'),
          isTrue);
      expect(listingMatchesQuery(listing('Bisiklet'), 'IŞIK'), isFalse);
    });

    test('community search folds too', () {
      final c = CommunityModel(
        id: 'c',
        name: 'Işık Mahallesi',
        ownerId: 'o',
        createdAt: DateTime.utc(2026, 12, 20),
      );
      expect(communityMatchesQuery(c, 'IŞIK'), isTrue);
      expect(communityMatchesQuery(c, 'mahallesi'), isTrue);
    });

    test('recent searches dedupe across I variants', () {
      expect(addRecentSearch(['Işık'], 'ışık'), ['ışık']);
      expect(normalizeRecentSearches(['IŞIK', 'ışık', 'ev']), ['IŞIK', 'ev']);
    });
  });

  group('saved-search batches progress past the cap', () {
    RequestModel at(String id, int hour) => RequestModel(
          id: id,
          ownerId: 'other',
          title: 'bike $id',
          description: '',
          offerCategory: 'vehicle',
          createdAt: DateTime.utc(2026, 12, 26, hour),
          expiresAt: DateTime.utc(2027, 1, 26),
        );

    test('oldest first, watermark advances batch by batch', () {
      final listings = [for (var h = 1; h <= 7; h++) at('l$h', h)];
      var search = SavedSearch(
        id: 'ss',
        query: 'bike',
        createdAt: DateTime.utc(2026, 12, 25),
        lastCheckedAt: DateTime.utc(2026, 12, 25),
      );
      final first = savedSearchNewMatches(search, listings, uid: 'me');
      expect(first.map((r) => r.id), ['l1', 'l2', 'l3', 'l4', 'l5']);
      final wm = savedSearchWatermark(
        alerted: first,
        cap: 5,
        now: DateTime.utc(2026, 12, 27),
        previous: search.lastCheckedAt,
      );
      expect(wm, DateTime.utc(2026, 12, 26, 5));
      search = search.copyWith(lastCheckedAt: wm);
      final second = savedSearchNewMatches(search, listings, uid: 'me');
      expect(second.map((r) => r.id), ['l6', 'l7']);
      // Partial batch advances to now.
      expect(
        savedSearchWatermark(
          alerted: second,
          cap: 5,
          now: DateTime.utc(2026, 12, 27),
          previous: wm,
        ),
        DateTime.utc(2026, 12, 27),
      );
    });
  });

  group('own community listings visible in community (2026-12-27)', () {
    test('legacy owner not seeded in memberIds is still a member', () {
      final c = CommunityModel.fromJson({
        'name': 'Mahalle',
        'ownerId': 'owner',
        'memberIds': ['someone'],
        'createdAt': '2026-12-20T10:00:00.000Z',
      }, id: 'c1');
      expect(c.isMember('owner'), isTrue);
      expect(c.isLeader('owner'), isTrue);
      expect(c.memberCount, 2);
      expect(c.isMember('stranger'), isFalse);
    });

    test('demo community listings include own community-only listing',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = DemoStore.instance;
      await store.init();
      store.setDemoMode(true);
      final community = store.addCommunity(
        ownerId: DemoStore.demoUid,
        ownerName: 'Demo',
        name: 'Phase2 Neighbours',
        areaLabel: 'Strijp, Eindhoven',
        description: 'test',
      );
      final listing = store.addRequest(
        ownerId: DemoStore.demoUid,
        ownerName: 'Demo',
        title: 'Own community listing',
        description: 'only for members',
        offerCategory: 'food',
        validDays: 7,
        communityId: community.id,
        communityName: community.name,
      );
      expect(listing.isCommunityOnly, isTrue);
      final items = await DemoCommunityRepository()
          .watchCommunityListings(community.id)
          .first;
      expect(items.map((r) => r.id), contains(listing.id));
    });
  });
}
