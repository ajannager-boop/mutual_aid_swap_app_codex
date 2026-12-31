import 'map_discovery.dart';
import 'models/request_model.dart';

String weeklySeenKey(String uid, String country, String city) =>
    'weekly_v1_${uid}_${country}_${city.trim().toLowerCase()}';

/// One local selection for the home preview and the weekly guide.
class WeeklyDigest {
  final List<RequestModel> events, recent, matches;
  final int fresh;
  WeeklyDigest._(this.events, this.recent, this.matches, this.fresh);

  factory WeeklyDigest({
    required Iterable<RequestModel> posts,
    required String uid,
    required String city,
    required String country,
    required DateTime now,
    required Set<String> interests,
    required Set<String> seen,
    required bool Function(String) blocked,
  }) {
    final place = city.trim().toLowerCase();
    final local = posts
        .where((r) =>
            !r.isCommunityOnly &&
            r.isOpen &&
            r.expiresAt.isAfter(now) &&
            !blocked(r.ownerId) &&
            (place.isEmpty || r.city.trim().toLowerCase() == place) &&
            (country.isEmpty ||
                r.countryCode.isEmpty ||
                country == r.countryCode))
        .toList();
    final events = discoverOnMap(local, now: now, period: MapPeriod.week);
    final start = now.subtract(const Duration(days: 7));
    final recent = local
        .where((r) =>
            !r.isGroup &&
            r.ownerId != uid &&
            !r.createdAt.isAfter(now) &&
            r.createdAt.isAfter(start))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final fresh = <RequestModel>[];
    final previous = <RequestModel>[];
    for (final r in events.followedBy(recent)) {
      if (place.isEmpty ||
          !interests.contains(r.offerCategory) ||
          r.ownerId == uid ||
          r.isFull ||
          r.participants.contains(uid) ||
          r.createdAt.isAfter(now)) {
        continue;
      }
      (seen.contains(r.id) ? previous : fresh).add(r);
    }
    return WeeklyDigest._(
        events, recent, [...fresh, ...previous], fresh.length);
  }
}
