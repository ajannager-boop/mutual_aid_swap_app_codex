/// Pure status-transition helpers for the selection flow, shared by
/// UI and tests. Firestore rules enforce the same transitions
/// server-side; these only decide which buttons to show.
library;

import 'status.dart';

const kOpenInterestStatuses = [
  ApplicationStatus.pending,
  ApplicationStatus.chatting,
  ApplicationStatus.waitlisted
];

bool canWithdraw(String status) =>
    kOpenInterestStatuses.contains(status) ||
    status == ApplicationStatus.active;

bool canReapply(String status) =>
    status == ApplicationStatus.withdrawn ||
    status == ApplicationStatus.rejected ||
    status == ApplicationStatus.notSelected ||
    status == ApplicationStatus.removed;

bool isChatWritable(String status, [String chatReopenState = '']) =>
    status == ApplicationStatus.chatting ||
    status == ApplicationStatus.active ||
    (status == ApplicationStatus.completed &&
        chatReopenState == ChatReopenState.open);

/// A completed connection whose chat has not been reopened is a
/// read-only archive.
bool isChatArchive(String status, [String chatReopenState = '']) =>
    status == ApplicationStatus.completed &&
    chatReopenState != ChatReopenState.open;

/// After a decline, either party may ask again only once the
/// cooldown passed (rules enforce the same 7 days server-side).
const kChatReopenCooldown = Duration(days: 7);

bool canRequestChatReopen({
  required String status,
  required String chatReopenState,
  DateTime? requestedAt,
  DateTime? now,
}) {
  if (status != ApplicationStatus.completed) return false;
  if (chatReopenState == ChatReopenState.none) return true;
  if (chatReopenState != ChatReopenState.declined) return false;
  if (requestedAt == null) return true;
  return (now ?? DateTime.now()).isAfter(requestedAt.add(kChatReopenCooldown));
}

/// Statuses that end when a listing closes/expires without them.
bool endsOnListingClose(String status) =>
    kOpenInterestStatuses.contains(status);

/// Whether [applicantId] can still be selected into a listing whose
/// current [participants] (owner + accepted) and [capacity] are
/// known. Used inside the selection transaction so the capacity
/// check and the status/participants writes commit atomically;
/// Firestore rules independently cap participants at capacity + 1.
bool canSelectInto({
  required List<String> participants,
  required String ownerId,
  required int capacity,
  required String applicantId,
}) {
  if (participants.contains(applicantId)) return true;
  if (capacity == 0) return true; // unlimited offer
  final accepted = participants.where((p) => p != ownerId).length;
  return accepted < capacity;
}

/// Thrown by the selection transaction when the last spot was taken
/// concurrently; UI shows the "group full" message.
class CapacityFullException implements Exception {
  const CapacityFullException();
  @override
  String toString() => 'CapacityFullException';
}

/// Owner follow-up transitions never affect selected or withdrawn people.
enum InterestUpdate {
  waitlist,
  close;

  String get status => this == waitlist
      ? ApplicationStatus.waitlisted
      : ApplicationStatus.notSelected;
  bool appliesTo(String current) =>
      current == ApplicationStatus.pending ||
      current == ApplicationStatus.chatting ||
      (this == close && current == ApplicationStatus.waitlisted);
  bool allowed({required String listingStatus, required bool full}) =>
      this == waitlist
          ? listingStatus == 'open' && full
          : listingStatus == 'closed' ||
              listingStatus == 'cancelled' ||
              listingStatus == 'completed' ||
              listingStatus == 'expired';
}
