/// Cursor-pagination helpers (known-risk fix 2026-12-27).
///
/// The home feed, community listings and connections used to load
/// one capped query each (300 / 100 / 200 per side) and silently
/// drop everything older. They now load a live first page per
/// sub-query and fetch older pages with Firestore cursors
/// (`startAfterDocument`) on scroll / "show more". Filters,
/// search and sorts run over everything loaded so far; when a
/// filter/search/non-default sort leaves fewer results than a
/// page, the UI auto-loads more pages (bounded) so older matches
/// are found instead of the feed looking empty.
library;

/// First-page sizes. Public/legacy/community feed queries are the
/// expensive fan-out, so they start small; the own-listings and
/// moderator queries stay deep because My Listings / moderation
/// read the same stream and must not lose the user's own older
/// listings. Connections start at 100 per side because chat
/// screens resolve their application from the same stream.
abstract final class PageSizes {
  static const feed = 60;
  static const feedOwn = 200;
  static const feedAdmin = 200;
  static const communityListings = 30;
  static const applications = 100;

  /// UI reveal window for the home feed cards.
  static const feedReveal = 30;

  /// UI reveal window for community listing cards.
  static const communityReveal = 20;

  /// UI reveal window for connection groups.
  static const connectionsReveal = 20;

  /// Bound on automatic page loads triggered by an active
  /// filter/search/sort with too few results. Manual "show more"
  /// continues past this; the bound only stops a search with no
  /// matches from reading the whole collection on every keystroke.
  static const maxAutoLoadPages = 5;
}

/// Whether a fetched page proves its query is exhausted: a short
/// page means there is nothing older to fetch.
bool pageExhausted({required int fetched, required int pageSize}) =>
    fetched < pageSize;

/// Whether the UI should auto-load another page: a filter, search
/// or non-default sort is active, the loaded results do not fill
/// one reveal window, more pages exist, and the auto-load budget
/// for this filter signature is not spent. Without this, searching
/// for an older listing would report "no results" while the match
/// sits in an unfetched page.
bool shouldAutoLoadMore({
  required bool filtersActive,
  required int resultCount,
  required int revealWindow,
  required bool hasMore,
  required bool loadingMore,
  required int autoLoadsUsed,
}) =>
    filtersActive &&
    resultCount < revealWindow &&
    hasMore &&
    !loadingMore &&
    autoLoadsUsed < PageSizes.maxAutoLoadPages;

/// Merges page results by id (later copies win: a live first-page
/// copy is fresher than a fetched older-page copy of the same
/// document) and sorts newest first by [createdAtOf], id as the
/// deterministic tiebreak so equal timestamps cannot shuffle
/// between emissions.
List<T> mergePaged<T>(
  Iterable<Iterable<T>> pages, {
  required String Function(T) idOf,
  required DateTime Function(T) createdAtOf,
}) {
  final byId = <String, T>{};
  for (final page in pages) {
    for (final item in page) {
      byId[idOf(item)] = item;
    }
  }
  final out = byId.values.toList()
    ..sort((a, b) {
      final byDate = createdAtOf(b).compareTo(createdAtOf(a));
      return byDate != 0 ? byDate : idOf(a).compareTo(idOf(b));
    });
  return out;
}

/// Documents that fell out of a live first page because newer
/// documents pushed them past the page limit. They stay in the
/// loaded set (the user may be looking at them); documents that
/// vanish from a non-full page were deleted or stopped matching
/// and are dropped. [previous] is the last live page, [next] the
/// new one, [pageSize] the query limit.
List<T> pushedOutOfLivePage<T>(
  List<T> previous,
  List<T> next, {
  required int pageSize,
  required String Function(T) idOf,
}) {
  if (next.length < pageSize) return const [];
  final nextIds = next.map(idOf).toSet();
  return previous.where((item) => !nextIds.contains(idOf(item))).toList();
}

/// Only a confirmed server page can establish a boundary for older reads.
/// Cached rows can still be displayed while waiting for confirmation.
class FeedWindow {
  bool confirmed = false;
  bool exhausted = false;
  DateTime? oldest;
  void reset() {
    oldest = null;
    confirmed = false;
    exhausted = false;
  }

  bool get canPage => confirmed && !exhausted && oldest != null;

  void live(
      {required bool fromCache,
      required int count,
      required int limit,
      required DateTime? tail}) {
    confirmed = !fromCache;
    if (fromCache) return;
    if (oldest == null) {
      oldest = tail;
      exhausted = count < limit;
    }
  }

  void append(
      {required int count, required int limit, required DateTime? tail}) {
    oldest = tail ?? oldest;
    exhausted = pageExhausted(fetched: count, pageSize: limit);
  }

  bool covers(DateTime since, {required bool includeBoundary}) {
    if (!confirmed) return false;
    if (exhausted) return true;
    final end = oldest;
    return end != null &&
        (end.isBefore(since) ||
            (!includeBoundary && end.isAtSameMomentAs(since)));
  }
}

/// A loaded count is a lower bound until its own query is exhausted.
String loadedCount(int count, bool complete) => complete
    ? '$count'
    : count == 0
        ? '—'
        : '$count+';
