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
      (app.applicantId != uid && app.ownerId != uid) ||
      blocked(app.applicantId) ||
      (app.status == ApplicationStatus.completed &&
          app.chatReopenState != ChatReopenState.open &&
          app.archiveHiddenFor.contains(uid))) {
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
