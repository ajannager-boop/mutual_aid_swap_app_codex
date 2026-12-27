import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';
import '../demo/demo_store.dart';
import '../firestore_paging.dart';
import '../google_sign_in_config.dart';
import '../models/user_model.dart';
import 'auth_repository.dart';
import 'community_repository.dart';

class AuthRepositoryImpl implements AuthRepository {
  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;

  @override
  Future<UserModel> signIn(String email, String password) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return _ensureUserDoc(cred.user!);
  }

  @override
  Future<UserModel> signUp(String email, String password, String name,
      {String referralSource = ''}) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    await cred.user!.updateDisplayName(name);
    try {
      await cred.user!.sendEmailVerification();
    } catch (_) {}
    final user = UserModel(
      uid: cred.user!.uid,
      name: name,
      email: email.trim(),
      referralSource: referralSource.isNotEmpty
          ? referralSource
          : DemoStore.instance.pendingReferral,
    );
    DemoStore.instance.setPendingReferral('');
    try {
      await _writeUserDoc(user);
    } catch (_) {}
    return user;
  }

  @override
  @override
  Future<void> sendEmailVerification() async {
    await _auth.currentUser?.sendEmailVerification();
  }

  @override
  Future<bool> reloadEmailVerified() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    await user.reload();
    final verified = _auth.currentUser?.emailVerified ?? false;
    if (verified) {
      try {
        await _db
            .collection('users')
            .doc(user.uid)
            .set({'emailVerified': true}, SetOptions(merge: true));
      } catch (_) {}
    }
    return verified;
  }

  @override
  Future<UserModel?> signInWithGoogle() async {
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile');
      final cred = await _auth.signInWithPopup(provider);
      return _ensureUserDoc(cred.user!);
    }
    if (googleWebClientId.isEmpty) {
      throw FirebaseAuthException(code: 'google-not-configured');
    }
    final google = GoogleSignIn(
      scopes: const ['email', 'profile'],
      serverClientId: googleWebClientId,
    );
    final account = await google.signIn();
    if (account == null) return null;
    final auth = await account.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: auth.accessToken,
      idToken: auth.idToken,
    );
    final cred = await _auth.signInWithCredential(credential);
    return _ensureUserDoc(cred.user!);
  }

  @override
  Future<void> deleteAccount() async {
    final user = _auth.currentUser;
    if (user == null) return;
    final uid = user.uid;
    // Firebase only deletes accounts with a recent sign-in. Check
    // first so we never erase the data and then fail on the account.
    final lastSignIn = user.metadata.lastSignInTime;
    if (lastSignIn == null ||
        DateTime.now().difference(lastSignIn) > const Duration(minutes: 5)) {
      throw FirebaseAuthException(code: 'requires-recent-login');
    }

    // Best-effort orphan cleanup: each step is isolated so one
    // denied query (e.g. messages under an application that is not
    // in a chat status, which rules make unreadable) cannot abort
    // the whole deletion half-way. Critical steps (own listings,
    // applications, profile) still throw so the user can retry
    // while the account exists; the rest is documented residue in
    // docs/SECURITY_NOTES.md (counterparty messages, ratings about
    // the user, reports about the user, block entries naming the
    // uid in other users' private lists).
    Future<void> bestEffort(Future<void> Function() step) async {
      try {
        await step();
      } catch (_) {}
    }

    Future<void> deleteDocs(
        Iterable<DocumentReference<Map<String, dynamic>>> refs) async {
      var batch = _db.batch();
      var count = 0;
      for (final ref in refs) {
        batch.delete(ref);
        if (++count == 400) {
          await batch.commit();
          batch = _db.batch();
          count = 0;
        }
      }
      if (count > 0) await batch.commit();
    }

    Future<void> deleteQuery(Query<Map<String, dynamic>> query) async {
      final docs = await pagedDocs(query);
      await deleteDocs(docs.map((d) => d.reference));
    }

    // Own sent messages plus their chat-photo bytes. Querying a
    // thread rules make unreadable (non-chat status) throws; the
    // caller isolates that per thread.
    Future<void> deleteOwnMessages(
        CollectionReference<Map<String, dynamic>> messages) async {
      final docs = await pagedDocs(messages.where('senderId', isEqualTo: uid));
      await deleteDocs(docs
          .where((d) => d.data()['kind'] == 'photo')
          .map((d) => _db.collection('chatPhotos').doc(d.id)));
      await deleteDocs(docs
          .where((d) => d.data()['kind'] == 'file')
          .map((d) => _db.collection('chatFiles').doc(d.id)));
      await deleteDocs(docs.map((d) => d.reference));
    }

    // Gather everything first; ids are needed for the deterministic
    // notification cleanup after the source docs are gone.
    final ownListings = await pagedDocs(
        _db.collection('requests').where('ownerId', isEqualTo: uid));
    final appsById = <String, Map<String, dynamic>>{};
    for (final field in ['applicantId', 'ownerId']) {
      final apps = await pagedDocs(
          _db.collection('applications').where(field, isEqualTo: uid));
      for (final app in apps) {
        appsById[app.id] = app.data();
      }
    }
    // Joined listings via own applications, fetched one by one.
    // A participants arrayContains query is not provable under
    // the split list rules (public / legacy / own / community),
    // so it is denied wholesale and used to abort the entire
    // deletion before anything was erased (live catch
    // 2026-12-27). A doc that is no longer readable (e.g.
    // community-only after leaving) is skipped best-effort.
    final ownIds = ownListings.map((d) => d.id).toSet();
    final joinedIds = <String>{
      for (final app in appsById.values)
        if (app['applicantId'] == uid) (app['requestId'] ?? '').toString(),
    }..removeWhere((id) => id.isEmpty || ownIds.contains(id));
    final joined = <DocumentSnapshot<Map<String, dynamic>>>[];
    for (final id in joinedIds) {
      try {
        final doc = await _db.collection('requests').doc(id).get();
        if (doc.exists) {
          joined.add(doc);
        }
      } catch (_) {}
    }

    // Own group messages everywhere: own groups and joined groups.
    for (final listing in [...ownListings, ...joined]) {
      await bestEffort(() =>
          deleteOwnMessages(listing.reference.collection('groupMessages')));
    }
    // Own 1:1 messages in every application thread.
    for (final appId in appsById.keys) {
      await bestEffort(() => deleteOwnMessages(
          _db.collection('applications').doc(appId).collection('messages')));
    }
    // Leave other people's groups (participants self-removal).
    for (final listing in joined) {
      if (listing.data()?['ownerId'] == uid) continue;
      await bestEffort(() => listing.reference.update({
            'participants': FieldValue.arrayRemove([uid]),
          }));
    }
    // Notifications sent to others: deterministic ids only, and
    // rules let the actor retract their own notices. Day-stamped
    // ids are swept for the last 30 days; deleting a missing doc
    // is a no-op. Legacy random-id notices cannot be found.
    await bestEffort(() async {
      final refs = <DocumentReference<Map<String, dynamic>>>[];
      DocumentReference<Map<String, dynamic>> inbox(
              String recipient, String id) =>
          _db
              .collection('users')
              .doc(recipient)
              .collection('notifications')
              .doc(id);
      String stamp(DateTime d) =>
          '${d.year}${d.month.toString().padLeft(2, '0')}'
          '${d.day.toString().padLeft(2, '0')}';
      final days = [
        for (var i = 0; i < 30; i++)
          stamp(DateTime.now().subtract(Duration(days: i))),
      ];
      for (final entry in appsById.entries) {
        final app = entry.value;
        final other =
            (app['ownerId'] == uid ? app['applicantId'] : app['ownerId'])
                .toString();
        final requestId = (app['requestId'] ?? '').toString();
        if (app['applicantId'] == uid) {
          refs.add(inbox(other, 'interest_${requestId}_$uid'));
        }
        for (final day in days) {
          refs.add(inbox(other, 'msg_${entry.key}_${other}_$day'));
          for (final type in const [
            'application_accepted',
            'application_rejected',
            'chat_started',
            'not_selected',
            'spot_opened',
            'participant_removed',
            'applicant_withdrawn',
            'message_received',
            'help_completed',
            'event_completed',
            'listing_closed',
          ]) {
            refs.add(inbox(other, '${type}_${entry.key}_${uid}_$day'));
          }
        }
      }
      for (final listing in [...ownListings, ...joined]) {
        final participants =
            ((listing.data()?['participants'] as List<dynamic>?) ?? const [])
                .map((e) => e.toString())
                .where((p) => p != uid);
        for (final participant in participants) {
          for (final day in days) {
            refs.add(
                inbox(participant, 'gm_${listing.id}_${participant}_$day'));
            refs.add(
                inbox(participant, 'group_message_${listing.id}_${uid}_$day'));
            refs.add(inbox(
                participant, 'event_cancelled_${listing.id}_${uid}_$day'));
          }
        }
      }
      await deleteDocs(refs);
    });
    // Reports filed by this user (rules allow the reporter to list
    // and delete their own). Reports about the user stay.
    await bestEffort(() => deleteQuery(
        _db.collection('reports').where('reporterId', isEqualTo: uid)));
    // Ratings given.
    await bestEffort(() => deleteQuery(
        _db.collection('ratings').where('fromUid', isEqualTo: uid)));

    // Own listings with photo docs (critical: retryable on failure).
    await deleteDocs(ownListings
        .where((d) => d.data()['hasPhoto'] == true)
        .map((d) => _db.collection('listingPhotos').doc(d.id)));
    await deleteDocs(ownListings.map((d) => d.reference));
    // Applications on both sides (critical). Counterparty messages
    // in the threads stay orphaned under the deleted application,
    // which rules make unreadable; see docs/SECURITY_NOTES.md.
    await deleteDocs(
        appsById.keys.map((id) => _db.collection('applications').doc(id)));
    // Own presence docs in chat threads (typing/read state).
    await bestEffort(() async {
      final refs = <DocumentReference<Map<String, dynamic>>>[
        for (final appId in appsById.keys)
          _db
              .collection('applications')
              .doc(appId)
              .collection('presence')
              .doc(uid),
        for (final listing in [...ownListings, ...joined])
          listing.reference.collection('groupPresence').doc(uid),
      ];
      await deleteDocs(refs);
    });
    // Communities: delete own chat messages, announcements and
    // join requests, and leave other people's communities, so no
    // membership or pending approval outlives the account.
    // Owned communities are handed to the longest-standing
    // moderator/member (members notified, invite/chat/pending
    // requests survive) or deleted when the owner was the only
    // member -- never left owned by an erased account. Owned
    // communities are queried by ownerId as well as membership:
    // a legacy owner may not be seeded in memberIds.
    await bestEffort(() async {
      final byId = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
      for (final query in [
        _db.collection('communities').where('memberIds', arrayContains: uid),
        _db.collection('communities').where('ownerId', isEqualTo: uid),
      ]) {
        for (final doc in await pagedDocs(query)) {
          byId[doc.id] = doc;
        }
      }
      for (final community in byId.values) {
        await bestEffort(() =>
            deleteOwnMessages(community.reference.collection('messages')));
        await bestEffort(() => deleteQuery(community.reference
            .collection('announcements')
            .where('authorId', isEqualTo: uid)));
        await bestEffort(() =>
            community.reference.collection('joinRequests').doc(uid).delete());
        if (community.data()['ownerId'] == uid) {
          await bestEffort(() async {
            await CommunityRepositoryImpl().handleOwnerAccountDeletion(
              communityId: community.id,
              ownerId: uid,
              ownerName: user.displayName ?? '',
            );
          });
        } else {
          await bestEffort(() => community.reference.update({
                'memberIds': FieldValue.arrayRemove([uid]),
                'moderatorIds': FieldValue.arrayRemove([uid]),
              }));
        }
      }
    });
    // Profile subcollections and the profile (critical).
    final userDoc = _db.collection('users').doc(uid);
    for (final sub in accountDeletionSubcollections) {
      await deleteQuery(userDoc.collection(sub));
    }
    await userDoc.delete();
    if (!kIsWeb) {
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}
    }
    await user.delete();
  }

  @override
  Future<void> resetPassword(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  @override
  Future<void> changePassword(
      String currentPassword, String newPassword) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      throw StateError('not-signed-in');
    }
    final hasPassword =
        user.providerData.any((p) => p.providerId == 'password');
    if (!hasPassword) throw StateError('google-only');
    final credential = EmailAuthProvider.credential(
        email: user.email!, password: currentPassword);
    await user.reauthenticateWithCredential(credential);
    await user.updatePassword(newPassword);
  }

  @override
  Future<void> logout() async {
    // Block mirror belongs to the signed-out account; clear it so
    // the next account on this device starts clean.
    DemoStore.instance.setBlockOwner('');
    if (!kIsWeb) {
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}
    }
    await _auth.signOut();
  }

  @override
  Future<UserModel?> getCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    return _ensureUserDoc(user);
  }

  Future<UserModel> _ensureUserDoc(User user) async {
    try {
      final doc = await _db.collection('users').doc(user.uid).get();
      if (doc.exists) {
        final model = UserModel.fromJson(doc.data() ?? {}, uid: user.uid);
        if (model.emailVerified != user.emailVerified) {
          try {
            await _db.collection('users').doc(user.uid).set(
                {'emailVerified': user.emailVerified}, SetOptions(merge: true));
          } catch (_) {}
          return model.copyWith(emailVerified: user.emailVerified);
        }
        return model;
      }
    } catch (_) {}
    final model = UserModel(
      uid: user.uid,
      name: user.displayName ?? user.email?.split('@').first ?? 'Kullanıcı',
      email: user.email ?? '',
      emailVerified: user.emailVerified,
      referralSource: DemoStore.instance.pendingReferral,
    );
    DemoStore.instance.setPendingReferral('');
    try {
      await _writeUserDoc(model);
    } catch (_) {}
    return model;
  }

  /// Public profile doc never contains email; contact data goes to the
  /// owner-only private subdoc (see firestore.rules).
  Future<void> _writeUserDoc(UserModel user) async {
    final publicData = user.toJson()
      ..remove('uid')
      ..remove('email')
      ..['emailVerified'] = _auth.currentUser?.emailVerified ?? false
      // Server timestamp the client cannot forge (rules require
      // createdAtTs == request.time on profile create).
      ..['createdAtTs'] = FieldValue.serverTimestamp();
    await _db.collection('users').doc(user.uid).set(publicData);
    if (user.email.isNotEmpty) {
      await _db
          .collection('users')
          .doc(user.uid)
          .collection('private')
          .doc('contact')
          .set({'email': user.email});
    }
  }
}
