import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/application_flow.dart';
import 'package:mutual_aid_swap_app/core/community_succession.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/expiry_sweep.dart';
import 'package:mutual_aid_swap_app/core/listing_discovery.dart';
import 'package:mutual_aid_swap_app/core/models/community_model.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/pagination.dart';
import 'package:shared_preferences/shared_preferences.dart';

CommunityModel _community({
  List<String> memberIds = const ['owner', 'm1', 'm2', 'm3'],
  List<String> moderatorIds = const [],
}) =>
    CommunityModel(
      id: 'c1',
      name: 'Neighbours',
      areaLabel: 'Eindhoven',
      ownerId: 'owner',
      ownerName: 'Owner',
      moderatorIds: moderatorIds,
      memberIds: memberIds,
      createdAt: DateTime(2026, 12, 1),
    );

RequestModel _listing({
  String id = 'l1',
  String ownerId = 'someone',
  String status = 'open',
  bool repeatWeekly = false,
  DateTime? expiresAt,
  DateTime? createdAt,
  String title = 'Help',
  String offerCategory = 'food',
}) =>
    RequestModel(
      id: id,
      ownerId: ownerId,
      title: title,
      description: 'desc',
      offerCategory: offerCategory,
      status: status,
      repeatWeekly: repeatWeekly,
      createdAt: createdAt ?? DateTime(2026, 12, 20),
      expiresAt: expiresAt ?? DateTime(2026, 12, 26),
    );

