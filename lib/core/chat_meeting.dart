/// An interoperable text message. No appointment or application state is
/// implied by the presence of this text in a conversation.
class ChatMeeting {
  final DateTime start;
  final String place;
  const ChatMeeting(this.start, this.place);

  static String _two(int n) => n.toString().padLeft(2, '0');
  String get stamp {
    final offset = start.timeZoneOffset.inMinutes;
    return '${start.year}-${_two(start.month)}-${_two(start.day)} '
        '${_two(start.hour)}:${_two(start.minute)} UTC${offset < 0 ? '-' : '+'}'
        '${_two(offset.abs() ~/ 60)}:${_two(offset.abs() % 60)}';
  }

  String message(String title) => '📅 $title\n$stamp\n📍 $place';

  static final _stamp = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}) UTC([+-])(\d{2}):(\d{2})$');

  static ChatMeeting? parse(String text, Set<String> titles) {
    if (!text.startsWith('📅 ')) return null;
    final lines = text.split('\n');
    if (lines.length != 3 ||
        !titles.contains(lines.first.substring('📅 '.length)) ||
        !lines.last.startsWith('📍 ')) {
      return null;
    }
    final place = lines.last.substring('📍 '.length);
    if (place.trim().isEmpty || place.length > 240 || place.trim() != place) {
      return null;
    }
    final m = _stamp.firstMatch(lines[1]);
    if (m == null) return null;
    int n(int i) => int.parse(m[i]!);
    final day = DateTime.utc(n(1), n(2), n(3), n(4), n(5));
    if (day.year != n(1) ||
        day.month != n(2) ||
        day.day != n(3) ||
        n(4) > 23 ||
        n(5) > 59 ||
        n(7) > 14 ||
        n(8) > 59 ||
        (n(7) == 14 && n(8) != 0)) {
      return null;
    }
    final offset =
        Duration(minutes: (m[6] == '-' ? -1 : 1) * (n(7) * 60 + n(8)));
    return ChatMeeting(day.subtract(offset).toLocal(), place);
  }
}
