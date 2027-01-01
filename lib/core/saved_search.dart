import 'listing_discovery.dart';
import 'model_parse.dart';
import 'models/request_model.dart';

/// A saved feed search: the same criteria the home filters offer
/// (free text, category, kind, radius). Stored per user in
/// `users/{uid}/savedSearches/{id}` (demo: local store). On app
/// open, listings created after [lastCheckedAt] that match produce
/// an in-app `saved_search_match` notification — there is no push
/// sender on the Spark plan, so alerts are generated on open.
class SavedSearch {
  final String id;
  final String query;
  final String category; // 'all' or a category code
  final String kind; // 'all' | 'request' | 'offer'
  final int? radiusKm;
  final DateTime createdAt;
  final DateTime lastCheckedAt;

  bool sameCriteria(SavedSearch other) =>
      query.trim().toLowerCase() == other.query.trim().toLowerCase() &&
      category == other.category &&
      kind == other.kind &&
      radiusKm == other.radiusKm;

  const SavedSearch({
    required this.id,
    this.query = '',
    this.category = 'all',
    this.kind = 'all',
    this.radiusKm,
    required this.createdAt,
    required this.lastCheckedAt,
  });

  /// Short human label derived from the criteria (the UI localizes
  /// category/kind names around this where needed).
  String get label {
    final parts = <String>[
      if (query.trim().isNotEmpty) '"${query.trim()}"',
      if (category != 'all') category,
      if (kind != 'all') kind,
      if (radiusKm != null) '${radiusKm}km',
    ];
    return parts.isEmpty ? 'Elver' : parts.join(' · ');
  }

  bool matches(RequestModel r, {double? distanceKm}) {
    if (!r.isOpen || r.isExpired) return false;
    if (kind != 'all' && r.kind != kind) return false;
    if (category != 'all' && r.offerCategory != category) return false;
    if (radiusKm != null && (distanceKm == null || distanceKm > radiusKm!)) {
      return false;
    }
    return listingMatchesQuery(r, query.trim().toLowerCase());
  }

  SavedSearch copyWith({DateTime? lastCheckedAt}) => SavedSearch(
        id: id,
        query: query,
        category: category,
        kind: kind,
        radiusKm: radiusKm,
        createdAt: createdAt,
        lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      );

  Map<String, dynamic> toJson() => {
        'query': query,
        'category': category,
        'kind': kind,
        'radiusKm': radiusKm,
        'createdAt': createdAt.toIso8601String(),
        'lastCheckedAt': lastCheckedAt.toIso8601String(),
      };

  factory SavedSearch.fromJson(Map<String, dynamic> json, {String? id}) {
    final created = parseDate(json['createdAt']);
    return SavedSearch(
      id: id ?? parseString(json['id']),
      query: parseString(json['query']),
      category: parseString(json['category'], 'all'),
      kind: parseString(json['kind'], 'all'),
      radiusKm: json['radiusKm'] == null
          ? null
          : parseInt(json['radiusKm']).clamp(1, 500),
      createdAt: created,
      lastCheckedAt: parseDate(json['lastCheckedAt'], fallback: created),
    );
  }
}

/// New matches for [search] among [listings]: open, not the user's
/// own, created after the last check, oldest first, capped so one
/// busy week cannot flood the inbox. Oldest-first is what lets
/// the watermark advance batch by batch (see
/// [savedSearchWatermark]); newest-first would re-return the same
/// capped batch forever and never reach the older matches.
List<RequestModel> savedSearchNewMatches(
  SavedSearch search,
  Iterable<RequestModel> listings, {
  required String uid,
  double? Function(RequestModel)? distanceKm,
  int cap = 5,
}) {
  final out = listings
      .where((r) =>
          r.ownerId != uid &&
          r.createdAt.isAfter(search.lastCheckedAt) &&
          search.matches(r, distanceKm: distanceKm?.call(r)))
      .toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  return out.length <= cap ? out : out.sublist(0, cap);
}

/// Watermark to store after alerting [alerted] (oldest first,
/// capped): when the cap cut the batch, advance only to the last
/// alerted match so the remaining matches alert on the next open
/// instead of being skipped forever. A partial batch advances
/// to [now].
DateTime savedSearchWatermark({
  required List<RequestModel> alerted,
  required int cap,
  required DateTime now,
  required DateTime previous,
}) {
  if (alerted.length < cap || alerted.isEmpty) return now;
  final candidate = alerted.last.createdAt;
  return candidate.isAfter(previous) ? candidate : previous;
}
