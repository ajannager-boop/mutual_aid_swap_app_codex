import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../geo.dart';
import '../models/request_model.dart';
import 'listing_cascade.dart';
import 'request_repository.dart';

class RequestRepositoryImpl implements RequestRepository {
  final _db = FirebaseFirestore.instance;

  // Own legacy listings already queued for the visibility
  // backfill this session (see _migrateOwnLegacy).
  static final _migratedIds = <String>{};

  /// Feed = union of rules-compatible queries. Firestore rules are
  /// not filters: a list query must be provably readable for every
  /// document it could return, so one unfiltered query would be
  /// denied wholesale once community-only listings exist. Instead:
  ///   * public listings (visibility == 'public'),
  ///   * legacy listings with no community (communityId == '';
  ///     pre-visibility documents are public by definition),
  ///   * my own listings (ownerId == me, any visibility),
  ///   * one query per community I belong to (communityId == id,
  ///     any visibility; membership is checked by the rules).
  /// Moderators additionally get the unfiltered query (admin list
  /// rule). Results are merged, de-duplicated, newest first, and
  /// filtered client-side as a second line of defence. A failing
  /// sub-query (e.g. a composite index still building) keeps its
  /// last good result instead of blanking the whole feed.
  @override
  Stream<List<RequestModel>> watchRequests() {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    late StreamController<List<RequestModel>> controller;
    final subs = <String, StreamSubscription<dynamic>>{};
    final results = <String, List<RequestModel>>{};
    var memberCommunityIds = <String>{};
    var isAdmin = false;
    // First emission waits for every initial sub-query (public,
    // legacy, own) to answer or fail: emitting the empty/partial
    // merge first flashed an empty feed, dropped deep links whose
    // listing lived in a slower sub-query, and made `.first`
    // consumers (notification routing) see an empty list.
    var initialPending = 0;
    var initialDone = false;

    void emit() {
      if (controller.isClosed || !initialDone) return;
      final byId = <String, RequestModel>{};
      for (final list in results.values) {
        for (final r in list) {
          byId[r.id] = r;
        }
      }
      final merged = byId.values
          .where((r) => listingVisibleTo(r,
              uid: uid,
              memberCommunityIds: memberCommunityIds,
              isAdmin: isAdmin))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      controller.add(merged.take(300).toList());
    }

    void listenQuery(String key, Query<Map<String, dynamic>> query,
        {bool initial = false}) {
      subs[key]?.cancel();
      var answered = false;
      void answer() {
        if (initial && !answered) {
          answered = true;
          if (--initialPending <= 0) initialDone = true;
        }
      }

      subs[key] = query.snapshots().listen(
        (snap) {
          results[key] = snap.docs
              .map((d) => RequestModel.fromJson(d.data(), id: d.id))
              .toList();
          if (key == 'own') _migrateOwnLegacy(snap.docs);
          answer();
          emit();
        },
        // Keep last good results; other sub-queries still flow.
        // An initial failure still counts as answered so the feed
        // can emit what it has instead of loading forever.
        onError: (_) {
          answer();
          emit();
        },
      );
    }

    Query<Map<String, dynamic>> feedQuery(
            Query<Map<String, dynamic>> base, int limit) =>
        base.orderBy('createdAt', descending: true).limit(limit);

    controller = StreamController<List<RequestModel>>(
      onListen: () {
        final requests = _db.collection('requests');
        initialPending = uid.isEmpty ? 2 : 3;
        listenQuery(
            'public',
            feedQuery(
                requests.where('visibility', isEqualTo: 'public'), 300),
            initial: true);
        listenQuery(
            'legacy',
            feedQuery(requests.where('communityId', isEqualTo: ''), 300),
            initial: true);
        if (uid.isNotEmpty) {
          listenQuery(
              'own', feedQuery(requests.where('ownerId', isEqualTo: uid), 300),
              initial: true);
          // My communities drive the per-community queries.
          // Member communities plus owned ones (a legacy owner
          // may not be seeded in memberIds yet).
          final memberIds = <String>{};
          final ownedIds = <String>{};
          void syncMemberships() {
            final ids = {...memberIds, ...ownedIds};
            final added = ids.difference(memberCommunityIds);
            final removed = memberCommunityIds.difference(ids);
            memberCommunityIds = ids;
            for (final id in removed) {
              subs.remove('community:$id')?.cancel();
              results.remove('community:$id');
            }
            for (final id in added) {
              listenQuery(
                  'community:$id',
                  feedQuery(
                      requests.where('communityId', isEqualTo: id), 100));
            }
            emit();
          }

          subs['memberships'] = _db
              .collection('communities')
              .where('memberIds', arrayContains: uid)
              .limit(100)
              .snapshots()
              .listen((snap) {
            memberIds
              ..clear()
              ..addAll(snap.docs.map((d) => d.id));
            syncMemberships();
          }, onError: (_) {});
          subs['ownedCommunities'] = _db
              .collection('communities')
              .where('ownerId', isEqualTo: uid)
              .limit(100)
              .snapshots()
              .listen((snap) {
            ownedIds
              ..clear()
              ..addAll(snap.docs.map((d) => d.id));
            syncMemberships();
          }, onError: (_) {});
          // Moderators see everything (admin list rule); checked
          // once, best effort.
          _db.collection('admins').doc(uid).get().then((doc) {
            if (doc.exists && !controller.isClosed) {
              isAdmin = true;
              listenQuery('adminAll', feedQuery(requests, 300));
              emit();
            }
          }).catchError((_) {});
        }
      },
      onCancel: () async {
        for (final sub in subs.values) {
          await sub.cancel();
        }
        subs.clear();
      },
    );
    return controller.stream;
  }

