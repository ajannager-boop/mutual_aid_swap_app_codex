import 'dart:async';
import 'package:mutual_aid_swap_app/core/focused_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mutual_aid_swap_app/core/inbox.dart';
import 'package:mutual_aid_swap_app/core/status.dart';
import 'package:mutual_aid_swap_app/core/models/application_model.dart';
import 'package:mutual_aid_swap_app/core/models/notification_model.dart';
import 'package:mutual_aid_swap_app/core/models/request_model.dart';

void main() {
  AppNotification event(String type) => AppNotification(
      id: 'n', type: type, listingId: 'listing', applicationId: 'app');
  final listing = RequestModel(
      id: 'listing',
      ownerId: 'owner',
      title: 'Bike',
      offerCategory: 'other',
      description: 'Repair',
      expiresAt: DateTime(2030),
      capacity: 3,
      participants: ['owner', 'me']);
  final active = ApplicationModel(
      id: 'app',
      requestId: 'listing',
      ownerId: 'owner',
      applicantId: 'me',
      status: ApplicationStatus.active);
  InboxTarget route(String type, ApplicationModel? app,
          {String uid = 'me', String blocked = ''}) =>
      threadTarget(event(type), listing, app, uid, (id) => id == blocked);
  test('Legacy links derive the applicant for either side, retaining exact ids',
      () {
    final incoming = AppNotification(
        id: 'n',
        type: NotificationType.applicationReceived,
        listingId: 'listing',
        actorId: 'me');
    expect(notificationApplicationId(incoming, 'owner', 'owner'), 'listing_me');
    expect(notificationApplicationId(incoming, 'owner', 'me'), 'listing_me');
    expect(notificationApplicationId(incoming, 'me', 'me'), isNull);
    expect(
        notificationApplicationId(
            event(NotificationType.chatStarted), 'owner', 'me'),
        'app');
  });

  test('Connection routes follow current membership, chat, archive and blocks',
      () {
    InboxTarget target(ApplicationModel a,
            {RequestModel? row, String blocked = ''}) =>
        connectionTarget(row ?? listing, a, 'me', (u) => u == blocked);
    expect(target(active), InboxTarget.group);
    expect(target(active, row: listing.copyWith(participants: [])),
        InboxTarget.none);
    expect(target(active, blocked: 'owner'), InboxTarget.none);
    expect(target(active, row: listing.copyWith(ownerId: 'other')),
        InboxTarget.none);
    expect(target(active.copyWith(status: ApplicationStatus.chatting)),
        InboxTarget.chat);
    expect(target(active.copyWith(status: ApplicationStatus.withdrawn)),
        InboxTarget.none);
    expect(
        target(active.copyWith(
            status: ApplicationStatus.completed, archiveHiddenFor: ['me'])),
        InboxTarget.none);
  });

  test('Focused record updates independently and revoked rows stay hidden',
      () async {
    final pages = StreamController<List<ApplicationModel>>();
    final doc = StreamController<ApplicationModel?>();
    final rows = <List<ApplicationModel>>[];
    final sub = focusedPages<ApplicationModel>(
        pages: pages.stream,
        document: doc.stream,
        id: 'app',
        idOf: (a) => a.id).listen(rows.add);
    Future<void> tick() => Future<void>.delayed(Duration.zero);
    pages.add([]);
    await tick();
    expect(rows, isEmpty);
    doc.add(active);
    await tick();
    expect(rows.last.single, active);
    pages.add([active.copyWith(status: 'pending')]);
    await tick();
    expect(rows.last.single.status, 'active');
    doc.add(active.copyWith(status: 'completed'));
    await tick();
    expect(rows.last.single.status, 'completed');
    doc.addError(StateError('access changed'));
    await tick();
    expect(rows.last, isEmpty);
    pages.add([active]);
    await tick();
    expect(rows.last, isEmpty);
    await sub.cancel();
    expect(doc.hasListener, isFalse);
    expect(pages.hasListener, isFalse);
    await pages.close();
    await doc.close();
  });
  test('Timeout removes only the target and strict confirmation fails closed',
      () async {
    final doc = StreamController<String?>.broadcast();
    Stream<List<String>> watch(bool strict) => focusedPages<String>(
        pages: Stream.value(['target', 'other']),
        document: doc.stream,
        id: 'target',
        idOf: (s) => s,
        requireConfirmation: strict,
        timeout: Duration.zero);
    expect(await watch(false).first, ['other']);
    await expectLater(watch(true).first, throwsA(isA<TimeoutException>()));
    await doc.close();
  });
  test('Inbox routes cover owner, waiting list and archived conversations', () {
    expect(inboxTarget(event(NotificationType.applicationReceived)),
        InboxTarget.manage);
    expect(
        inboxTarget(event(NotificationType.notSelected)), InboxTarget.waiting);
    expect(inboxTarget(event(NotificationType.chatReopenRequest)),
        InboxTarget.archive);
    expect(inboxTarget(event(NotificationType.adminWarning)), InboxTarget.none);
    expect(inboxTarget(event(NotificationType.participantRemoved)),
        InboxTarget.finished);
  });
  test('Group listing keeps direct messages separate', () {
    expect(route(NotificationType.messageReceived, active), InboxTarget.chat);
    expect(
        route(NotificationType.applicationAccepted, active), InboxTarget.group);
    expect(route(NotificationType.groupMessage, null), InboxTarget.group);
    expect(route(NotificationType.groupMessage, null, uid: 'removed'),
        InboxTarget.none);
    expect(route(NotificationType.groupMessage, null, uid: 'owner'),
        InboxTarget.group);
  });
  test('A historical message cannot grant access', () {
    const type = NotificationType.messageReceived;
    expect(route(type, null), InboxTarget.none);
    expect(route(type, active, blocked: 'owner'), InboxTarget.none);
    expect(route(type, active, uid: 'owner', blocked: 'me'), InboxTarget.none);
    expect(route(type, active, uid: 'other'), InboxTarget.none);
    expect(route(type, active.copyWith(status: ApplicationStatus.withdrawn)),
        InboxTarget.none);
    final other = ApplicationModel(
        id: 'different',
        requestId: 'listing',
        ownerId: 'owner',
        applicantId: 'me',
        status: ApplicationStatus.active);
    expect(route(type, other), InboxTarget.none);
  });
  test(
      'Reopening is specific to completed conversations and respects archive visibility',
      () {
    const type = NotificationType.chatReopenRequest;
    final completed = active.copyWith(status: ApplicationStatus.completed);
    expect(route(type, active), InboxTarget.none);
    expect(route(type, completed), InboxTarget.chat);
    expect(route(type, completed.copyWith(archiveHiddenFor: ['me'])),
        InboxTarget.none);
  });
}
