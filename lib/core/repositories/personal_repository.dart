import 'package:cloud_firestore/cloud_firestore.dart';

import '../demo/demo_store.dart';

/// Per-user private state: favorite listings and chat read markers.
/// Streams are capped at 500 docs each (far beyond real use) so a
/// runaway client cannot make them unbounded reads.
/// Firestore: users/{uid}/favorites/{listingId} and
/// users/{uid}/readState/{threadKey}, both owner-only in rules.
/// Demo mode mirrors both in the local store.
class PersonalRepository {
  final bool _demo;
  PersonalRepository({bool? demo}) : _demo = demo ?? DemoStore.instance.demoMode;

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  Stream<Set<String>> watchFavorites(String uid) {
    if (_demo) {
      final store = DemoStore.instance;
      return Stream.multi((controller) {
        controller.add({...store.favorites});
        final sub =
            store.changes.listen((_) => controller.add({...store.favorites}));
        controller.onCancel = sub.cancel;
      });
    }
    if (uid.isEmpty) return Stream.value(const {});
    return _db
        .collection('users')
        .doc(uid)
        .collection('favorites')
        .limit(500)
        .snapshots()
        .map((snap) => snap.docs.map((d) => d.id).toSet());
  }

  Future<void> setFavorite(String uid, String listingId, bool favorite) async {
    if (_demo) {
      DemoStore.instance.setFavorite(listingId, favorite);
      return;
    }
    if (uid.isEmpty) return;
    final doc = _db
        .collection('users')
        .doc(uid)
        .collection('favorites')
        .doc(listingId);
    if (favorite) {
      await doc.set({'createdAt': FieldValue.serverTimestamp()});
    } else {
      await doc.delete();
    }
  }

  Stream<Map<String, DateTime>> watchReadState(String uid) {
    if (_demo) {
      final store = DemoStore.instance;
      return Stream.multi((controller) {
        controller.add({...store.readState});
        final sub =
            store.changes.listen((_) => controller.add({...store.readState}));
        controller.onCancel = sub.cancel;
      });
    }
    if (uid.isEmpty) return Stream.value(const {});
    return _db
        .collection('users')
        .doc(uid)
        .collection('readState')
        .limit(500)
        .snapshots()
        .map((snap) => {
              for (final d in snap.docs)
                if (_readAt(d.data()['lastReadAt']) != null)
                  d.id: _readAt(d.data()['lastReadAt'])!,
            });
  }

  Future<void> markRead(String uid, String threadKey) async {
    if (_demo) {
      DemoStore.instance.markRead(threadKey);
      return;
    }
    if (uid.isEmpty || threadKey.isEmpty) return;
    try {
      await _db
          .collection('users')
          .doc(uid)
          .collection('readState')
          .doc(threadKey)
          .set({'lastReadAt': FieldValue.serverTimestamp()});
    } catch (_) {
      // Read markers are best-effort; a failed write only means the
      // badge lingers until the next open.
    }
  }
}

/// Read markers are server timestamps now; legacy docs hold ISO
/// strings. Parse both.
DateTime? _readAt(dynamic value) {
  if (value is Timestamp) return value.toDate();
  return DateTime.tryParse((value ?? '').toString());
}
