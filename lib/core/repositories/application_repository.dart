import '../models/application_model.dart';

abstract class ApplicationRepository {
  /// Resolve a notification even when the thread predates the loaded pages.
  Future<ApplicationModel?> getApplication(String id, String uid);

  /// Applications where [uid] is a party (applicant or listing owner).
  /// Scoped queries are required: Firestore rules only allow party reads,
  /// so an unscoped collection query would be denied outright.
  Stream<List<ApplicationModel>> watchApplications(String uid,
      {String? focusId, bool requireConfirmation = false});

  /// Cursor pagination over the two party queries (see
  /// pagination.dart): [watchApplications] streams the live first
  /// page per side, [loadMoreApplications] fetches older pages
  /// into the same stream.
  bool get hasMoreApplications;
  Future<void> loadMoreApplications(String uid);
  void refreshApplications();

  /// True when a new/reopened interest was recorded (notify owner);
  /// false when an active interest already existed (no duplicate).
  Future<bool> apply({
    required String requestId,
    required String ownerId,
    required String applicantId,
    bool waitlist = false,
    String intro = '',
  });
  Future<void> setStatus(String applicationId, String status);

  /// Completed-connection chat archive reopen flow. Requesting
  /// is rate-limited client-side and cooldown-enforced in rules;
  /// only the other party may accept/decline.
  Future<void> requestChatReopen(String applicationId, String uid);
  Future<void> respondChatReopen(String applicationId, String uid,
      {required bool accept});

  /// Deletes the archive from [uid]'s own view only; the other
  /// party keeps their copy.
  Future<void> hideChatArchive(String applicationId, String uid);
}
