import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../geo.dart';
import '../models/user_model.dart';
import 'user_repository.dart';

class UserRepositoryImpl implements UserRepository {
  final _db = FirebaseFirestore.instance;

  @override
  Future<UserModel?> getUser(String uid) async {
    final doc = await _db.collection('users').doc(uid).get();
    if (!doc.exists) return null;
    final data = Map<String, dynamic>.from(doc.data() ?? {});
    // Email lives in the owner-only private subdoc; merge it back when
    // readable (own profile). Legacy docs may still carry it inline.
    try {
      final priv = await _db
          .collection('users')
          .doc(uid)
          .collection('private')
          .doc('contact')
          .get();
      final email = priv.data()?['email'];
      if (email is String && email.isNotEmpty) data['email'] = email;
    } catch (_) {}
    return UserModel.fromJson(data, uid: uid);
  }

  @override
  Future<String> getDisplayName(String uid) async {
    if (uid.isEmpty) return '';
    final doc = await _db.collection('users').doc(uid).get();
    final name = doc.data()?['name'];
    return name is String ? name : '';
  }

  @override
  Future<void> saveUser(UserModel user) async {
    // toJson omits an empty referralSource, so a profile save can
    // never erase the signup tag (rules also pin it once set).
    final publicData = user.toJson()
      ..remove('uid')
      ..remove('email')
      // Verified state comes from Auth, never from client input;
      // rules also pin it to the ID-token claim.
      ..['emailVerified'] =
          FirebaseAuth.instance.currentUser?.emailVerified ?? false
      ..['latitude'] = approximateCoordinateOrNull(user.latitude)
      ..['longitude'] = approximateCoordinateOrNull(user.longitude);
    await _db
        .collection('users')
        .doc(user.uid)
        .set(publicData, SetOptions(merge: true));
    if (user.email.isNotEmpty) {
      await _db
          .collection('users')
          .doc(user.uid)
          .collection('private')
          .doc('contact')
          .set({'email': user.email}, SetOptions(merge: true));
    }
    if (user.name.trim().isNotEmpty) {
      await _syncAuthDisplayName(user);
      await _propagateName(user.uid, user.name.trim());
    }
  }

  /// Future writes stamp the name from Firebase Auth
  /// (displayName) in several places \u2014 new listings, chat
  /// senderName, notification actorName \u2014 so a profile rename
  /// must update Auth too, not only the Firestore profile.
  Future<void> _syncAuthDisplayName(UserModel user) async {
    try {
      final current = FirebaseAuth.instance.currentUser;
      if (current != null &&
          current.uid == user.uid &&
          current.displayName != user.name.trim()) {
        await current.updateDisplayName(user.name.trim());
      }
    } catch (_) {
      // Best effort: live name resolution reads the Firestore
      // profile, so display stays correct even if this fails.
    }
  }

  /// Rewrites the denormalized ownerName on the user's listings
  /// and communities. Runs on every profile save (not only when
  /// the name changed in this edit) so copies left stale by
  /// older app versions heal themselves. Per-document updates
  /// with individual failure tolerance: one legacy document the
  /// rules reject must not block the rest. Message/notification
  /// snapshots in other people's collections cannot be rewritten
  /// (rules), those surfaces resolve the live profile name.
  Future<void> _propagateName(String uid, String name) async {
    Future<void> fix(Query<Map<String, dynamic>> query) async {
      try {
        final snap = await query.get();
        await Future.wait(snap.docs
            .where((d) => d.data()['ownerName'] != name)
            .map((d) async {
          try {
            await d.reference.update({'ownerName': name});
          } catch (_) {}
        }));
      } catch (_) {}
    }

    await Future.wait([
      fix(_db.collection('requests').where('ownerId', isEqualTo: uid)),
      fix(_db.collection('communities').where('ownerId', isEqualTo: uid)),
    ]);
  }
}
