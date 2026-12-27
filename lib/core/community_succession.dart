import 'models/community_model.dart';

/// Community ownership succession when the owner deletes their
/// account (known-risk fix 2026-12-27).
///
/// Chosen policy: transfer, not archive. A community is other
/// people's neighbourhood group too — archiving it because the
/// founder left would destroy their chat, announcements, invite
/// link and pending join requests. The successor is the
/// longest-standing moderator, else the longest-standing member.
/// "Longest-standing" is memberIds order: the owner is seeded
/// first and every join appends (arrayUnion), so list order is
/// join order. A moderator who is not a member (stale entry after
/// leaving/removal) never succeeds, mirroring the rules.
///
/// With no successor (owner was the only member) the community is
/// deleted instead: tagged listings are detached first (public
/// untagged, community-only closed), subcollections removed, so
/// nothing points at a dead community or an erased owner.
String? communitySuccessor(CommunityModel community) {
  final members = community.memberIds
      .where((id) => id.isNotEmpty && id != community.ownerId)
      .toList();
  if (members.isEmpty) return null;
  for (final id in members) {
    if (community.moderatorIds.contains(id)) return id;
  }
  return members.first;
}

/// The community after [successorId] takes over: old owner out of
/// members and moderators, successor no longer listed as a
/// moderator (they are the owner now), everyone else untouched.
/// Invite code, join mode, announcements, chat and pending join
/// requests deliberately survive the handover.
CommunityModel transferCommunityOwnership(
  CommunityModel community, {
  required String successorId,
  required String successorName,
}) {
  final members = community.memberIds
      .where((id) => id != community.ownerId)
      .toList();
  if (!members.contains(successorId)) members.add(successorId);
  return community.copyWith(
    ownerId: successorId,
    ownerName: successorName,
    memberIds: members,
    moderatorIds: community.moderatorIds
        .where((id) => id != community.ownerId && id != successorId)
        .toList(),
  );
}

/// Members (excluding the departing owner and the successor, who
/// gets their own notice) told that ownership changed. Bounded so
/// deleting an account that owns a huge community cannot fan out
/// thousands of notification writes; the successor is always
/// notified separately, and the community screen shows the new
/// owner to everyone else on next open.
const int kOwnershipNoticeMemberCap = 200;

List<String> ownershipNoticeRecipients(
  CommunityModel community, {
  required String successorId,
}) {
  return community.memberIds
      .where((id) =>
          id.isNotEmpty &&
          id != community.ownerId &&
          id != successorId)
      .take(kOwnershipNoticeMemberCap)
      .toList();
}
