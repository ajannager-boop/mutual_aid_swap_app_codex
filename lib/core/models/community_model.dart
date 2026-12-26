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
  });

  int get memberCount => memberIds.length;
  bool isMember(String uid) => uid.isNotEmpty && memberIds.contains(uid);
  bool isOwner(String uid) => uid.isNotEmpty && ownerId == uid;
  bool isModerator(String uid) =>
      uid.isNotEmpty && moderatorIds.contains(uid);

  /// Owner and moderators may post/delete announcements.
  bool canAnnounce(String uid) => isOwner(uid) || isModerator(uid);

  CommunityModel copyWith({
    String? name,
    String? areaLabel,
    String? description,
    String? ownerName,
    List<String>? moderatorIds,
    List<String>? memberIds,
  }) {
    return CommunityModel(
      id: id,
      name: name ?? this.name,
      areaLabel: areaLabel ?? this.areaLabel,
      description: description ?? this.description,
      ownerId: ownerId,
      ownerName: ownerName ?? this.ownerName,
      moderatorIds: moderatorIds ?? this.moderatorIds,
      memberIds: memberIds ?? this.memberIds,
      createdAt: createdAt,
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
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return c.name.toLowerCase().contains(q) ||
      c.areaLabel.toLowerCase().contains(q) ||
      c.description.toLowerCase().contains(q);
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