  @override
  Future<RequestModel?> getRequest(String id) async {
    if (id.isEmpty) return null;
    try {
      final doc = await _db.collection('requests').doc(id).get();
      if (!doc.exists) return null;
      return RequestModel.fromJson(doc.data() ?? {}, id: doc.id);
    } catch (_) {
      // Permission-denied (community-only, not a member) and
      // offline both read as "not available" to link routing.
      return null;
    }
  }

  /// Backfills visibility/community fields on my own pre-visibility
  /// listings. Fail-closed: a legacy listing tagged with a
  /// community backfills as community-only (it was posted into
  /// that community before visibility existed, so publishing it
  /// to everyone would leak it); only untagged listings backfill
  /// as public. Best effort, once per listing per session.
  void _migrateOwnLegacy(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final batch = _db.batch();
    var writes = 0;
    for (final doc in docs) {
      final data = doc.data();
      if (data.containsKey('visibility')) continue;
      if (!_migratedIds.add(doc.id)) continue;
      final tagged = (data['communityId'] ?? '').toString().isNotEmpty;
      batch.update(doc.reference, {
        'visibility': tagged ? 'community' : 'public',
        if (!data.containsKey('communityId')) 'communityId': '',
        if (!data.containsKey('communityName')) 'communityName': '',
      });
      writes++;
    }
    if (writes > 0) {
      batch.commit().catchError((_) {});
    }
  }

  @override
  Future<RequestModel> createRequest({
    required String ownerId,
    required String ownerName,
    required String title,
    required String description,
    required String offerCategory,
    String subcategory = '',
    String kind = 'request',
    required int validDays,
    String locationLabel = '',
    String countryCode = '',
    String city = '',
    double? latitude,
    double? longitude,
    String rewardNote = '',
    bool ownerVerified = false,
    int capacity = 1,
    bool repeatWeekly = false,
    String communityId = '',
    String communityName = '',
    String? visibility,
  }) async {
    final doc = _db.collection('requests').doc();
    final now = DateTime.now();
    final request = RequestModel(
      id: doc.id,
      ownerId: ownerId,
      ownerName: ownerName,
      ownerVerified: ownerVerified,
      title: title,
      description: description,
      offerCategory: offerCategory,
      subcategory: subcategory,
      kind: kind,
      locationLabel: locationLabel,
      countryCode: countryCode,
      city: city,
      latitude: approximateCoordinateOrNull(latitude),
      longitude: approximateCoordinateOrNull(longitude),
      rewardNote: rewardNote,
      createdAt: now,
      expiresAt: now.add(Duration(days: validDays)),
      capacity: capacity,
      repeatWeekly: repeatWeekly,
      repeatDays: validDays,
      communityId: communityId,
      communityName: communityName,
      // Posting into a community defaults to community-only.
      visibility: resolveListingVisibility(
          visibility: visibility, communityId: communityId),
    );
    await doc.set(request.toJson()
      ..remove('id')
      ..['participants'] = [ownerId]
      // Server timestamp the client cannot forge (rules require
      // createdAtTs == request.time on create, immutable after).
      ..['createdAtTs'] = FieldValue.serverTimestamp());
    return request;
  }

  @override
  Future<void> updateRequest(RequestModel request) async {
    // participants is managed by accept/remove flows; never let a
    // stale edit-form copy overwrite the live list.
    final data = request.toJson()
      ..remove('id')
      ..remove('participants');
    // Drop the removed event-date field from pre-removal docs so
    // strict rules (hasOnly) accept the edit.
    data['eventAt'] = FieldValue.delete();
    data['latitude'] = approximateCoordinateOrNull(request.latitude);
    data['longitude'] = approximateCoordinateOrNull(request.longitude);
    await _db
        .collection('requests')
        .doc(request.id)
        .set(data, SetOptions(merge: true));
  }

  @override
  Future<void> deleteRequest(String id) async {
    // Cascade applications/chats/photo best-effort so deleting a
    // listing does not orphan them (see listing_cascade.dart).
    await deleteListingCascade(
      _db,
      id,
      deleterUid: FirebaseAuth.instance.currentUser?.uid ?? '',
      isModerator: false,
    );
  }

  @override
  Future<void> setStatus(String id, String status) async {
    await _db.collection('requests').doc(id).update(
        {'status': status, 'eventAt': FieldValue.delete()});
  }

  @override
  Future<void> setParticipants(String id, List<String> participants) async {
    await _db.collection('requests').doc(id).update(
        {'participants': participants, 'eventAt': FieldValue.delete()});
  }
}
