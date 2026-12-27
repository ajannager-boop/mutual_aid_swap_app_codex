import '../model_parse.dart';

/// In-app notification.
///
/// New notifications are typed events with parameters, rendered in the
/// reader's language. [title]/[body] remain only as a legacy fallback
/// for notifications stored by older app versions.
class AppNotification {
  final String id;
  final String type; // '' = legacy free-text notification
  final String actorId;
  final String actorName;
  final String listingId;
  final String listingTitle;
  final String applicationId;
  final int stars;
  // Admin-warning payload (type admin_warning only): preset reason
  // code + the moderator's optional note, rendered localized.
  final String warningReason;
  final String warningNote;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;

  AppNotification({
    required this.id,
    this.type = '',
    this.actorId = '',
    this.actorName = '',
    this.listingId = '',
    this.listingTitle = '',
    this.applicationId = '',
    this.stars = 0,
    this.warningReason = '',
    this.warningNote = '',
    this.title = '',
    this.body = '',
    DateTime? createdAt,
    this.read = false,
  }) : createdAt = createdAt ?? DateTime.now();

  AppNotification copyWith({bool? read, String? actorName}) => AppNotification(
        id: id,
        type: type,
        actorId: actorId,
        actorName: actorName ?? this.actorName,
        listingId: listingId,
        listingTitle: listingTitle,
        applicationId: applicationId,
        stars: stars,
        warningReason: warningReason,
        warningNote: warningNote,
        title: title,
        body: body,
        createdAt: createdAt,
        read: read ?? this.read,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'actorId': actorId,
        'actorName': actorName,
        'listingId': listingId,
        'listingTitle': listingTitle,
        'applicationId': applicationId,
        'stars': stars,
        'warningReason': warningReason,
        'warningNote': warningNote,
        'title': title,
        'body': body,
        'createdAt': createdAt.toIso8601String(),
        'read': read,
      };

  factory AppNotification.fromJson(Map<String, dynamic> json, {String? id}) {
    return AppNotification(
      id: id ?? parseString(json['id']),
      type: parseString(json['type']),
      actorId: parseString(json['actorId']),
      actorName: parseString(json['actorName']),
      listingId: parseString(json['listingId']),
      listingTitle: parseString(json['listingTitle']),
      applicationId: parseString(json['applicationId']),
      stars: parseInt(json['stars']).clamp(0, 5),
      warningReason: parseString(json['warningReason']),
      warningNote: parseString(json['warningNote']),
      title: parseString(json['title']),
      body: parseString(json['body']),
      createdAt: parseDate(json['createdAt']),
      read: parseBool(json['read']),
    );
  }
}

/// Notification event types stored in Firestore / demo storage.
abstract final class NotificationType {
  static const applicationReceived = 'application_received';
  static const applicationAccepted = 'application_accepted';
  static const applicationRejected = 'application_rejected';
  static const messageReceived = 'message_received';
  static const helpCompleted = 'help_completed';
  static const listingExpired = 'listing_expired';
  static const groupMessage = 'group_message';
  static const eventCancelled = 'event_cancelled';
  static const participantRemoved = 'participant_removed';
  static const eventCompleted = 'event_completed';
  static const chatStarted = 'chat_started';
  static const notSelected = 'not_selected';
  static const spotOpened = 'spot_opened';
  static const listingClosed = 'listing_closed';
  static const applicantWithdrawn = 'applicant_withdrawn';
  static const listingRepublished = 'listing_republished';
  static const eventNoShow = 'event_no_show';
  static const savedSearchMatch = 'saved_search_match';
  static const adminWarning = 'admin_warning';
  // Community join flow. listingId carries the community id and
  // listingTitle the community name for these three types.
  static const communityJoinRequest = 'community_join_request';
  static const communityJoinApproved = 'community_join_approved';
  static const communityJoinRejected = 'community_join_rejected';
  // Member removed: their listings left the community (public
  // ones untagged, community-only ones closed). listingId
  // carries the community id, listingTitle the community name.
  static const communityListingRemoved = 'community_listing_removed';
  // Owner deleted their account: ownership passed to the
  // longest-standing moderator/member. The successor gets
  // communityOwnershipTransferred ("you are the owner now"),
  // other members get communityOwnerChanged. listingId carries
  // the community id, listingTitle the community name.
  static const communityOwnershipTransferred =
      'community_ownership_transferred';
  static const communityOwnerChanged = 'community_owner_changed';
  // Completed-chat archive reopen flow.
  static const chatReopenRequest = 'chat_reopen_request';
  static const chatReopenAccepted = 'chat_reopen_accepted';
  static const chatReopenDeclined = 'chat_reopen_declined';
}
