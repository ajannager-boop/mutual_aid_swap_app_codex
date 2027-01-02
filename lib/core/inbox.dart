import 'models/application_model.dart';
import 'models/notification_model.dart';
import 'models/request_model.dart';
import 'status.dart';

enum InboxTarget {
  community,
  manage,
  chat,
  group,
  archive,
  waiting,
  finished,
  listing,
  none
}

const inboxChats = {
  NotificationType.messageReceived,
  NotificationType.groupMessage,
  NotificationType.chatStarted,
  NotificationType.chatReopenRequest,
  NotificationType.chatReopenAccepted,
  NotificationType.chatReopenDeclined,
};

const inboxApplications = {
  NotificationType.applicationReceived,
  NotificationType.applicationAccepted,
  NotificationType.applicationRejected,
  NotificationType.applicantWithdrawn,
  NotificationType.spotOpened,
  NotificationType.notSelected,
  NotificationType.participantRemoved,
  NotificationType.eventNoShow,
};

InboxTarget inboxTarget(AppNotification n) => switch (n.type) {
      NotificationType.communityJoinRequest ||
      NotificationType.communityJoinApproved ||
      NotificationType.communityJoinRejected ||
      NotificationType.communityListingRemoved ||
      NotificationType.communityOwnershipTransferred ||
      NotificationType.communityOwnerChanged =>
        n.listingId.isEmpty ? InboxTarget.none : InboxTarget.community,
      NotificationType.applicationReceived ||
      NotificationType.applicantWithdrawn ||
      NotificationType.listingExpired ||
      NotificationType.listingRepublished =>
        InboxTarget.manage,
      NotificationType.chatReopenRequest ||
      NotificationType.chatReopenAccepted ||
      NotificationType.chatReopenDeclined ||
      NotificationType.helpCompleted ||
      NotificationType.eventCompleted =>
        InboxTarget.archive,
      NotificationType.messageReceived ||
      NotificationType.applicationAccepted ||
      NotificationType.chatStarted =>
        InboxTarget.chat,
      NotificationType.groupMessage => InboxTarget.group,
      NotificationType.notSelected ||
      NotificationType.spotOpened =>
        InboxTarget.waiting,
      NotificationType.applicationRejected ||
      NotificationType.eventCancelled ||
      NotificationType.participantRemoved ||
      NotificationType.eventNoShow ||
      NotificationType.listingClosed =>
        InboxTarget.finished,
      NotificationType.adminWarning => InboxTarget.none,
      _ => n.listingId.isEmpty ? InboxTarget.none : InboxTarget.listing,
    };

/// Older production notifications omit the id. The applicant, not
/// necessarily the actor, is the suffix of the deterministic document id.
String? notificationApplicationId(
    AppNotification n, String ownerId, String uid) {
  if (n.applicationId.isNotEmpty) return n.applicationId;
  final applicant = ownerId == uid ? n.actorId : uid;
  if (uid.isEmpty ||
      applicant.isEmpty ||
      applicant == ownerId ||
      n.listingId.isEmpty) {
    return null;
  }
  return '${n.listingId}_$applicant';
}

bool visibleApplication(
        ApplicationModel a, String uid, bool Function(String) blocked) =>
    uid.isNotEmpty &&
    (a.applicantId == uid || a.ownerId == uid) &&
    !blocked(a.applicantId) &&
    !blocked(a.ownerId) &&
    !(a.status == ApplicationStatus.completed &&
        a.chatReopenState != ChatReopenState.open &&
        a.archiveHiddenFor.contains(uid));

InboxTarget connectionTarget(RequestModel listing, ApplicationModel app,
    String uid, bool Function(String) blocked) {
  if (!visibleApplication(app, uid, blocked) ||
      app.requestId != listing.id ||
      app.ownerId != listing.ownerId) {
    return InboxTarget.none;
  }
  if (app.status == ApplicationStatus.chatting ||
      app.status == ApplicationStatus.waitlisted) {
    return InboxTarget.chat;
  }
  if (app.status != ApplicationStatus.active &&
      app.status != ApplicationStatus.completed) {
    return InboxTarget.none;
  }
  if (!listing.isGroup) return InboxTarget.chat;
  return listing.ownerId == uid || listing.participants.contains(uid)
      ? InboxTarget.group
      : InboxTarget.none;
}

/// A notification describes a past event. Current membership determines
/// whether its conversation can still be opened.
InboxTarget threadTarget(AppNotification n, RequestModel listing,
    ApplicationModel? app, String uid, bool Function(String) blocked) {
  if (uid.isEmpty || listing.id != n.listingId || blocked(listing.ownerId)) {
    return InboxTarget.none;
  }
  final groupEvent = n.type == NotificationType.groupMessage ||
      n.type == NotificationType.eventCompleted;
  if (groupEvent) {
    return listing.isGroup &&
            (listing.ownerId == uid || listing.participants.contains(uid))
        ? InboxTarget.group
        : InboxTarget.none;
  }
  if (app == null ||
      app.requestId != listing.id ||
      app.ownerId != listing.ownerId ||
      (n.applicationId.isNotEmpty && n.applicationId != app.id) ||
      !visibleApplication(app, uid, blocked)) {
    return InboxTarget.none;
  }
  if (listing.isGroup && n.type == NotificationType.applicationAccepted) {
    return app.status == ApplicationStatus.active &&
            (listing.ownerId == uid || listing.participants.contains(uid))
        ? InboxTarget.group
        : InboxTarget.none;
  }
  if ((n.type == NotificationType.chatReopenRequest ||
          n.type == NotificationType.chatReopenAccepted ||
          n.type == NotificationType.chatReopenDeclined) &&
      app.status != ApplicationStatus.completed) {
    return InboxTarget.none;
  }
  return switch (app.status) {
    ApplicationStatus.chatting ||
    ApplicationStatus.active ||
    ApplicationStatus.completed ||
    ApplicationStatus.waitlisted =>
      InboxTarget.chat,
    _ => InboxTarget.none,
  };
}
