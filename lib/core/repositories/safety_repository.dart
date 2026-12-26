import 'package:cloud_firestore/cloud_firestore.dart';
import '../demo/demo_store.dart';

/// Deterministic report id: one report per reporter + target.
/// Repeat reports collide (rules deny the update a second write
/// becomes) instead of flooding the moderation queue.
String reportDocId(String reporterId, String targetType, String targetId) =>
    'report_${reporterId}_${targetType}_$targetId';

/// Report + block actions. Blocking is always mirrored into the local
/// DemoStore list so feed filtering works identically in demo and real
/// mode; in real mode the report/block also lands in Firestore, where
/// rules keep reports write-only for the reporter (moderation reads
/// them outside the app).
class SafetyRepository {
  final bool _demo;
  SafetyRepository({bool? demo}) : _demo = demo ?? DemoStore.instance.demoMode;

  /// Files a report. [targetType] is listing | photo | message |
  /// rating | user; [targetId] is the exact document moderation
  /// should act on (defaults to the listing). For messages,
  /// [scope]/[scopeId] locate the thread ('application' +
  /// applicationId, 'group' + listingId, or 'community' +
  /// communityId). [ownerId] is the
  /// reported user (listing owner / message sender / rating author).
  Future<void> reportListing({
    required String listingId,
    required String ownerId,
    required String reporterId,
    required String reason,
    String targetType = 'listing',
    String targetId = '',
    String scope = '',
    String scopeId = '',
  }) async {
    final effectiveTargetId = targetId.isEmpty ? listingId : targetId;
    DemoStore.instance.addReport(
      listingId: listingId,
      ownerId: ownerId,
      reason: reason,
      targetType: targetType,
      targetId: effectiveTargetId,
      scope: scope,
      scopeId: scopeId,
    );
    if (_demo) return;
    try {
      await FirebaseFirestore.instance
          .collection('reports')
          .doc(reportDocId(reporterId, targetType, effectiveTargetId))
          .set({
        'listingId': listingId,
        'ownerId': ownerId,
        'reporterId': reporterId,
        'reason': reason,
        'status': 'open',
        'targetType': targetType,
        'targetId': effectiveTargetId,
        'scope': scope,
        'scopeId': scopeId,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      // Already reported this target: the deterministic id turned
      // the repeat into an update, which rules deny for reporters.
      // That is the anti-flood working, not a failure.
      if (e.code == 'permission-denied') return;
      rethrow;
    }
  }

  Future<void> blockUser({
    required String blockerId,
    required String blockedId,
    required String blockedName,
  }) async {
    // Mirror belongs to the blocker account, nobody else's.
    DemoStore.instance
        .setBlockOwner(_demo ? DemoStore.demoUid : blockerId);
    DemoStore.instance.blockUser(blockedId, blockedName);
    if (_demo || blockerId.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(blockerId)
          .collection('blocks')
          .doc(blockedId)
          .set({
        'name': blockedName,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      rethrow; // rules-side block must exist, not just local mirror
    }
  }

  /// Loads the signed-in user's Firestore block list into the local
  /// mirror, so feed filtering and the Settings subtitle are right
  /// after a fresh sign-in (previously only same-device blocks
  /// showed, and the subtitle wrongly said "no one blocked").
  Future<void> loadBlocks(String uid) async {
    if (_demo) {
      DemoStore.instance.setBlockOwner(DemoStore.demoUid);
      return;
    }
    if (uid.isEmpty) {
      DemoStore.instance.setBlockOwner('');
      return;
    }
    // Point the mirror at this account first (clears any previous
    // account's list immediately), then replace with Firestore's.
    DemoStore.instance.setBlockOwner(uid);
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('blocks')
          .limit(500)
          .get();
      DemoStore.instance.replaceBlockedUsers(uid, {
        for (final doc in snap.docs)
          doc.id: (doc.data()['name'] ?? '').toString(),
      });
    } catch (_) {}
  }

  Future<void> unblockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    DemoStore.instance
        .setBlockOwner(_demo ? DemoStore.demoUid : blockerId);
    DemoStore.instance.unblockUser(blockedId);
    if (_demo || blockerId.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(blockerId)
          .collection('blocks')
          .doc(blockedId)
          .delete();
    } catch (_) {
      rethrow;
    }
  }
}
