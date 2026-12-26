import 'model_parse.dart';

/// Typing + read-receipt presence for one chat participant.
///
/// Stored per thread: `applications/{id}/presence/{uid}` for 1:1
/// and `requests/{id}/groupPresence/{uid}` for group chat. Rules
/// let thread parties read each other's presence and write only
/// their own, with [typingUntil] capped a few seconds ahead so a
/// crashed client cannot appear to type forever. The Settings
/// privacy toggle is reciprocal: off means neither sending nor
/// seeing typing/read state.
class ChatPresence {
  final String uid;
  final String name;
  final DateTime? typingUntil;
  final DateTime? lastReadAt;

  const ChatPresence({
    required this.uid,
    this.name = '',
    this.typingUntil,
    this.lastReadAt,
  });

  bool isTyping(DateTime now) =>
      typingUntil != null && typingUntil!.isAfter(now);

  /// True when this participant has read up to [messageAt]
  /// (small clock-skew tolerance: server timestamps vs the ISO
  /// message time can differ by a second or two).
  bool hasRead(DateTime messageAt) =>
      lastReadAt != null &&
      !lastReadAt!.isBefore(messageAt.subtract(const Duration(seconds: 5)));

  factory ChatPresence.fromJson(Map<String, dynamic> json, {String? uid}) {
    return ChatPresence(
      uid: uid ?? parseString(json['uid']),
      name: parseString(json['name']),
      typingUntil: parseDateOrNull(json['typingUntil']),
      lastReadAt: parseDateOrNull(json['lastReadAt']),
    );
  }
}

/// How long a typing signal stays valid after the last keystroke
/// refresh. The composer refreshes at most every few seconds.
const Duration kTypingWindow = Duration(seconds: 6);

/// Participants (excluding [selfUid]) currently typing.
List<ChatPresence> typingOthers(
  Iterable<ChatPresence> presence,
  String selfUid,
  DateTime now,
) =>
    presence.where((p) => p.uid != selfUid && p.isTyping(now)).toList();

/// How many other participants have read up to [messageAt].
int seenByCount(
  Iterable<ChatPresence> presence,
  String selfUid,
  DateTime messageAt,
) =>
    presence.where((p) => p.uid != selfUid && p.hasRead(messageAt)).length;
