import 'event_time.dart';
import 'models/request_model.dart';

enum MapPeriod { all, events, week }

/// Operates only on the already permitted, filtered feed.
List<RequestModel> discoverOnMap(
  Iterable<RequestModel> source, {
  required DateTime now,
  required MapPeriod period,
  String city = '',
  bool available = false,
}) {
  final end = DateTime(now.year, now.month, now.day + 7);
  final result = source.where((r) {
    if (!r.isOpen || !r.expiresAt.isAfter(now)) return false;
    if (city.isNotEmpty && r.city.trim() != city) return false;
    if (period == MapPeriod.all) return true;
    if (!r.isGroup || (available && r.isFull)) return false;
    final start = eventStart(r.description);
    if (start == null) return period == MapPeriod.events;
    return !start.isBefore(now) &&
        (period != MapPeriod.week || start.isBefore(end));
  }).toList();
  if (period != MapPeriod.all) {
    final dates = {for (final r in result) r.id: eventStart(r.description)};
    result.sort((a, b) {
      final x = dates[a.id], y = dates[b.id];
      if (x == null) return y == null ? a.id.compareTo(b.id) : 1;
      return y == null ? -1 : x.compareTo(y);
    });
  }
  return result;
}
