import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/notification_model.dart';
import 'notification_repository.dart';

/// Deterministic notification id used when the caller does not pass
/// an explicit dedupe key: one notice per type + target + actor per
/// day. Repeat events the same day collide (rules deny the update
/// the second write becomes, which notify() swallows), which caps
/// notification spam from a real connection without a server, and
/// lets account deletion find and retract sent notices by id.
String notificationDedupeKey({
  required String type,
  required String actorId,
  String listingId = '',
  String applicationId = '',
  required DateTime day,
}) {
  final target = applicationId.isNotEmpty ? applicationId : listingId;
  final stamp = '${day.year}${day.month.toString().padLeft(2, '0')}'
      '${day.day.toString().padLeft(2, '0')}';
  return '${type}_${target}_${actorId}_$stamp';
}

/// Lifecycle events that can legitimately happen again for the same
/// application (re-interest after removal, select -> remove ->
/// select again, spot opens twice...). For these, notify() replaces
/// any previous notice with the same deterministic id so the
/// recipient always gets a fresh unread notification; message
/// notices stay throttled by the per-day dedupe id.
const kFreshNotificationTypes = {
  'application_received',
  'application_accepted',
  'application_rejected',
  'chat_started',
  'not_selected',
  'spot_opened',
  'participant_removed',
  'applicant_withdrawn',
  'listing_closed',
  'event_no_show',
  'community_join_request',
  'community_join_approved',
  'community_join_rejected',
  'chat_reopen_request',
  'chat_reopen_accepted',
  'chat_reopen_declined',
};

class NotificationRepositoryImpl implements NotificationRepository {
  final _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> _inbox(String uid) =>
      _db.collection('users').doc(uid).collection('notifications');

  @override
  Stream<List<AppNotification>> watchNotifications(String uid) {
    if (uid.isEmpty) return Stream.value(const []);
    return _inbox(uid)
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .map((snap) => snap.docs.map((d) {
              final data = Map<String, dynamic>.of(d.data());
              final ts = data['createdAt'];
              if (ts is Timestamp) data['createdAt'] = ts.toDate();
              return AppNotification.fromJson(data, id: d.id);
            }).toList());
  }

  @override
  Future<void> markAllRead(String uid) async {
    if (uid.isEmpty) return;
    try {
      // Page through ALL unread (100 at a time) instead of
      // silently stopping at the first page.
      while (true) {
        final snap =
            await _inbox(uid).where('read', isEqualTo: false).limit(100).get();
        if (snap.docs.isEmpty) return;
        final batch = _db.batch();
        for (final doc in snap.docs) {
          batch.update(doc.reference, {'read': true});
        }
        await batch.commit();
        if (snap.docs.length < 100) return;
      }
    } catch (_) {
      // Best-effort; unread badge simply stays until next open.
    }
  }

  @override
  Future<void> markRead(String uid, String notificationId) async {
    if (uid.isEmpty || notificationId.isEmpty) return;
    try {
      await _inbox(uid).doc(notificationId).update({'read': true});
    } catch (_) {
      // Best-effort; the badge stays until a later tap succeeds.
    }
  }

  @override
  Future<void> deleteNotification(String uid, String notificationId) async {
    if (uid.isEmpty || notificationId.isEmpty) return;
    await _inbox(uid).doc(notificationId).delete();
  }

  @override
  Future<void> clearReadNotifications(String uid) async {
    if (uid.isEmpty) return;
    while (true) {
      final snap =
          await _inbox(uid).where('read', isEqualTo: true).limit(100).get();
      if (snap.docs.isEmpty) return;
      final batch = _db.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      if (snap.docs.length < 100) return;
    }
  }

  @override
  Future<void> removeNotification(
      String recipientId, String notificationId) async {
    if (recipientId.isEmpty || notificationId.isEmpty) return;
    try {
      await _inbox(recipientId).doc(notificationId).delete();
    } catch (_) {
      // Best-effort; a stale notice is not worth failing withdraw.
    }
  }

  @override
  Future<void> notify({
    required String recipientId,
    required String type,
    required String actorId,
    String actorName = '',
    String listingId = '',
    String listingTitle = '',
    String applicationId = '',
    int stars = 0,
    String? dedupeKey,
  }) async {
    if (recipientId.isEmpty) return;
    // Self-notifications are blocked except the system-style
    // notices a user generates for themselves (own listing
    // expiry/republish, own interest ended by an expiry sweep).
    // Rules verify each against live state.
    if (recipientId == actorId &&
        type != NotificationType.savedSearchMatch &&
        type != 'listing_expired' &&
        type != 'listing_closed' &&
        type != 'event_reminder' &&
        type != 'listing_republished') {
      return;
    }
    final data = <String, dynamic>{
      'type': type,
      'actorId': actorId,
      'actorName':
          actorName.length > 80 ? actorName.substring(0, 80) : actorName,
      'listingId': listingId,
      'listingTitle': listingTitle.length > 120
          ? listingTitle.substring(0, 120)
          : listingTitle,
      'applicationId': applicationId,
      'stars': stars.clamp(0, 5),
      'read': false,
      'createdAt': FieldValue.serverTimestamp(),
    };
    try {
      // Deterministic id throttles repeats (rules deny the update a
      // second write would become, and that denial is expected).
      final key = (dedupeKey != null && dedupeKey.isNotEmpty)
          ? dedupeKey
          : notificationDedupeKey(
              type: type,
              actorId: actorId,
              listingId: listingId,
              applicationId: applicationId,
              day: DateTime.now(),
            );
      final doc = _inbox(recipientId).doc(key);
      if (type == NotificationType.savedSearchMatch) {
        // A retry or overlapping searches must preserve read status.
        await doc.firestore.runTransaction((tx) async {
          if (!(await tx.get(doc)).exists) tx.set(doc, data);
        });
        return;
      }
      // Fresh-replace lifecycle notices so repeat events surface
      // unread again — except listing_closed with an explicit
      // dedupe key: that is the expiry notice, exactly-once by
      // design, and refreshing it would re-notify on every open.
      // (Manual close uses the default per-day key and stays
      // fresh.)
      if (kFreshNotificationTypes.contains(type) &&
          !(type == 'listing_closed' && dedupeKey != null)) {
        // Rules let the actor retract a notice they sent; deleting
        // first turns the repeat event into a fresh create (new
        // createdAt, unread) instead of a denied update. A missing
        // doc delete is allowed, so first events are unaffected.
        try {
          await doc.delete();
        } catch (_) {}
      }
      await doc.set(data);
    } catch (_) {
      // Do not advance a saved search after failed delivery.
      if (type == NotificationType.savedSearchMatch ||
          type == NotificationType.eventCancelled) {
        rethrow;
      }
      // Notification delivery must never fail the underlying action.
    }
  }
}
