import 'dart:math';

import '../listing_discovery.dart' show foldForSearch;
import '../model_parse.dart';

/// A neighbourhood community: a named group around an approximate
/// area label (never an exact address). Members post listings into
/// it (listing.communityId) and read owner/moderator announcements.
///
/// Membership lives in [memberIds] on the community document so
/// join/leave is one atomic array update the rules can validate
/// (self-only diff) and "my communities" is a single arrayContains
/// query. The rules cap the list; if a community ever outgrows it,
/// membership moves to a subcollection (see docs/DECISIONS.md).
class CommunityModel {
  final String id;
  final String name;

  /// Approximate area label, e.g. "Strijp, Eindhoven". Display-only;
  /// no coordinates are stored for a community.
  final String areaLabel;
  final String description;
  final String ownerId;
  final String ownerName;
  final List<String> moderatorIds;
  final List<String> memberIds;
  final DateTime createdAt;

  /// 'open' (anyone signed in may join) or 'approval' (owner/
  /// moderator approves join requests; a valid invite code joins
  /// immediately). Fail-closed: legacy documents without the
  /// field (created before join modes existed) and any unknown
  /// value read as approval, never open -- only an explicit
  /// 'open' stored by the owner allows direct joining.
  final String joinMode;

  /// Invite code, owner/moderator eyes only. In Firestore it lives
  /// in communities/{id}/private/invite, never on the community
  /// document itself (that document is readable by every signed-in
  /// user, so a code stored there would leak). [toJson] therefore
  /// excludes it; the demo store persists it separately.
  final String inviteCode;

  const CommunityModel({
    required this.id,
    required this.name,
    this.areaLabel = '',
    this.description = '',
    required this.ownerId,
    this.ownerName = '',
    this.moderatorIds = const [],
    this.memberIds = const [],
    required this.createdAt,
    String joinMode = 'approval',
    this.inviteCode = '',
  }) : joinMode = joinMode == 'open' ? 'open' : 'approval';

  /// The owner is always a member, even on a legacy document
  /// whose memberIds never seeded them (such an owner otherwise
  /// saw their own community as locked and their own listings
  /// hidden). Rules mirror this; the client also backfills
  /// memberIds when the owner opens the community.
  int get memberCount =>
      memberIds.length + (memberIds.contains(ownerId) ? 0 : 1);
  bool isMember(String uid) =>
      uid.isNotEmpty && (uid == ownerId || memberIds.contains(uid));
  bool isOwner(String uid) => uid.isNotEmpty && ownerId == uid;
  bool isModerator(String uid) => uid.isNotEmpty && moderatorIds.contains(uid);

  /// Owner and moderators may post/delete announcements.
  bool canAnnounce(String uid) => isOwner(uid) || isModerator(uid);

  bool get isApproval => joinMode == 'approval';

  /// Owner/moderator who is also a member (a stale moderator entry
  /// after leaving grants nothing, mirroring the rules).
  bool isLeader(String uid) => isMember(uid) && canAnnounce(uid);

  CommunityModel copyWith({
    String? name,
    String? areaLabel,
    String? description,
    String? ownerId,
    String? ownerName,
    List<String>? moderatorIds,
    List<String>? memberIds,
    String? joinMode,
    String? inviteCode,
  }) {
    return CommunityModel(
      id: id,
      name: name ?? this.name,
      areaLabel: areaLabel ?? this.areaLabel,
      description: description ?? this.description,
      ownerId: ownerId ?? this.ownerId,
      ownerName: ownerName ?? this.ownerName,
      moderatorIds: moderatorIds ?? this.moderatorIds,
      memberIds: memberIds ?? this.memberIds,
      createdAt: createdAt,
      joinMode: joinMode ?? this.joinMode,
      inviteCode: inviteCode ?? this.inviteCode,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'areaLabel': areaLabel,
        'description': description,
        'ownerId': ownerId,
        'ownerName': ownerName,
        'moderatorIds': moderatorIds,
        'memberIds': memberIds,
        'createdAt': createdAt.toIso8601String(),
        'joinMode': joinMode,
        // inviteCode deliberately excluded: see field doc.
      };

  factory CommunityModel.fromJson(Map<String, dynamic> json, {String? id}) {
    return CommunityModel(
      id: id ?? parseString(json['id']),
      name: parseString(json['name']),
      areaLabel: parseString(json['areaLabel']),
      description: parseString(json['description']),
      ownerId: parseString(json['ownerId']),
      ownerName: parseString(json['ownerName']),
      moderatorIds: parseStringList(json['moderatorIds']),
      memberIds: parseStringList(json['memberIds']),
      createdAt: parseDate(json['createdAt']),
      joinMode: parseString(json['joinMode'], 'approval'),
      inviteCode: parseString(json['inviteCode']),
    );
  }
}

/// One owner/moderator announcement inside a community
/// (communities/{id}/announcements/{announcementId}).
class CommunityAnnouncement {
  final String id;
  final String communityId;
  final String authorId;
  final String authorName;
  final String title;
  final String body;
  final DateTime createdAt;

