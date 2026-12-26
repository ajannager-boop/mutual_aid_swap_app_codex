// Minimal RFC 5545 (.ics) generation for group events — no
// dependency. The file is downloaded on web and copied/shared as
// text elsewhere; calendar apps import it as a single event with
// a one-hour-before reminder.

String _escape(String value) => value
    .replaceAll('\\', '\\\\')
    .replaceAll(';', '\\;')
    .replaceAll(',', '\\,')
    .replaceAll('\r\n', '\\n')
    .replaceAll('\n', '\\n');

String _utcStamp(DateTime dt) {
  final u = dt.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${u.year}${two(u.month)}${two(u.day)}'
      'T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
}

/// Folds long lines at 73 chars with a leading-space continuation,
// per RFC 5545 (counted in characters; our text is short enough
// that byte-vs-char differences stay importable everywhere).
String _fold(String line) {
  if (line.length <= 73) return line;
  final buf = StringBuffer(line.substring(0, 73));
  var rest = line.substring(73);
  while (rest.length > 72) {
    buf.write('\r\n ${rest.substring(0, 72)}');
    rest = rest.substring(72);
  }
  buf.write('\r\n $rest');
  return buf.toString();
}

String buildEventIcs({
  required String uid,
  required String title,
  required DateTime start,
  Duration duration = const Duration(hours: 2),
  String description = '',
  String location = '',
  String url = '',
  DateTime? dtstamp,
}) {
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Elver//Mutual Aid//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'BEGIN:VEVENT',
    'UID:$uid@paylas-yardimlasma.web.app',
    'DTSTAMP:${_utcStamp(dtstamp ?? DateTime.now())}',
    'DTSTART:${_utcStamp(start)}',
    'DTEND:${_utcStamp(start.add(duration))}',
    'SUMMARY:${_escape(title)}',
    if (description.trim().isNotEmpty)
      'DESCRIPTION:${_escape(description.trim())}',
    if (location.trim().isNotEmpty) 'LOCATION:${_escape(location.trim())}',
    if (url.trim().isNotEmpty) 'URL:${url.trim()}',
    'BEGIN:VALARM',
    'TRIGGER:-PT60M',
    'ACTION:DISPLAY',
    'DESCRIPTION:${_escape(title)}',
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
  ];
  return '${lines.map(_fold).join('\r\n')}\r\n';
}

/// Safe file name for the downloaded .ics.
String icsFileName(String title) {
  final slug = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return 'elver-${slug.isEmpty ? 'event' : slug}.ics';
}
