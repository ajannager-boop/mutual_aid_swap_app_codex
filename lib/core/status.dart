/// Stored status/kind strings, in one place.
///
/// These values are persisted in Firestore and matched in
/// firestore.rules, so they must never change spelling — the
/// constants exist so a typo is a compile error instead of a
/// silently-dead comparison.
abstract final class ApplicationStatus {
  static const pending = 'pending';
  static const chatting = 'chatting';
  static const waitlisted = 'waitlisted';
  static const active = 'active';
  static const notSelected = 'not_selected';
  static const rejected = 'rejected';
  static const removed = 'removed';
  static const withdrawn = 'withdrawn';
  static const completed = 'completed';

  /// Statuses where the 1:1 chat is writable without a reopen.
  /// Completed connections are a read-only archive until a
  /// reopen request is accepted (see ChatReopenState).
  static const chatWritable = [chatting, active];
}

/// Reopen state of a completed connection's chat archive,
/// stored on the application document. '' (absent on legacy
/// docs) means archived/read-only.
abstract final class ChatReopenState {
  static const none = '';
  static const requested = 'requested';
  static const declined = 'declined';
  static const open = 'open';
}

abstract final class ListingStatus {
  static const open = 'open';
  static const closed = 'closed';
  static const cancelled = 'cancelled';
  static const completed = 'completed';
  static const expired = 'expired';
}

abstract final class ReportStatus {
  static const open = 'open';
  static const reviewed = 'reviewed';
  static const dismissed = 'dismissed';
}

abstract final class MessageKind {
  static const text = 'text';
  static const photo = 'photo';
  static const file = 'file';
}
