import 'package:cloud_firestore/cloud_firestore.dart';

import '../demo/demo_store.dart';
import '../models/community_model.dart';

/// Communities: discovery list, join/leave, owner management and
/// owner/moderator announcements. Firestore rules enforce the same
/// contract server-side (signed-in read, self join/leave, owner
/// manage, announcements owner/mod write + members read).
abstract class CommunityRepository {
  Stream<List<CommunityModel>> watchCommunities();
  Stream<CommunityModel?> watchCommunity(String id);

  Future<CommunityModel> createCommunity({
    required String ownerId,
    required String ownerName,
    required String name,
    required String areaLabel,
    required String description,
  });

  /// Owner edit: name / area label / description / moderators.
  Future<void> updateCommunity(CommunityModel community);

  /// Owner delete. Announcements are removed first (best effort);
  /// listings keep their communityId label but no longer resolve.
  Future<void> deleteCommunity(String id);

  Future<void> join(String communityId, String uid);
  Future<void> leave(String communityId, String uid);

  /// Owner removes a member (and any moderator role they held).
  Future<void> removeMember(String communityId, String uid);

  Stream<List<CommunityAnnouncement>> watchAnnouncements(String communityId);

  Future<void> postAnnouncement({
    required String communityId,
    required String authorId,
    required String authorName,
    required String title,
    required String body,
  });

  Future<void> deleteAnnouncement(String communityId, String announcementId);

  factory CommunityRepository.create() => DemoStore.instance.demoMode
      ? DemoCommunityRepository()
      : CommunityRepositoryImpl();
}

class CommunityRepositoryImpl implements CommunityRepository {
  final _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _communities =>
      _db.collection('communities');

  @override
  Stream<List<CommunityModel>> watchCommunities() {
    // Bounded discovery list, newest first (same pattern as the
    // listing feed). Revisit with pagination at scale.
    return _communities
        .orderBy('createdAt', descending: true)
        .limit(200)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => CommunityModel.fromJson(d.data(), id: d.id))
            .toList());
  }

  @override
  Stream<CommunityModel?> watchCommunity(String id) {
    return _communities.doc(id).snapshots().map((doc) => doc.exists
        ? CommunityModel.fromJson(doc.data() ?? {}, id: doc.id)
        : null);
  }

  @override
  Future<CommunityModel> createCommunity({
    required String ownerId,
    required String ownerName,
    required String name,
    required String areaLabel,
    required String description,
  }) async {
    final doc = _communities.doc();
    final community = CommunityModel(
      id: doc.id,
      name: name.trim(),
      areaLabel: areaLabel.trim(),
      description: description.trim(),
      ownerId: ownerId,
      ownerName: ownerName,
      memberIds: [ownerId],
      createdAt: DateTime.now(),
    );
    await doc.set(community.toJson()
      ..remove('id')
      ..['createdAtTs'] = FieldValue.serverTimestamp());
    return community;
  }

  @override
  Future<void> updateCommunity(CommunityModel community) async {
    // memberIds is managed by join/leave; an owner edit form must
    // never overwrite the live member list with a stale copy.
    await _communities.doc(community.id).update({
      'name': community.name.trim(),
      'areaLabel': community.areaLabel.trim(),
      'description': community.description.trim(),
      'moderatorIds': community.moderatorIds,
    });
  }

  @override
  Future<void> deleteCommunity(String id) async {
    // Best-effort announcement cleanup first (owner/mod delete
    // rights cover it while the community still exists); the
    // community delete itself must not be blocked by leftovers.
    try {
      final anns = await _communities
          .doc(id)
          .collection('announcements')
          .limit(100)
          .get();
      final batch = _db.batch();
      for (final d in anns.docs) {
        batch.delete(d.reference);
      }
      if (anns.docs.isNotEmpty) await batch.commit();
    } catch (_) {}
    await _communities.doc(id).delete();
  }

  @override
  Future<void> join(String communityId, String uid) async {
    await _communities.doc(communityId).update({
      'memberIds': FieldValue.arrayUnion([uid]),
    });
  }

  @override
  Future<void> leave(String communityId, String uid) async {
    await _communities.doc(communityId).update({
      'memberIds': FieldValue.arrayRemove([uid]),
      'moderatorIds': FieldValue.arrayRemove([uid]),
    });
  }

  @override
  Future<void> removeMember(String communityId, String uid) async {
    await _communities.doc(communityId).update({
      'memberIds': FieldValue.arrayRemove([uid]),
      'moderatorIds': FieldValue.arrayRemove([uid]),
    });
  }

  @override
  Stream<List<CommunityAnnouncement>> watchAnnouncements(
      String communityId) {
    return _communities
        .doc(communityId)
        .collection('announcements')
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => CommunityAnnouncement.fromJson(d.data(),
                id: d.id, communityId: communityId))
            .toList());
  }

  @override
  Future<void> postAnnouncement({
    required String communityId,
    required String authorId,
    required String authorName,
    required String title,
    required String body,
  }) async {
    final doc =
        _communities.doc(communityId).collection('announcements').doc();
    final announcement = CommunityAnnouncement(
      id: doc.id,
      communityId: communityId,
      authorId: authorId,
      authorName: authorName,
      title: title.trim(),
      body: body.trim(),
      createdAt: DateTime.now(),
    );
    await doc.set(announcement.toJson()
      ..remove('id')
      ..remove('communityId')
      ..['createdAtTs'] = FieldValue.serverTimestamp());
  }

  @override
  Future<void> deleteAnnouncement(
      String communityId, String announcementId) async {
    await _communities
        .doc(communityId)
        .collection('announcements')
        .doc(announcementId)
        .delete();
  }
}

