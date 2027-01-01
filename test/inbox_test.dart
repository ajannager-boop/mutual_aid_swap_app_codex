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
