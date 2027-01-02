import 'status.dart';

import 'models/message_model.dart';
import 'models/request_model.dart';

/// Pure helpers for unread badges, last-message previews, favorites
/// and recurring listings. Kept side-effect free so they are unit
/// testable without Firebase or the demo store.

/// Bounded message windows. Chat screens load the newest
/// [kChatHistoryLimit] messages; connections preview/unread use
/// the newest [kPreviewMessageLimit], so an unread badge caps at
/// that many per thread (displayed as-is; exact counts beyond the
/// window are not worth unbounded reads on the free plan).
const int kChatHistoryLimit = 200;
const int kPreviewMessageLimit = 50;

/// Thread key for a 1:1 application chat.
String appThreadKey(String applicationId) => applicationId;

/// Thread key for a listing's group chat.
String groupThreadKey(String requestId) => 'group_$requestId';

/// Messages from other people newer than [lastRead] (all of them
/// when the thread was never opened).
int unreadCount(
  List<MessageModel> messages,
  String uid,
  DateTime? lastRead,
) =>
    messages
        .where((m) =>
            m.senderId != uid &&
            (lastRead == null || m.createdAt.isAfter(lastRead)))
        .length;

MessageModel? lastMessageOf(List<MessageModel> messages) {
  if (messages.isEmpty) return null;
  return messages.reduce((a, b) => b.createdAt.isAfter(a.createdAt) ? b : a);
}

/// Sort key for the connections list: newest activity first,
/// falling back to when the connection itself was created.
DateTime connectionActivity(
  List<MessageModel> messages,
  DateTime fallback,
) =>
    lastMessageOf(messages)?.createdAt ?? fallback;

/// Relative-time bucket for a preview timestamp:
/// ('now'|'minutes'|'hours'|'days', value).
(String, int) relativeBucket(DateTime at, DateTime now) {
  final diff = now.difference(at);
  if (diff.inMinutes < 1) return ('now', 0);
  if (diff.inMinutes < 60) return ('minutes', diff.inMinutes);
  if (diff.inHours < 24) return ('hours', diff.inHours);
  return ('days', diff.inDays);
}

/// Toggle [listingId] in a favorites set, returning the new set.
/// Own listings can never be favorited.
Set<String> toggleFavorite(
  Set<String> favorites,
  String listingId, {
  required bool isOwn,
}) {
  if (isOwn) return favorites;
  final next = {...favorites};
  if (!next.remove(listingId)) next.add(listingId);
  return next;
}

/// Whether an expired own listing should auto-republish instead of
/// expiring: only weekly-recurring offers/groups the owner opted in.
bool shouldAutoRepublish(RequestModel r, String uid, DateTime now) =>
    r.ownerId == uid && r.repeatWeekly && r.isOpen && r.expiresAt.isBefore(now);

/// Reject an old snapshot if another tab already renewed or closed this cycle.
bool canRenewCycle(RequestModel source, RequestModel current, DateTime now) =>
    current.id == source.id &&
    current.createdAt.isAtSameMomentAs(source.createdAt) &&
    current.expiresAt.isAtSameMomentAs(source.expiresAt) &&
    shouldAutoRepublish(current, source.ownerId, now);

/// Fresh expiry for a republished recurring listing: same lifetime
/// the owner picked, counted from now.
DateTime republishedExpiry(RequestModel r, DateTime now) =>
    now.add(Duration(days: r.repeatDays > 0 ? r.repeatDays : 30));

/// Connections filter buckets: Active (chatting/selected),
/// Waiting (interest pending or waitlisted), Finished (done or
/// ended). Unknown statuses count as finished so they never hide
/// in a bucket the user cannot reach.
String connectionBucket(String status, {RequestModel? listing}) =>
    switch (status) {
      ApplicationStatus.active when listing?.isEndedGroup == true => 'finished',
      ApplicationStatus.chatting ||
      ApplicationStatus.active =>
        ApplicationStatus.active,
      ApplicationStatus.pending || ApplicationStatus.waitlisted => 'waiting',
      _ => 'finished',
    };

/// Groups applications by listing id, preserving first-seen order
/// of listings and row order inside each group.
Map<String, List<T>> groupByListing<T>(
  List<T> items,
  String Function(T) listingIdOf,
) {
  final groups = <String, List<T>>{};
  for (final item in items) {
    groups.putIfAbsent(listingIdOf(item), () => []).add(item);
  }
  return groups;
}

/// Status -> count within one listing group, for the collapsed
/// header summary ("2 Bekliyor · 1 Görüşülüyor").
Map<String, int> statusCounts<T>(
  List<T> items,
  String Function(T) statusOf,
) {
  final counts = <String, int>{};
  for (final item in items) {
    counts.update(statusOf(item), (v) => v + 1, ifAbsent: () => 1);
  }
  return counts;
}

/// Correct profile counters from the applications the user is part
/// of. Interests = own applications that are still live or were
/// completed (withdrawn/rejected/not-selected/removed do not
/// count as current interests). Helps = completed connections
/// where the user actually helped: as applicant on someone else's
/// listing, or as owner who selected/completed a participant.
/// [storedHelpGiven] is only a fallback when no application data
/// is available at all (e.g. seed/demo profile counters).
({int interests, int helps}) profileStats<T>(
  List<T> applications, {
  required String uid,
  required String Function(T) applicantIdOf,
  required String Function(T) ownerIdOf,
  required String Function(T) statusOf,
  int storedHelpGiven = 0,
}) {
  var interests = 0;
  var helps = 0;
  var sawAny = false;
  for (final a in applications) {
    final mine = applicantIdOf(a) == uid;
    final owned = ownerIdOf(a) == uid;
    if (!mine && !owned) continue;
    sawAny = true;
    if (mine && countsAsInterest(statusOf(a))) interests++;
    if (statusOf(a) == 'completed' && (mine || owned)) helps++;
  }
  return (
    interests: interests,
    helps: sawAny ? helps : storedHelpGiven,
  );
}

bool countsAsInterest(String status) => const {
      ApplicationStatus.pending,
      ApplicationStatus.chatting,
      ApplicationStatus.waitlisted,
      ApplicationStatus.active,
      ApplicationStatus.completed,
    }.contains(status);