  const CommunityAnnouncement({
    required this.id,
    required this.communityId,
    required this.authorId,
    this.authorName = '',
    required this.title,
    required this.body,
    required this.createdAt,
  });

  CommunityAnnouncement copyWith({String? authorName}) => CommunityAnnouncement(
        id: id,
        communityId: communityId,
        authorId: authorId,
        authorName: authorName ?? this.authorName,
        title: title,
        body: body,
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'communityId': communityId,
        'authorId': authorId,
        'authorName': authorName,
        'title': title,
        'body': body,
        'createdAt': createdAt.toIso8601String(),
      };

  factory CommunityAnnouncement.fromJson(Map<String, dynamic> json,
      {String? id, String communityId = ''}) {
    return CommunityAnnouncement(
      id: id ?? parseString(json['id']),
      communityId: communityId.isNotEmpty
          ? communityId
          : parseString(json['communityId']),
      authorId: parseString(json['authorId']),
      authorName: parseString(json['authorName']),
      title: parseString(json['title']),
      body: parseString(json['body']),
      createdAt: parseDate(json['createdAt']),
    );
  }
}

/// Pure helpers shared by UI, demo mirror and tests.

/// Discovery search: name or approximate area, case-insensitive.
bool communityMatchesQuery(CommunityModel c, String query) {
  final q = foldForSearch(query.trim());
  if (q.isEmpty) return true;
  return foldForSearch(c.name).contains(q) ||
      foldForSearch(c.areaLabel).contains(q) ||
      foldForSearch(c.description).contains(q);
}

/// Joined communities first (newest first inside each group), so
/// discovery surfaces "mine" above the rest.
List<CommunityModel> sortCommunitiesForDiscovery(
    List<CommunityModel> communities, String uid) {
  final list = List<CommunityModel>.from(communities);
  list.sort((a, b) {
    final am = a.isMember(uid) ? 0 : 1;
    final bm = b.isMember(uid) ? 0 : 1;
    if (am != bm) return am - bm;
    return b.createdAt.compareTo(a.createdAt);
  });
  return list;
}

/// Community join modes stored in Firestore.
abstract final class CommunityJoinMode {
  static const open = 'open';
  static const approval = 'approval';
}

/// One join request (communities/{id}/joinRequests/{uid}; the
/// document id is the requester's uid, so one live request per
/// person). Status: 'pending' awaits owner/moderator decision,
/// 'rejected' was turned down (requester may delete and retry),
/// 'approved' only exists transiently for invite-code joins and
/// is deleted in the same batch that adds the member.
class CommunityJoinRequest {
  final String uid;
  final String name;
  final String status;
  final DateTime createdAt;

  const CommunityJoinRequest({
    required this.uid,
    this.name = '',
    this.status = 'pending',
    required this.createdAt,
  });

  CommunityJoinRequest copyWith({String? name}) => CommunityJoinRequest(
        uid: uid,
        name: name ?? this.name,
        status: status,
        createdAt: createdAt,
      );

  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected';

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'name': name,
        'status': status,
        'createdAt': createdAt.toIso8601String(),
      };

  factory CommunityJoinRequest.fromJson(Map<String, dynamic> json,
      {String? id}) {
    return CommunityJoinRequest(
      uid: id ?? parseString(json['uid']),
      name: parseString(json['name']),
      // Unknown status fails closed as rejected (requester may
      // retry); only explicit pending/approved can be acted on.
      status: switch (parseString(json['status'], 'pending')) {
        'pending' ||
        'approved' ||
        'rejected' =>
          parseString(json['status'], 'pending'),
        '' => 'pending',
        _ => 'rejected',
      },
      createdAt: parseDate(json['createdAt']),
    );
  }
}

/// Invite codes: 10 characters from an unambiguous alphabet
/// (no 0/O, 1/I/L), grouped for reading aloud. ~50 bits, so
/// guessing through the API is impractical; the owner can
/// regenerate (invalidating the old code) at any time.
String generateInviteCode([Random? random]) {
  const alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  final rng = random ?? Random.secure();
  final chars = [
    for (var i = 0; i < 10; i++) alphabet[rng.nextInt(alphabet.length)],
  ];
  return '${chars.sublist(0, 4).join()}-${chars.sublist(4, 8).join()}'
      '-${chars.sublist(8).join()}';
}

/// Canonical form for comparison/storage: upper-case, single
/// dashes, no spaces. Returns '' for empty input.
String normalizeInviteCode(String raw) {
  final cleaned = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  if (cleaned.isEmpty) return '';
  if (cleaned.length != 10) return cleaned;
  return '${cleaned.substring(0, 4)}-${cleaned.substring(4, 8)}'
      '-${cleaned.substring(8)}';
}

/// users/{uid}/readState key for a community chat thread
/// (unread = messages newer than the marker).
String communityThreadKey(String communityId) => 'community_$communityId';
