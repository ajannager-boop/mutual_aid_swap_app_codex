import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/connections_logic.dart';
import 'package:mutual_aid_swap_app/core/application_flow.dart';
import 'package:mutual_aid_swap_app/core/demo/demo_store.dart';
import 'package:mutual_aid_swap_app/core/models/application_model.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';
import 'package:mutual_aid_swap_app/core/owner_actions.dart';
import 'package:mutual_aid_swap_app/core/repositories/demo_repositories.dart';
import 'package:mutual_aid_swap_app/core/repositories/notification_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Apps extends DemoApplicationRepository {
  int batches = 0, failAt = 0, reads = 0;
  @override
  Stream<List<ApplicationModel>> watchForListing(
      String ownerId, String listingId) {
    reads++;
    return super.watchForListing(ownerId, listingId);
  }

  @override
  Future<List<ApplicationModel>> updateInterests(RequestModel listing,
      List<ApplicationModel> rows, InterestUpdate update) {
    expect(rows.length, lessThanOrEqualTo(8));
    if (++batches == failAt) throw StateError('offline');
    return super.updateInterests(listing, rows, update);
  }
}

class _Notices extends DemoNotificationRepository {
  final ids = <String>[];
  final attempts = <String>[];
  final keys = <String?>[];
  String? failRecipient;
  @override
  Future<void> notify(
      {required String recipientId,
      required String type,
      required String actorId,
      String actorName = '',
      String listingId = '',
      String listingTitle = '',
      String applicationId = '',
      int stars = 0,
      String? dedupeKey}) async {
    if (type == 'event_cancelled') {
      attempts.add(recipientId);
      keys.add(dedupeKey);
      if (recipientId == failRecipient) throw StateError('offline');
    }
    ids.add(applicationId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = DemoStore.instance;
  late _Apps apps;
  late _Notices notices;
  late OwnerActions actions;
  late RequestModel listing;
  ApplicationModel row(int index, String status) => ApplicationModel(
      id: 'row-$index',
      ownerId: DemoStore.demoUid,
      requestId: 'big',
      applicantId: 'guest-$index',
      status: status);
  void seed(int total, {int capacity = 1}) {
    listing = RequestModel(
        id: 'big',
        ownerId: DemoStore.demoUid,
        title: 'Bikes',
        description: '',
        offerCategory: 'vehicle',
        capacity: capacity,
        expiresAt: DateTime.now().add(const Duration(days: 2)));
    store.requests.add(listing);
    store.applications.addAll([
      for (var i = 0; i < total; i++) row(i, i.isEven ? 'pending' : 'chatting')
    ]);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await store.init();
    store.demoMode = true;
    store.requests.clear();
    store.applications.clear();
    apps = _Apps();
    notices = _Notices();
    actions = OwnerActions(apps, DemoRequestRepository(), notices);
  });

  test('interrupted cancellation retries only missed people and pending rows',
      () async {
    seed(15, capacity: 6);
    listing = listing.copyWith(
        groupActivity: true, participants: [DemoStore.demoUid, 'guest-21']);
    store.requests[0] =
        listing.copyWith(participants: [DemoStore.demoUid, 'guest-21', 'last']);
    store.applications.addAll([row(21, 'active'), row(22, 'active')]);
    apps.failAt = 2;
    notices.failRecipient = 'guest-21';
    final first = await actions.cancelEvent(listing);
    expect(first.incomplete, isTrue);
    expect(first.changed, 8);
    expect(first.missedParticipants, {'guest-21'});
    expect(notices.attempts, unorderedEquals(['guest-21', 'guest-22', 'last']));
    final cancelled = store.requests.single;
    expect(
        RequestModel.fromJson(cancelled.toJson(), id: listing.id).isCancelled,
        isTrue);
    expect(connectionBucket('active', listing: cancelled), 'finished');
    expect(
        connectionBucket('active', listing: listing.copyWith(status: 'closed')),
        'active');
    expect(
        connectionBucket('active',
            listing: listing.copyWith(status: 'expired')),
        'finished');
    notices.failRecipient = null;
    final second = await actions.retry(listing, InterestUpdate.close, first);
    expect(second.changed, 7);
    expect(second.needsRetry, isFalse);
    expect(notices.attempts.last, 'guest-21');
    expect(notices.attempts, hasLength(4));
    expect(notices.keys.toSet(), hasLength(1));
    expect(store.applications.last.status, 'active');
    expect(store.requests.single.toJson(), cancelled.toJson());
    await expectLater(actions.cancelEvent(listing), throwsStateError);
    expect(notices.attempts, hasLength(4));
  });

  test(
      'a notice-only retry never repeats status updates or application queries',
      () async {
    seed(1, capacity: 2);
    store.requests[0] =
        listing.copyWith(groupActivity: true, participants: ['guest']);
    notices.failRecipient = 'guest';
    final first = await actions.cancelEvent(store.requests.single);
    expect(first.incomplete, isFalse);
    expect(first.needsRetry, isTrue);
    final reads = apps.reads;
    notices.failRecipient = null;
    final result = await actions.retry(listing, InterestUpdate.close, first);
    expect(result.needsRetry, isFalse);
    expect(apps.reads, reads);
    expect(apps.batches, 1);
  });

  test('repeated end checks skip reads only after successful reconciliation',
      () async {
    seed(9);
    final expired = listing.copyWith(status: 'expired');
    store.requests[0] = expired;
    final now = DateTime.utc(2027, 1, 1);
    Future<InterestResult> run({bool pending = false, int days = 0}) =>
        actions.resumeEnd(expired,
            now: now.add(Duration(days: days)), pendingVisible: pending);
    apps.failAt = 1;
    expect((await run()).incomplete, isTrue);
    expect((await run()).changed, 9);
    expect(apps.reads, 2);
    await run();
    expect(apps.reads, 2);
    store.applications.add(row(12, 'pending'));
    expect((await run(pending: true)).changed, 1);
    await run(days: 1);
    expect(apps.reads, 4);
  });

  test('expiry closes all pending pages once and keeps selected people',
      () async {
    seed(110);
    store.requests[0] = listing.copyWith(status: 'expired');
    store.applications.addAll([row(111, 'active'), row(112, 'waitlisted')]);
    final result = await actions.reconcile(listing, InterestUpdate.close);
    expect(result.changed, 111);
    expect(store.applications[110].status, 'active');
    expect((await actions.reconcile(listing, InterestUpdate.close)).changed, 0);
    expect(notices.ids.toSet(), hasLength(111));
  });

  test('a renewal reads the latest edits and runs once across tabs', () async {
    seed(0);
    final now = DateTime.now();
    final source = listing.copyWith(
        repeatWeekly: true,
        repeatDays: 7,
        expiresAt: now.subtract(const Duration(days: 1)));
    store.requests[0] =
        source.copyWith(title: 'New title', participants: ['new']);
    expect(await actions.listings.renewIfExpired(source, now), isTrue);
    expect(
        await actions.listings
            .renewIfExpired(source, now.add(const Duration(days: 8))),
        isFalse);
    final renewed = store.requests.single;
    expect(renewed.title, 'New title');
    expect(renewed.participants, ['new']);
    expect(renewed.expiresAt, now.add(const Duration(days: 7)));
    for (final stopped in [
      source.copyWith(status: 'closed'),
      source.copyWith(repeatWeekly: false)
    ]) {
      store.requests[0] = stopped;
      expect(await actions.listings.renewIfExpired(source, now), isFalse);
      expect(store.requests.single, same(stopped));
    }
  });

  test(
      'last spot covers older pages and preserves withdrawn and unrelated rows',
      () async {
    seed(110);
    store.applications.addAll([
      row(111, 'withdrawn'),
      row(112, 'waitlisted'),
      ApplicationModel(
          id: 'other',
          applicantId: 'outside',
          requestId: 'other',
          ownerId: DemoStore.demoUid)
    ]);
    final result = await actions.select(
        listing, store.applications.lastWhere((a) => a.status == 'chatting'));
    expect(result.incomplete, isFalse);
    expect(result.changed, 109);
    expect(
        store.applications.where((a) => a.status == 'waitlisted').length, 110);
    expect(store.applications[110].status, 'withdrawn');
    expect(store.applications.last.status, 'pending');
    expect(notices.ids.toSet().length, 110);
    expect(store.requests.single.acceptedCount, 1);
    expect(
        (await actions.reconcile(listing, InterestUpdate.waitlist)).changed, 0);
    expect(notices.ids.length, 110);
  });
  test('close resumes after an interrupted batch without duplicate notices',
      () async {
    seed(19);
    store.applications.addAll(
        [row(20, 'waitlisted'), row(21, 'active'), row(22, 'completed')]);
    apps.failAt = 2;
    final result = await actions.close(listing);
    expect(result.incomplete, isTrue);
    expect(result.changed, 8);
    expect(store.requests.single.status, 'closed');
    final retry = await actions.reconcile(listing, InterestUpdate.close);
    expect(retry.changed, 12);
    expect(retry.incomplete, isFalse);
    expect(notices.ids.length, 20);
    expect(notices.ids.toSet().length, 20);
    expect(store.applications[20].status, 'active');
    expect(store.applications[21].status, 'completed');
  });
  test('a retry cannot change a newly republished listing', () async {
    seed(4);
    store.requests[0] = listing.copyWith(
        status: 'closed',
        createdAt: listing.createdAt.add(const Duration(days: 1)));
    final result = await actions.reconcile(listing, InterestUpdate.close);
    expect(result.incomplete, isTrue);
    expect(apps.batches, 0);
    expect(notices.ids, isEmpty);
  });
  test('rechecks live applications after a withdrawal before the write',
      () async {
    seed(2);
    final old = List.of(store.applications);
    store.setRequestStatus('big', 'closed');
    store.setApplicationStatus(old.first.id, 'withdrawn');
    final changed =
        await apps.updateInterests(listing, old, InterestUpdate.close);
    expect(changed.single.id, old.last.id);
    expect(store.applications.first.status, 'withdrawn');
  });
  for (final capacity in [0, 2]) {
    test('open capacity $capacity skips the full-list query', () async {
      seed(12, capacity: capacity);
      final result = await actions.select(listing, store.applications.first);
      expect(result.changed, 0);
      expect(apps.reads, 0);
      expect(store.applications.last.status, 'chatting');
    });
  }
}
