import 'dart:convert';
import 'event_time.dart';
import 'listing_discovery.dart';
import 'models/request_model.dart';

String _text(String value) => value
    .replaceAll('\\', '\\\\')
    .replaceAll(RegExp(r'\r\n?|\n'), r'\n')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ');

// Fold at UTF-8 character boundaries, counting the continuation space.
String _fold(String line) {
  final out = StringBuffer();
  var bytes = 0;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    final size = utf8.encode(char).length;
    if (bytes + size > 75) {
      out.write('\r\n ');
      bytes = 1;
    }
    out.write(char);
    bytes += size;
  }
  return out.toString();
}

String _time(DateTime date) =>
    date.toIso8601String().split('.').first.replaceAll(RegExp('[-:]'), '');

const _amsterdam = [
  'BEGIN:VTIMEZONE',
  'TZID:Europe/Amsterdam',
  'BEGIN:DAYLIGHT',
  'DTSTART:19960331T020000',
  'TZOFFSETFROM:+0100',
  'TZOFFSETTO:+0200',
  'RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU',
  'END:DAYLIGHT',
  'BEGIN:STANDARD',
  'DTSTART:19961027T030000',
  'TZOFFSETFROM:+0200',
  'TZOFFSETTO:+0100',
  'RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU',
  'END:STANDARD',
  'END:VTIMEZONE',
];

/// One personal copy, no invitations, guest list or invented end time.
String? eventCalendar(RequestModel r,
    {required String title, required DateTime now}) {
  final start = eventStart(r.description);
  if (!r.isGroup ||
      !r.isOpen ||
      start == null ||
      !start.isAfter(now) ||
      !r.expiresAt.isAfter(now)) {
    return null;
  }
  final nl = r.countryCode == 'NL';
  final lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Elver//Neighbourhood Events//EN',
    if (nl) ..._amsterdam,
    'BEGIN:VEVENT',
    'UID:${Uri.encodeComponent(r.id)}@elver-codex.web.app',
    'DTSTAMP:${_time(now.toUtc())}Z',
    (nl ? 'DTSTART;TZID=Europe/Amsterdam:' : 'DTSTART:') + _time(start),
    'SUMMARY:${_text(title)}',
    if (r.locationLabel.isNotEmpty) 'LOCATION:${_text(r.locationLabel)}',
    if (!r.isCommunityOnly) 'URL:${listingShareUrl(r.id)}',
    'END:VEVENT',
    'END:VCALENDAR',
  ];
  return '${lines.map(_fold).join('\r\n')}\r\n';
}