/// Demo mirror: same contract against [DemoStore] local data.
class DemoCommunityRepository implements CommunityRepository {
  final _store = DemoStore.instance;

  @override
  Stream<List<CommunityModel>> watchCommunities() async* {
    yield List<CommunityModel>.from(_store.communities);
    await for (final _ in _store.changes) {
      yield List<CommunityModel>.from(_store.communities);
    }
  }

  @override
  Stream<CommunityModel?> watchCommunity(String id) async* {
    CommunityModel? find() {
      for (final c in _store.communities) {
        if (c.id == id) return c;
      }
      return null;
    }

    yield find();
    await for (final _ in _store.changes) {
      yield find();
    }
  }

  @override
  Future<CommunityModel> createCommunity({
    required String ownerId,
    required String ownerName,
    required String name,
    required String areaLabel,
    required String description,
  }) async {
    return _store.addCommunity(
      ownerId: ownerId,
      ownerName: ownerName,
      name: name,
      areaLabel: areaLabel,
      description: description,
    );
  }

  @override
  Future<void> updateCommunity(CommunityModel community) async =>
      _store.updateCommunity(community);

  @override
  Future<void> deleteCommunity(String id) async =>
      _store.deleteCommunity(id);

  @override
  Future<void> join(String communityId, String uid) async =>
      _store.joinCommunity(communityId, uid);

  @override
  Future<void> leave(String communityId, String uid) async =>
      _store.leaveCommunity(communityId, uid);

  @override
  Future<void> removeMember(String communityId, String uid) async =>
      _store.removeCommunityMember(communityId, uid);

  @override
  Stream<List<CommunityAnnouncement>> watchAnnouncements(
      String communityId) async* {
    yield _store.announcementsOf(communityId);
    await for (final _ in _store.changes) {
      yield _store.announcementsOf(communityId);
    }
  }

  @override
  Future<void> postAnnouncement({
    required String communityId,
    required String authorId,
    required String authorName,
    required String title,
    required String body,
  }) async {
    _store.addAnnouncement(
      communityId: communityId,
      authorId: authorId,
      authorName: authorName,
      title: title,
      body: body,
    );
  }

  @override
  Future<void> deleteAnnouncement(
          String communityId, String announcementId) async =>
      _store.deleteAnnouncement(communityId, announcementId);
}
