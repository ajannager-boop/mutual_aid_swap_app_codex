import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/deep_link.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/invite.dart';
import 'package:mutual_aid_swap_app/core/metrics.dart';
import 'package:mutual_aid_swap_app/core/models/application_model.dart';
import 'package:mutual_aid_swap_app/core/models/community_model.dart';
import 'package:mutual_aid_swap_app/core/models/message_model.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/repositories/demo_repositories.dart';
import 'package:shared_preferences/shared_preferences.dart';

RequestModel _listing({
  String visibility = 'public',
  String communityId = '',
  String ownerId = 'owner',
}) =>
    RequestModel(
      id: 'l1',
      ownerId: ownerId,
      title: 'Help',
      description: 'desc',
      offerCategory: 'food',
      expiresAt: DateTime.now().add(const Duration(days: 7)),
      communityId: communityId,
      communityName: communityId.isEmpty ? '' : 'Neighbours',
      visibility: visibility,
    );

void main() {
  group('listing visibility', () {
    test('posting into a community defaults to community-only', () {
      expect(resolveListingVisibility(communityId: 'c1'), 'community');
      expect(resolveListingVisibility(communityId: ''), 'public');
      expect(
          resolveListingVisibility(
              visibility: 'public', communityId: 'c1'),
          'public');
      expect(
          resolveListingVisibility(
              visibility: 'community', communityId: ''),
          'public');
      // Fail-closed: unknown values inside a community are
      // community-only, never public.
      expect(
          resolveListingVisibility(
              visibility: 'bogus', communityId: 'c1'),
          'community');
    });

    test('legacy tagged listing without visibility is gated', () {
      // Regression (2026-12-27): a listing posted into a
      // community before visibility existed must not become
      // public just because the field is missing.
      final legacy = RequestModel.fromJson({
        'ownerId': 'o',
        'title': 'Old',
        'description': 'd',
        'offerCategory': 'food',
        'expiresAt': DateTime.now().toIso8601String(),
        'communityId': 'c1',
        'communityName': 'Neighbours',
      }, id: 'old');
      expect(legacy.visibility, 'community');
      expect(legacy.isCommunityOnly, isTrue);
      expect(
          listingVisibleTo(legacy, uid: 'stranger', memberCommunityIds: {}),
          isFalse);
      // Untagged legacy documents stay public.
      final untagged = RequestModel.fromJson({
        'ownerId': 'o',
        'title': 'Old',
        'description': 'd',
        'offerCategory': 'food',
        'expiresAt': DateTime.now().toIso8601String(),
      }, id: 'old2');
      expect(untagged.visibility, 'public');
      // Explicit public inside a community stays public (the
      // poster's deliberate choice).
      final explicit = RequestModel.fromJson({
        'ownerId': 'o',
        'title': 'Old',
        'description': 'd',
        'offerCategory': 'food',
        'expiresAt': DateTime.now().toIso8601String(),
        'communityId': 'c1',
        'visibility': 'public',
      }, id: 'old3');
      expect(explicit.visibility, 'public');
    });

    test('community-only needs a community and round-trips', () {
      expect(_listing(visibility: 'community').visibility, 'public');
      final gated = _listing(visibility: 'community', communityId: 'c1');
      expect(gated.isCommunityOnly, isTrue);
      final back = RequestModel.fromJson(gated.toJson(), id: gated.id);
      expect(back.visibility, 'community');
      expect(back.communityId, 'c1');
    });

    test('listingVisibleTo mirrors the read rule', () {
      final gated = _listing(visibility: 'community', communityId: 'c1');
      expect(
          listingVisibleTo(gated, uid: 'stranger', memberCommunityIds: {}),
          isFalse);
      expect(
          listingVisibleTo(gated,
              uid: 'member', memberCommunityIds: {'c1'}),
          isTrue);
      expect(listingVisibleTo(gated, uid: 'owner', memberCommunityIds: {}),
          isTrue);
      expect(
          listingVisibleTo(gated,
              uid: 'stranger', memberCommunityIds: {}, isAdmin: true),
          isTrue);
      final open = _listing(communityId: 'c1');
      expect(
          listingVisibleTo(open, uid: 'stranger', memberCommunityIds: {}),
          isTrue);
    });
  });

  group('community join mode + invite code', () {
    test('legacy community needs approval; toJson hides the code', () {
      // Regression (2026-12-27): a community created before
      // join modes existed must not let anyone join directly
      // just because joinMode is missing.
      final legacy = CommunityModel.fromJson({'name': 'Old'}, id: 'x');
      expect(legacy.joinMode, 'approval');
      expect(legacy.isApproval, isTrue);
      // Only an explicit stored 'open' opens joining; unknown
      // values fail closed too.
      expect(
          CommunityModel.fromJson({'name': 'O', 'joinMode': 'open'}, id: 'y')
              .isApproval,
          isFalse);
      expect(
          CommunityModel.fromJson({'name': 'O', 'joinMode': 'bogus'}, id: 'z')
              .isApproval,
          isTrue);
      final c = CommunityModel(
        id: 'c1',
        name: 'Neighbours',
        areaLabel: 'Strijp, Eindhoven',
        ownerId: 'owner',
        memberIds: const ['owner'],
        createdAt: DateTime.utc(2026, 12, 26),
        joinMode: 'approval',
        inviteCode: 'ABCD-EFGH-23',
      );
      expect(c.isApproval, isTrue);
      expect(c.toJson().containsKey('inviteCode'), isFalse);
      expect(c.toJson()['joinMode'], 'approval');
      final back = CommunityModel.fromJson(c.toJson(), id: 'c1');
      expect(back.joinMode, 'approval');
      expect(back.inviteCode, '');
    });

    test('generated codes are grouped, unambiguous, normalizable', () {
      final code = generateInviteCode(Random(7));
      expect(code, matches(RegExp(r'^[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{2}$')));
      expect(code.contains(RegExp(r'[01IOL]')), isFalse);
      expect(normalizeInviteCode(code.toLowerCase().replaceAll('-', ' ')),
          code);
      expect(normalizeInviteCode(''), '');
      expect(normalizeInviteCode('bike-demo-26'), 'BIKE-DEMO-26');
    });

    test('leader requires membership', () {
      final c = CommunityModel(
        id: 'c1',
        name: 'N',
        areaLabel: 'Eindhoven',
        ownerId: 'owner',
        moderatorIds: const ['ex-mod'],
        memberIds: const ['owner'],
        createdAt: DateTime.utc(2026, 12, 26),
      );
      expect(c.isLeader('owner'), isTrue);
      expect(c.isLeader('ex-mod'), isFalse);
    });
  });

  group('community message pin', () {
    test('pinned round-trips and stays out of plain messages', () {
      final pinned = MessageModel(
        id: 'm1',
        applicationId: 'c1',
        senderId: 'owner',
        text: 'Announcement',
        pinned: true,
      );
      expect(pinned.toJson()['pinned'], isTrue);
      expect(MessageModel.fromJson(pinned.toJson(), id: 'm1').pinned, isTrue);
      final plain = MessageModel(
          id: 'm2', applicationId: 'c1', senderId: 'a', text: 'hi');
      expect(plain.toJson().containsKey('pinned'), isFalse);
      expect(plain.copyWith(pinned: true).pinned, isTrue);
    });
  });

  group('demo mirror', () {
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await DemoStore.instance.init();
    });

    test('seed: approval community, invite codes, gated listings', () {
      final store = DemoStore.instance;
      final bikes = store.communityById('demo-community-bikes')!;
      expect(bikes.isApproval, isTrue);
      expect(bikes.inviteCode, isNotEmpty);
      expect(bikes.isMember(DemoStore.demoUid), isFalse);
      final strijpListings = store.requests
          .where((r) => r.communityId == 'demo-community-strijp');
      expect(strijpListings.every((r) => r.isCommunityOnly), isTrue);
      expect(store.communityMessagesOf('demo-community-strijp')
          .any((m) => m.pinned), isTrue);
      expect(store.joinRequestsOf('demo-community-strijp')
          .any((r) => r.isPending), isTrue);
    });

    test('demo feed hides community-only listings of non-members',
        () async {
      final store = DemoStore.instance;
      final gated = store.addRequest(
        ownerId: 'seed-demo-2',
        ownerName: 'Emre K.',
        title: 'Bikes-only help',
        description: 'members only',
        offerCategory: 'vehicle',
        validDays: 7,
        communityId: 'demo-community-bikes',
        communityName: 'Eindhoven Bike Helpers',
      );
      expect(gated.isCommunityOnly, isTrue);
      final feed = await DemoRequestRepository().watchRequests().first;
      expect(feed.any((r) => r.id == gated.id), isFalse);
      // Public tagged listing of the same community stays visible.
      expect(feed.any((r) => r.id == 'demo-2'), isTrue);
      store.deleteRequest(gated.id);
    });

    test('approval flow: request, reject, retry, approve', () {
      final store = DemoStore.instance;
      final joined = store.requestJoinCommunity(
        communityId: 'demo-community-bikes',
        uid: DemoStore.demoUid,
        name: 'Demo',
      );
      expect(joined, isFalse);
      expect(
          store
              .joinRequestsOf('demo-community-bikes')
              .singleWhere((r) => r.uid == DemoStore.demoUid)
              .isPending,
          isTrue);
      store.rejectJoinRequest('demo-community-bikes', DemoStore.demoUid,
          actorId: 'seed-demo-2');
      expect(
          store
              .joinRequestsOf('demo-community-bikes')
              .singleWhere((r) => r.uid == DemoStore.demoUid)
              .isRejected,
          isTrue);
      // Retry after rejection creates a fresh pending request.
      expect(
          store.requestJoinCommunity(
            communityId: 'demo-community-bikes',
            uid: DemoStore.demoUid,
            name: 'Demo',
          ),
          isFalse);
      store.approveJoinRequest('demo-community-bikes', DemoStore.demoUid,
          actorId: 'seed-demo-2');
      expect(
          store
              .communityById('demo-community-bikes')!
              .isMember(DemoStore.demoUid),
          isTrue);
      expect(
          store
              .joinRequestsOf('demo-community-bikes')
              .any((r) => r.uid == DemoStore.demoUid),
          isFalse);
      store.leaveCommunity('demo-community-bikes', DemoStore.demoUid);
    });

    test('invite code bypasses approval; wrong code throws', () {
      final store = DemoStore.instance;
      expect(
        () => store.requestJoinCommunity(
          communityId: 'demo-community-bikes',
          uid: DemoStore.demoUid,
          name: 'Demo',
          inviteCode: 'WRONG-CODE-99',
        ),
        throwsStateError,
      );
      final code = store.inviteCodeOf('demo-community-bikes');
      expect(
          store.requestJoinCommunity(
            communityId: 'demo-community-bikes',
            uid: DemoStore.demoUid,
            name: 'Demo',
            inviteCode: code.toLowerCase(),
          ),
          isTrue);
      store.leaveCommunity('demo-community-bikes', DemoStore.demoUid);
      // Regeneration invalidates the old code.
      final fresh = store.regenerateInviteCode('demo-community-bikes');
      expect(fresh, isNot(code));
      expect(
        () => store.requestJoinCommunity(
          communityId: 'demo-community-bikes',
          uid: DemoStore.demoUid,
          name: 'Demo',
          inviteCode: code,
        ),
        throwsStateError,
      );
      store.setInviteCode('demo-community-bikes', code);
    });

    test('direct join into approval community is a no-op in demo', () {
      final store = DemoStore.instance;
      store.joinCommunity('demo-community-bikes', DemoStore.demoUid);
      expect(
          store
              .communityById('demo-community-bikes')!
              .isMember(DemoStore.demoUid),
          isFalse);
    });

    test('community chat: send, pin, delete', () {
      final store = DemoStore.instance;
      final msg = store.addCommunityMessage('demo-community-strijp',
          senderId: DemoStore.demoUid,
          senderName: 'Demo',
          text: 'Hello neighbours');
      store.setCommunityMessagePinned(
          'demo-community-strijp', msg.id, true);
      expect(
          store
              .communityMessagesOf('demo-community-strijp')
              .singleWhere((m) => m.id == msg.id)
              .pinned,
          isTrue);
      store.deleteCommunityMessage('demo-community-strijp', msg.id);
      expect(
          store
              .communityMessagesOf('demo-community-strijp')
              .any((m) => m.id == msg.id),
          isFalse);
    });

    test('non-member cannot apply to community-only listing in demo', () {
      final store = DemoStore.instance;
      final gated = store.requests
          .firstWhere((r) => r.id == 'demo-1'); // Strijp, demo is member
      expect(gated.isCommunityOnly, isTrue);
      expect(
          store.applyToRequest(
              requestId: gated.id,
              ownerId: gated.ownerId,
              applicantId: 'outsider'),
          isFalse);
    });

    test('removing a member detaches their listings + notifies owner',
        () {
      final store = DemoStore.instance;
      // Demo user joins Bike Helpers (not the owner there, so
      // removal is possible) and posts both listing kinds.
      store.joinCommunity('demo-community-bikes', DemoStore.demoUid);
      final pub = store.addRequest(
        ownerId: DemoStore.demoUid,
        ownerName: 'Demo',
        title: 'Public tagged',
        description: 'stays in general feed',
        offerCategory: 'food',
        validDays: 7,
        communityId: 'demo-community-bikes',
        communityName: 'Eindhoven Bike Helpers',
        visibility: 'public',
      );
      final gated = store.addRequest(
        ownerId: DemoStore.demoUid,
        ownerName: 'Demo',
        title: 'Members only',
        description: 'closed on removal',
        offerCategory: 'food',
        validDays: 7,
        communityId: 'demo-community-bikes',
        communityName: 'Eindhoven Bike Helpers',
      );
      expect(gated.isCommunityOnly, isTrue);
      store.removeCommunityMember('demo-community-bikes', DemoStore.demoUid,
          actorId: 'owner-x', actorName: 'Owner');
      final pubAfter = store.requests.firstWhere((r) => r.id == pub.id);
      expect(pubAfter.communityId, '');
      expect(pubAfter.status, 'open');
      final gatedAfter = store.requests.firstWhere((r) => r.id == gated.id);
      expect(gatedAfter.communityId, '');
      expect(gatedAfter.status, 'closed');
      expect(
          store.notifications
              .any((n) => n.type == 'community_listing_removed'),
          isTrue);
      // Community feed no longer contains either listing.
      expect(
          store.requests.any((r) =>
              r.communityId == 'demo-community-bikes' &&
              r.ownerId == DemoStore.demoUid),
          isFalse);
    });
  });

  group('community invite link + metrics', () {
    test('invite url carries community and code', () {
      final url = communityInviteUrl('abc123', 'ABCD-EFGH-JK');
      expect(url, contains('community=abc123'));
      expect(url, contains('code=ABCD-EFGH-JK'));
      expect(communityInviteUrl('abc123'), isNot(contains('code=')));
    });

    test('deep link parses community + code (query and hash)', () {
      final uri = Uri.parse(
          'https://paylas-yardimlasma.web.app/?community=c1&code=ABCD-EFGH-JK');
      expect(DeepLink.parseCommunityId(uri), 'c1');
      expect(DeepLink.parseCommunityCode(uri), 'ABCD-EFGH-JK');
      final hash = Uri.parse(
          'https://paylas-yardimlasma.web.app/#/?community=c2');
      expect(DeepLink.parseCommunityId(hash), 'c2');
      expect(DeepLink.parseCommunityCode(hash), '');
      expect(
          DeepLink.parseCommunityId(
              Uri.parse('https://paylas-yardimlasma.web.app/')),
          isNull);
      final elver = Uri.parse(
          'https://elver.web.app/?community=c3&code=ABCD-EFGH-JK');
      expect(DeepLink.parseCommunityId(elver), 'c3');
      expect(DeepLink.parseCommunityCode(elver), 'ABCD-EFGH-JK');
      expect(communityInviteUrl('c3'), startsWith('https://elver.web.app/'));
    });

    test('community metrics count members/listings/completed/response',
        () {
      final listing = _listing(visibility: 'community', communityId: 'c1');
      final metrics = computeCommunityMetrics(
        communities: [(id: 'c1', name: 'Neighbours', members: 12)],
        listings: [listing],
        applications: [
          ApplicationModel(
              id: 'a1',
              requestId: listing.id,
              ownerId: 'owner', applicantId: 'u1',
              status: 'completed'),
          ApplicationModel(
              id: 'a2',
              requestId: listing.id,
              ownerId: 'owner', applicantId: 'u2',
              status: 'pending'),
          ApplicationModel(
              id: 'a3',
              requestId: 'other-listing',
              ownerId: 'owner', applicantId: 'u3',
              status: 'completed'),
        ],
      );
      expect(metrics, hasLength(1));
      expect(metrics.single.members, 12);
      expect(metrics.single.listings, 1);
      expect(metrics.single.communityOnlyListings, 1);
      expect(metrics.single.completedHelps, 1);
      expect(metrics.single.responseRate, 0.5);
    });
  });

  group('member removal detaches listings', () {
    test('public listing: tag removed, stays open', () {
      final detached = detachListingFromCommunity(
          _listing(visibility: 'public', communityId: 'c1'));
      expect(detached.communityId, '');
      expect(detached.communityName, '');
      expect(detached.visibility, 'public');
      expect(detached.status, 'open');
    });

    test('community-only listing: tag removed and closed', () {
      final detached = detachListingFromCommunity(
          _listing(visibility: 'community', communityId: 'c1'));
      expect(detached.communityId, '');
      expect(detached.visibility, 'public');
      expect(detached.status, 'closed');
    });
  });
}
