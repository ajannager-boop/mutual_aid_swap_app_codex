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
    return _parseDetails(lines[1], lines.last);
  }

  static ChatMeeting? _parseDetails(String stamp, String location) {
    if (!location.startsWith('📍 ')) return null;
    final place = location.substring('📍 '.length);
    if (place.trim().isEmpty || place.length > 240 || place.trim() != place) {
      return null;
    }
    final m = _stamp.firstMatch(stamp);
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

/// One complete meeting block in an otherwise free-form chat message.
/// A reply only expresses the sender's preference; it never books anything.
class MeetingMessage {
  final ChatMeeting meeting;
  final bool isReply;
  final String before, after;
  const MeetingMessage._(this.meeting, this.isReply, this.before, this.after);

  String replaceWith(String block) => '$before$block$after';

  static MeetingMessage? read(
      String text, Set<String> titles, Set<String> replies) {
    if (!text.contains('📍 ') || titles.isEmpty) return null;
    final lines = text.split('\n');
    String lineAt(int i) {
      final line = lines[i];
      return line.endsWith('\r') ? line.substring(0, line.length - 1) : line;
    }

    int? header;
    bool reply = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lineAt(i);
      final answer = replies.contains(line);
      if (!answer &&
          !(line.startsWith('📅 ') &&
              titles.contains(line.substring('📅 '.length)))) {
        continue;
      }
      if (header != null) return null;
      header = i;
      reply = answer;
    }
    if (header == null || header + 2 >= lines.length) return null;
    final meeting =
        ChatMeeting._parseDetails(lineAt(header + 1), lineAt(header + 2));
    if (meeting == null) return null;
    return MeetingMessage._(
        meeting,
        reply,
        header == 0 ? '' : '${lines.take(header).join('\n')}\n',
        header + 3 == lines.length
            ? ''
            : '${lines[header + 2].endsWith('\r') ? '\r' : ''}\n${lines.skip(header + 3).join('\n')}');
  }
}
