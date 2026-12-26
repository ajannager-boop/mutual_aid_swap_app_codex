import 'package:cloud_firestore/cloud_firestore.dart';

import '../demo/demo_store.dart';
import '../metrics.dart';
import '../models/application_model.dart';
import '../models/request_model.dart';
import '../models/user_model.dart';
import 'listing_cascade.dart';

/// One filed report (moderation view).
class ReportEntry {
  final String id;
  final String listingId;
  final String ownerId;
  final String reporterId;
  final String reason;
  final String status; // open | reviewed | dismissed
  final DateTime? createdAt;
  // Exact moderation target: listing | photo | message | rating |
  // user, plus scope/scopeId locating a reported message's thread.
  final String targetType;
  final String targetId;
  final String scope;
  final String scopeId;

  const ReportEntry({
    required this.id,
    required this.listingId,
    required this.ownerId,
    required this.reporterId,
    required this.reason,
    required this.status,
    this.createdAt,
    this.targetType = 'listing',
    this.targetId = '',
    this.scope = '',
    this.scopeId = '',
  });
}

/// Moderation: report queue, listing removal, bans.
///
/// Real mode is gated by Firestore rules: only uids with an
/// `admins/{uid}` doc (created in the Firebase console) can read
/// reports, delete other people's listings or write `banned/{uid}`.
/// Demo mode mirrors the data locally, but the moderation entry is
/// not exposed in demo Settings: only a real signed-in admin sees it.
class ModerationRepository {
  final bool _demo;
  ModerationRepository({bool? demo}) : _demo = demo ?? DemoStore.instance.demoMode;

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  Future<bool> isAdmin(String uid) async {
    // Demo never counts as admin: no moderation entry in demo mode.
    if (_demo || uid.isEmpty) return false;
    try {
      final doc = await _db.collection('admins').doc(uid).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  Stream<List<ReportEntry>> watchReports() {
    if (_demo) {
      final store = DemoStore.instance;
      List<ReportEntry> current() => store.reports
          .map((r) => ReportEntry(
                id: (r['id'] ?? '').toString(),
                listingId: (r['listingId'] ?? '').toString(),
                ownerId: (r['ownerId'] ?? '').toString(),
                reporterId: (r['reporterId'] ?? '').toString(),
                reason: (r['reason'] ?? 'other').toString(),
                status: (r['status'] ?? 'open').toString(),
                createdAt: DateTime.tryParse((r['createdAt'] ?? '').toString()),
                targetType: (r['targetType'] ?? 'listing').toString(),
                targetId: (r['targetId'] ?? r['listingId'] ?? '').toString(),
                scope: (r['scope'] ?? '').toString(),
                scopeId: (r['scopeId'] ?? '').toString(),
              ))
          .toList()
        ..sort((a, b) => (b.createdAt ?? DateTime(0))
            .compareTo(a.createdAt ?? DateTime(0)));
      return Stream.multi((controller) {
        controller.add(current());
        final sub = store.changes.listen((_) => controller.add(current()));
        controller.onCancel = sub.cancel;
      });
    }
    return _db
        .collection('reports')
        .orderBy('createdAt', descending: true)
        .limit(200)
        .snapshots()
        .map((snap) => snap.docs.map((d) {
              final data = d.data();
              final ts = data['createdAt'];
              return ReportEntry(
                id: d.id,
                listingId: (data['listingId'] ?? '').toString(),
                ownerId: (data['ownerId'] ?? '').toString(),
                reporterId: (data['reporterId'] ?? '').toString(),
                reason: (data['reason'] ?? 'other').toString(),
                status: (data['status'] ?? 'open').toString(),
                createdAt: ts is Timestamp ? ts.toDate() : null,
                targetType: (data['targetType'] ?? 'listing').toString(),
                targetId:
                    (data['targetId'] ?? data['listingId'] ?? '').toString(),
                scope: (data['scope'] ?? '').toString(),
                scopeId: (data['scopeId'] ?? '').toString(),
              );
            }).toList());
  }

  Future<void> setReportStatus(String id, String status) async {
    if (_demo) {
      DemoStore.instance.updateReportStatus(id, status);
      return;
    }
    await _db.collection('reports').doc(id).update({
      'status': status,
      'reviewedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Removes a listing with its applications, chats and photo
  /// (moderation cascade; admin rules allow deleting all of it).
  Future<void> deleteListing(String listingId) async {
    if (_demo) {
      DemoStore.instance.deleteRequest(listingId);
      return;
    }
    await deleteListingCascade(_db, listingId,
        deleterUid: '', isModerator: true);
  }

  /// Removes a reported listing photo and clears the listing's
  /// hasPhoto flag (admin rules allow exactly that flag flip).
  Future<void> deleteListingPhoto(String listingId) async {
    if (_demo) {
      DemoStore.instance.deleteListingPhotoById(listingId);
      return;
    }
    await _db.collection('listingPhotos').doc(listingId).delete();
    try {
      await _db
          .collection('requests')
          .doc(listingId)
          .update({'hasPhoto': false, 'photoCount': 0});
    } catch (_) {}
  }

  /// Removes a reported message and its chat-photo/file bytes, if any.
  Future<void> deleteMessage({
    required String scope,
    required String scopeId,
    required String messageId,
  }) async {
    if (_demo) {
      DemoStore.instance.deleteMessageById(scope, scopeId, messageId);
      return;
    }
    try {
      await _db.collection('chatPhotos').doc(messageId).delete();
    } catch (_) {}
    try {
      await _db.collection('chatFiles').doc(messageId).delete();
    } catch (_) {}
    final messages = scope == 'group'
        ? _db.collection('requests').doc(scopeId).collection('groupMessages')
        : _db.collection('applications').doc(scopeId).collection('messages');
    await messages.doc(messageId).delete();
  }

  /// Removes a reported rating.
  Future<void> deleteRating(String ratingId) async {
    if (_demo) {
      DemoStore.instance.deleteRatingById(ratingId);
      return;
    }
    await _db.collection('ratings').doc(ratingId).delete();
  }

  Future<bool> isBanned(String uid) async {
    if (_demo) return DemoStore.instance.isBannedUser(uid);
    try {
      final doc = await _db.collection('banned').doc(uid).get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  Future<void> banUser(String uid, String name) async {
    if (_demo) {
      DemoStore.instance.banUser(uid, name);
      return;
    }
    await _db.collection('banned').doc(uid).set({
      'name': name,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> unbanUser(String uid) async {
    if (_demo) {
      DemoStore.instance.unbanUser(uid);
      return;
    }
    await _db.collection('banned').doc(uid).delete();
  }

  /// Pilot metrics from existing data (admin-only in practice:
  /// applications/users list rules allow admins; demo computes
  /// from the local store). Bounded reads: newest 1000 of each.
  Future<PilotMetrics> loadMetrics() async {
    if (_demo) {
      final store = DemoStore.instance;
      return computePilotMetrics(
        users: [store.demoUser()],
        listings: store.requests,
        applications: store.applications,
      );
    }
    final listingsSnap = await _db
        .collection('requests')
        .orderBy('createdAt', descending: true)
        .limit(1000)
        .get();
    final appsSnap = await _db.collection('applications').limit(1000).get();
    final usersSnap = await _db.collection('users').limit(1000).get();
    return computePilotMetrics(
      users: usersSnap.docs
          .map((d) => UserModel.fromJson(d.data(), uid: d.id))
          .toList(),
      listings: listingsSnap.docs
          .map((d) => RequestModel.fromJson(d.data(), id: d.id))
          .toList(),
      applications: appsSnap.docs
          .map((d) => ApplicationModel.fromJson(d.data(), id: d.id))
          .toList(),
    );
  }
}
