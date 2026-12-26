import '../models/user_model.dart';

/// Per-user subcollections under users/{uid} that account deletion
/// must erase (all owner-only in firestore.rules).
const accountDeletionSubcollections = [
  'private',
  'blocks',
  'notifications',
  'favorites',
  'readState',
  'savedSearches',
];

abstract class AuthRepository {
  Future<UserModel> signIn(String email, String password);
  Future<UserModel> signUp(String email, String password, String name,
      {String referralSource = ''});

  /// Null when the user cancels the Google account picker.
  Future<UserModel?> signInWithGoogle();
  Future<void> resetPassword(String email);

  /// Changes the password after re-authenticating with the current
  /// one. Throws FirebaseAuthException on a wrong current password
  /// or weak new password; StateError('google-only') when the
  /// account has no password provider.
  Future<void> changePassword(String currentPassword, String newPassword);
  Future<void> logout();
  Future<UserModel?> getCurrentUser();
  Future<void> sendEmailVerification();
  Future<bool> reloadEmailVerified();

  /// Permanently deletes the account and the user's own data.
  /// Throws FirebaseAuthException 'requires-recent-login' when the
  /// session is too old, before deleting anything.
  Future<void> deleteAccount();
}
