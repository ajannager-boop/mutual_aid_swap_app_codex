import 'package:cloud_firestore/cloud_firestore.dart';
import 'live_pages.dart';

Stream<LoadedRows<T>> firestorePages<T>(Query<Map<String, dynamic>> query,
    T Function(Map<String, dynamic>, String) decode, String Function(T) id) {
  final ordered = query
      .orderBy('createdAt', descending: true)
      .orderBy(FieldPath.documentId, descending: true);
  return livePages<T>(
      id: id,
      read: (cursor) {
        final page = cursor is (Object?, String)
            ? ordered.startAfter([cursor.$1, cursor.$2])
            : ordered;
        return page
            .limit(historyPageSize)
            .snapshots(includeMetadataChanges: true)
            .map((snap) {
          final docs = snap.docs;
          return Slice(
              [for (final doc in docs) decode(doc.data(), doc.id)],
              docs.length < historyPageSize
                  ? null
                  : (docs.last.get('createdAt'), docs.last.id),
              confirmed: !snap.metadata.isFromCache &&
                  !snap.metadata.hasPendingWrites);
        });
      });
}

/// Reads every document matching [query], paging 400 at a time.
///
/// Deletion/cascade paths must be complete — a capped read would
/// silently orphan the rest — but a single unbounded get() can
/// also blow up memory/timeout on a large account. Paging keeps
/// each round-trip bounded while still returning everything.
Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> pagedDocs(
  Query<Map<String, dynamic>> query, {
  int pageSize = 400,
}) async {
  final docs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
  QueryDocumentSnapshot<Map<String, dynamic>>? cursor;
  while (true) {
    var page = query.limit(pageSize);
    if (cursor != null) page = page.startAfterDocument(cursor);
    final snap = await page.get();
    docs.addAll(snap.docs);
    if (snap.docs.length < pageSize) return docs;
    cursor = snap.docs.last;
  }
}
