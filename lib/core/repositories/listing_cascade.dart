import 'package:cloud_firestore/cloud_firestore.dart';

import '../firestore_paging.dart';

/// Best-effort cascade when a listing is deleted (by its owner or
/// by a moderator): applications on the listing, the messages the
/// deleter may remove, chat-photo bytes, group messages and the
/// listing photo go first, then the listing itself. Firestore does
/// not cascade subcollection deletes, so without this the
/// applications/chats would be orphaned (inaccessible, but stored).
///
/// What rules allow differs by deleter: the owner can delete every
/// application on their listing but only their own messages;
/// counterparty messages remain in the orphaned subcollection,
/// unreachable because the parent application is gone. A moderator
/// (admin) can delete all of it. Every step is best-effort: a
/// denied sub-step never blocks deleting the listing itself.
Future<void> deleteListingCascade(
  FirebaseFirestore db,
  String listingId, {
  required String deleterUid,
  required bool isModerator,
}) async {
  Future<void> deleteRefs(
      Iterable<DocumentReference<Map<String, dynamic>>> refs) async {
    var batch = db.batch();
    var count = 0;
    for (final ref in refs) {
      batch.delete(ref);
      if (++count == 400) {
        await batch.commit();
        batch = db.batch();
        count = 0;
      }
    }
    if (count > 0) await batch.commit();
  }

  Future<void> deleteMessages(
      CollectionReference<Map<String, dynamic>> messages) async {
    try {
      // Moderators read the whole thread; the owner reads it too
      // (party/participant) but may only delete their own messages.
      final docs = await pagedDocs(messages);
      final mine = docs.where((d) =>
          isModerator || d.data()['senderId'] == deleterUid);
      await deleteRefs(mine
          .where((d) => d.data()['kind'] == 'photo')
          .map((d) => db.collection('chatPhotos').doc(d.id)));
      await deleteRefs(mine
          .where((d) => d.data()['kind'] == 'file')
          .map((d) => db.collection('chatFiles').doc(d.id)));
      await deleteRefs(mine.map((d) => d.reference));
    } catch (_) {
      // Thread already inaccessible (e.g. application not in a chat
      // status); its messages stay orphaned under the deleted
      // parent, which rules make unreadable.
    }
  }

  // Applications on this listing. The owner-scoped query is what
  // rules can prove for a non-moderator; moderators query by
  // listing alone.
  try {
    var query = db
        .collection('applications')
        .where('requestId', isEqualTo: listingId);
    if (!isModerator) {
      query = query.where('ownerId', isEqualTo: deleterUid);
    }
    final apps = await pagedDocs(query);
    for (final app in apps) {
      await deleteMessages(app.reference.collection('messages'));
    }
    await deleteRefs(apps.map((d) => d.reference));
  } catch (_) {}

  await deleteMessages(
      db.collection('requests').doc(listingId).collection('groupMessages'));
  try {
    await db.collection('listingPhotos').doc(listingId).delete();
  } catch (_) {}
  await db.collection('requests').doc(listingId).delete();
}