void main() {
  group('community succession', () {
    test('longest-standing moderator succeeds over older member', () {
      // memberIds order is join order: m1 joined before m2, but
      // m2 is a moderator, so m2 succeeds.
      expect(communitySuccessor(_community(moderatorIds: const ['m2'])), 'm2');
    });

    test('earliest moderator in join order wins among moderators', () {
      expect(communitySuccessor(_community(moderatorIds: const ['m3', 'm2'])),
          'm2');
    });

    test('no moderator: longest-standing member succeeds', () {
      expect(communitySuccessor(_community()), 'm1');
    });

    test('stale moderator who is not a member never succeeds', () {
      expect(
          communitySuccessor(_community(moderatorIds: const ['ghost'])), 'm1');
    });

    test('owner alone: no successor (community is deleted)', () {
      expect(
          communitySuccessor(_community(memberIds: const ['owner'])), isNull);
      // Legacy owner never seeded into memberIds, nobody else.
      expect(communitySuccessor(_community(memberIds: const [])), isNull);
    });

    test('transfer removes old owner, keeps everyone else', () {
      final transferred = transferCommunityOwnership(
        _community(moderatorIds: const ['m2', 'm3']),
        successorId: 'm2',
        successorName: 'M Two',
      );
      expect(transferred.ownerId, 'm2');
      expect(transferred.ownerName, 'M Two');
      expect(transferred.memberIds, ['m1', 'm2', 'm3']);
      // Successor is owner now, not also a moderator; m3 stays.
      expect(transferred.moderatorIds, ['m3']);
      expect(transferred.isMember('owner'), isFalse);
      expect(transferred.isOwner('m2'), isTrue);
    });

    test('notice recipients exclude owner and successor, capped', () {
      final many = _community(memberIds: [
        'owner',
        'successor',
        for (var i = 0; i < 300; i++) 'member-$i',
      ]);
      final recipients =
          ownershipNoticeRecipients(many, successorId: 'successor');
      expect(recipients.length, kOwnershipNoticeMemberCap);
      expect(recipients, isNot(contains('owner')));
      expect(recipients, isNot(contains('successor')));
    });
  });

  group('expiry sweep', () {
    final now = DateTime(2026, 12, 27, 12);

    test('only open, expired, non-recurring listings are sweepable', () {
      expect(isSweepableExpired(_listing(), now), isTrue);
      expect(
          isSweepableExpired(_listing(expiresAt: DateTime(2026, 12, 28)), now),
          isFalse);
      expect(isSweepableExpired(_listing(status: 'closed'), now), isFalse);
      expect(isSweepableExpired(_listing(status: 'expired'), now), isFalse);
      // Weekly-recurring: only the owner republishes, strangers
      // must not kill it.
      expect(isSweepableExpired(_listing(repeatWeekly: true), now), isFalse);
    });

    test('candidates are oldest-expiry first, capped, skip tried', () {
      final listings = [
        _listing(id: 'a', expiresAt: DateTime(2026, 12, 26)),
        _listing(id: 'b', expiresAt: DateTime(2026, 12, 20)),
        _listing(id: 'c', expiresAt: DateTime(2026, 12, 22)),
        _listing(id: 'd', expiresAt: DateTime(2027, 1, 5)),
      ];
      final picked =
          sweepCandidates(listings, now, alreadyTried: {'c'}, cap: 5);
      expect(picked.map((r) => r.id), ['b', 'a']);
      expect(
          sweepCandidates(listings, now, alreadyTried: {}, cap: 1)
              .map((r) => r.id),
          ['b']);
    });

    test('dedupe keys are deterministic and shared owner/sweeper', () {
      final listing = _listing(id: 'l9');
      expect(expiryNoticeKey(listing),
          'exp_l9_${listing.expiresAt.millisecondsSinceEpoch}');
      expect(expiryClosedNoticeKey('l9_applicant', listing),
          'closed_l9_applicant_${listing.expiresAt.millisecondsSinceEpoch}');
    });
  });

  group('pagination', () {
    final day = DateTime.utc(2027, 1, 1);
    test('a short cached page never closes the server window', () {
      final window = FeedWindow();
      window.live(fromCache: true, count: 1, limit: 60, tail: day);
      expect(window.canPage, isFalse);
      expect(window.exhausted, isFalse);
      expect(window.covers(day, includeBoundary: false), isFalse);
      window.live(fromCache: false, count: 60, limit: 60, tail: day);
      expect(window.canPage, isTrue);
      expect(window.covers(day, includeBoundary: false), isTrue);
      expect(window.covers(day, includeBoundary: true), isFalse);
      expect(
          window.covers(day.subtract(const Duration(hours: 1)),
              includeBoundary: false),
          isFalse);
    });
    test('older pages survive metadata changes and reset after an offline gap',
        () {
      final window = FeedWindow();
      final older = day.subtract(const Duration(days: 2));
      window.live(fromCache: false, count: 60, limit: 60, tail: day);
      window.append(count: 60, limit: 60, tail: older);
      window.live(fromCache: true, count: 0, limit: 60, tail: null);
      expect(window.canPage, isFalse);
      expect(window.covers(day, includeBoundary: false), isFalse);
      window.live(fromCache: false, count: 60, limit: 60, tail: day);
      expect(window.oldest, older);
      expect(window.covers(day, includeBoundary: true), isTrue);
      window.append(count: 0, limit: 60, tail: null);
      expect(window.canPage, isFalse);
      expect(window.covers(DateTime.utc(2000), includeBoundary: true), isTrue);
      window.reset();
      window.live(fromCache: false, count: 60, limit: 60, tail: day);
      expect(window.covers(older, includeBoundary: false), isFalse);
    });
    test('only a confirmed empty page establishes an empty feed', () {
      final window = FeedWindow();
      window.live(fromCache: true, count: 0, limit: 60, tail: null);
      expect(window.covers(day, includeBoundary: false), isFalse);
      window.live(fromCache: false, count: 0, limit: 60, tail: null);
      expect(window.covers(day, includeBoundary: false), isTrue);
      expect(window.canPage, isFalse);
    });
    test('merge dedupes by id, later copy wins, newest first', () {
      final older = _listing(
          id: 'a', title: 'old copy', createdAt: DateTime(2026, 12, 25));
      final fresher = _listing(
          id: 'a',
          title: 'live copy',
          status: 'expired',
          createdAt: DateTime(2026, 12, 25));
      final other = _listing(id: 'b', createdAt: DateTime(2026, 12, 26));
      final merged = mergePaged(
        [
          [older, other],
          [fresher]
        ],
        idOf: (r) => r.id,
        createdAtOf: (r) => r.createdAt,
      );
      expect(merged.map((r) => r.id), ['b', 'a']);
      expect(merged.last.title, 'live copy');
      expect(merged.last.status, 'expired');
    });

    test('pushed-out docs retained only from a full live page', () {
      final previous = [_listing(id: 'a'), _listing(id: 'b')];
      final nextFull = [_listing(id: 'c'), _listing(id: 'a')];
      expect(
          pushedOutOfLivePage(previous, nextFull,
              pageSize: 2, idOf: (r) => r.id).map((r) => r.id),
          ['b']);
      // Non-full page: absence means deletion, retain nothing.
      expect(
          pushedOutOfLivePage(previous, [_listing(id: 'a')],
              pageSize: 2, idOf: (r) => r.id),
          isEmpty);
    });

    test('short page means exhausted', () {
      expect(pageExhausted(fetched: 59, pageSize: 60), isTrue);
      expect(pageExhausted(fetched: 60, pageSize: 60), isFalse);
      expect(pageExhausted(fetched: 0, pageSize: 60), isTrue);
    });

    test('auto-load only for active filters with too few results', () {
      bool check({
        bool filters = true,
        int results = 3,
        bool hasMore = true,
        bool loading = false,
        int used = 0,
      }) =>
          shouldAutoLoadMore(
            filtersActive: filters,
            resultCount: results,
            revealWindow: PageSizes.feedReveal,
            hasMore: hasMore,
            loadingMore: loading,
            autoLoadsUsed: used,
          );
      expect(check(), isTrue);
      expect(check(filters: false), isFalse);
      expect(check(results: PageSizes.feedReveal), isFalse);
      expect(check(hasMore: false), isFalse);
      expect(check(loading: true), isFalse);
      expect(check(used: PageSizes.maxAutoLoadPages), isFalse);
    });

    test('many-listings filter/sort/merge stays fast', () {
      // Seeded-many performance check: 1000 listings through the
      // same merge + query-match + sort the feed runs per build.
      final base = DateTime(2026, 12, 27);
      final listings = [
        for (var i = 0; i < 1000; i++)
          _listing(
            id: 'bulk-$i',
            title: i % 97 == 0 ? 'Needle help $i' : 'Neighbour help $i',
            offerCategory: i.isEven ? 'food' : 'transport',
            createdAt: base.subtract(Duration(hours: i)),
            expiresAt: base.add(const Duration(days: 7)),
          ),
      ];
      final watch = Stopwatch()..start();
      final merged = mergePaged([listings],
          idOf: (r) => r.id, createdAtOf: (r) => r.createdAt);
      final matches =
          merged.where((r) => listingMatchesQuery(r, 'needle')).toList();
      final food = merged.where((r) => r.offerCategory == 'food').toList()
        ..sort((a, b) => compareListings(a, b, 'soon'));
      watch.stop();
      expect(merged.length, 1000);
      expect(matches.length, 11);
      expect(food.length, 500);
      // Generous bound for shared CI; locally this is milliseconds.
      expect(watch.elapsedMilliseconds, lessThan(2000),
          reason: 'merge+filter+sort of 1000 listings took '
              '${watch.elapsedMilliseconds}ms');
    });
  });

  group('demo mirror', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await DemoStore.instance.init();
    });

    test('demo succession transfers owned community to moderator', () {
      final store = DemoStore.instance;
      // Seeded Strijp community: demo user owns, seed-demo-2 mods.
      final before = store.communityById('demo-community-strijp')!;
      expect(before.ownerId, DemoStore.demoUid);
      final successor = store.handleOwnerAccountDeletion(
          'demo-community-strijp', DemoStore.demoUid,
          ownerName: 'Demo');
      expect(successor, 'seed-demo-2');
      final after = store.communityById('demo-community-strijp')!;
      expect(after.ownerId, 'seed-demo-2');
      expect(after.isMember(DemoStore.demoUid), isFalse);
      // Invite code and members survive the handover.
      expect(after.inviteCode, before.inviteCode);
      expect(after.memberIds.length, before.memberIds.length - 1);
    });

    test('demo succession deletes community when owner is alone', () {
      final store = DemoStore.instance;
      final solo = store.addCommunity(
        ownerId: DemoStore.demoUid,
        ownerName: 'Demo',
        name: 'Solo test community',
        areaLabel: 'Eindhoven',
        description: '',
      );
      final successor = store.handleOwnerAccountDeletion(
          solo.id, DemoStore.demoUid,
          ownerName: 'Demo');
      expect(successor, '');
      expect(store.communityById(solo.id), isNull);
    });

    test('demo sweep flips expired listing once, notifies owner', () {
      final store = DemoStore.instance;
      final expired = RequestModel(
        id: 'demo-sweep-test',
        ownerId: DemoStore.demoUid,
        title: 'Expired own listing',
        description: 'desc',
        offerCategory: 'food',
        createdAt: DateTime.now().subtract(const Duration(days: 20)),
        expiresAt: DateTime.now().subtract(const Duration(days: 1)),
      );
      store.requests.add(expired);
      final before = store.notifications.length;
      expect(
          store.sweepExpiredListing(expired,
              actorId: 'seed-demo-1', actorName: 'Sanne'),
          isTrue);
      expect(store.requests.firstWhere((r) => r.id == expired.id).status,
          'expired');
      expect(store.notifications.length, before + 1);
      // Second sweep: already expired, no duplicate notice.
      expect(
          store.sweepExpiredListing(expired,
              actorId: 'seed-demo-1', actorName: 'Sanne'),
          isFalse);
      expect(store.notifications.length, before + 1);
      store.requests.removeWhere((r) => r.id == expired.id);
    });

    test('expiry closed notice is exactly-once, not refreshed', () {
      final store = DemoStore.instance;
      store.addTypedNotification(
          type: 'listing_closed', actorId: 'o', dedupeKey: 'closed_app1_123');
      store.markNotificationRead('closed_app1_123');
      store.addTypedNotification(
          type: 'listing_closed', actorId: 'o', dedupeKey: 'closed_app1_123');
      final notices =
          store.notifications.where((n) => n.id == 'closed_app1_123');
      expect(notices.length, 1);
      expect(notices.single.read, isTrue);
      store.notifications.removeWhere((n) => n.id == 'closed_app1_123');
    });
  });

  group('unlimited capacity offers', () {
    RequestModel offer(
            {int capacity = 0, List<String> participants = const []}) =>
        RequestModel(
          id: 'u1',
          ownerId: 'owner',
          title: 'Ladder to lend',
          description: 'desc',
          offerCategory: 'tools',
          kind: 'offer',
          capacity: capacity,
          participants: participants,
          expiresAt: DateTime(2027, 1, 20),
        );

    test('capacity 0 is unlimited: never full, never group', () {
      final r = offer(participants: ['owner', 'a', 'b', 'c']);
      expect(r.isUnlimited, isTrue);
      expect(r.isFull, isFalse);
      expect(r.isGroup, isFalse);
      expect(r.acceptedCount, 3);
    });

    test('canSelectInto always true for unlimited', () {
      expect(
          canSelectInto(
              participants: ['owner', for (var i = 0; i < 60; i++) 'p$i'],
              ownerId: 'owner',
              capacity: 0,
              applicantId: 'new'),
          isTrue);
      expect(
          canSelectInto(
              participants: const ['owner', 'a'],
              ownerId: 'owner',
              capacity: 1,
              applicantId: 'new'),
          isFalse);
    });

    test('fromMap keeps 0 sentinel, corrupt negative becomes 1', () {
      Map<String, dynamic> base(int capacity) => {
            'ownerId': 'o',
            'title': 't',
            'description': 'd',
            'offerCategory': 'tools',
            'kind': 'offer',
            'capacity': capacity,
            'expiresAt': '2027-01-20T00:00:00.000',
            'createdAt': '2026-12-20T00:00:00.000',
          };
      expect(RequestModel.fromJson(base(0), id: 'x').capacity, 0);
      expect(RequestModel.fromJson(base(-3), id: 'x').capacity, 1);
      expect(RequestModel.fromJson(base(99), id: 'x').capacity, 50);
    });

    test('demo seed carries an unlimited offer', () {
      final unlimited =
          DemoStore.instance.requests.where((r) => r.isUnlimited).toList();
      expect(unlimited, isNotEmpty);
      expect(unlimited.first.isOffer, isTrue);
      expect(unlimited.first.isFull, isFalse);
    });
  });
}
