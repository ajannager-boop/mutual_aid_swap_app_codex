import '../models/user_model.dart';

abstract class UserRepository {
  Future<UserModel?> getUser(String uid);

  /// Current profile display name for [uid], '' when unknown.
  /// Lightweight (no private-contact read) so list surfaces can
  /// resolve live names instead of stale denormalized copies.
  Future<String> getDisplayName(String uid);

  /// Saves the profile and propagates a name change to the
  /// denormalized copies this user owns (listings, communities),
  /// so old listings never keep showing the previous name.
  Future<void> saveUser(UserModel user);
}
