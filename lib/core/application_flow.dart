/// Pure status-transition helpers for the selection flow, shared by
/// UI and tests. Firestore rules enforce the same transitions
/// server-side; these only decide which buttons to show.
library;

import 'status.dart';

const kOpenInterestStatuses = [ApplicationStatus.pending, ApplicationStatus.chatting, ApplicationStatus.waitlisted];

bool canWithdraw(String status) =>
    kOpenInterestStatuses.contains(status) || status == ApplicationStatus.active;

bool canReapply(String status) =>
    status == ApplicationStatus.withdrawn ||
    status == ApplicationStatus.rejected ||
    status == ApplicationStatus.notSelected ||
    status == ApplicationStatus.removed;

bool isChatWritable(String status) =>
    status == ApplicationStatus.chatting || status == ApplicationStatus.active || status == 'completed';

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
