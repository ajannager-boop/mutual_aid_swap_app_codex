// A human-readable first line keeps dates visible in older clients and
// preserves the existing listing and draft formats. Never infer from expiry.
final _stamp = RegExp(r'^(\d{4}-\d{2}-\d{2}) · (\d{2}:\d{2})\n');

String eventStamp(DateTime start) {
  final iso = start.toIso8601String();
  return '${iso.substring(0, 10)} · ${iso.substring(11, 16)}\n';
}

DateTime? eventStart(String text) {
  final m = _stamp.firstMatch(text);
  if (m == null) return null;
  final date = DateTime.tryParse('${m[1]}T${m[2]}');
  return date != null && eventStamp(date) == m[0] ? date : null;
}

String eventBody(String text) =>
    eventStart(text) == null ? text : text.substring(text.indexOf('\n') + 1);
