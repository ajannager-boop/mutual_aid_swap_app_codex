/// Session tombstones for listings deleted from this device.
///
/// The paginated feed keeps "retained" copies of cards pushed
/// out of a full live page; a deleted listing on a full page is
/// indistinguishable from a pushed-out one in the next snapshot,
/// so it was retained and stayed on screen (toast said deleted,
/// card remained until refresh). Marking the id here lets every
/// feed surface filter it out immediately and forever this
/// session, whatever the streams emit.
abstract final class DeletedListings {
  static final Set<String> _ids = {};

  static void mark(String id) {
    if (id.isNotEmpty) _ids.add(id);
  }

  static bool contains(String id) => _ids.contains(id);

  /// Undo a mark when the delete actually failed.
  static void unmark(String id) => _ids.remove(id);

  /// Test hook.
  static void clear() => _ids.clear();
}
