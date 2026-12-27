import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../application_flow.dart';
import '../status.dart';
import '../models/application_model.dart';
import 'application_repository.dart';

class ApplicationRepositoryImpl implements ApplicationRepository {
  final _db = FirebaseFirestore.instance;

  @override
  Stream<List<ApplicationModel>> watchApplications(String uid) {
    if (uid.isEmpty) return Stream.value(const []);
    // Two party-scoped queries merged client-side; rules deny unscoped
    // reads, and Firestore has no OR across fields in one query here.
    final controller = StreamController<List<ApplicationModel>>();
    final byId = <String, ApplicationModel>{};
    final subs = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
    // Wait for both party queries before the first emission: a
    // partial first list flickered connections and made `.first`
    // consumers (notification routing) miss the other side.
    var pending = 2;

    void emit() {
      if (pending > 0) return;
      final list = byId.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (!controller.isClosed) controller.add(list);
    }

    for (final field in ['applicantId', 'ownerId']) {
      var answered = false;
      void answer() {
        if (!answered) {
          answered = true;
          pending--;
        }
      }

      subs.add(
        _db
            .collection('applications')
            .where(field, isEqualTo: uid)
            .orderBy('createdAt', descending: true)
            .limit(200)
            .snapshots()
            .listen(
          (snap) {
            for (final d in snap.docs) {
              byId[d.id] = ApplicationModel.fromJson(d.data(), id: d.id);
            }
            // Drop docs this query no longer returns (deleted/changed).
            final ids = snap.docs.map((d) => d.id).toSet();
            byId.removeWhere((id, app) =>
                (field == 'applicantId'
                    ? app.applicantId == uid
                    : app.ownerId == uid) &&
                !ids.contains(id) &&
                app.applicantId != app.ownerId);
            answer();
            emit();
          },
          onError: (Object e) {
            answer();
            controller.addError(e);
            emit();
          },
        ),
      );
    }
    controller.onCancel = () async {
      for (final s in subs) {
        await s.cancel();
      }
    };
    return controller.stream;
  }

  @override
  Future<bool> apply({
    required String requestId,
    required String ownerId,
    required String applicantId,
    bool waitlist = false,
    String intro = '',
  }) async {
    // Deterministic id (also enforced by Firestore rules) prevents
    // duplicate applications for the same listing + applicant.
    final doc = _db.collection('applications').doc('${requestId}_$applicantId');
    // Probe for a previous (withdrawn/rejected/not-selected/removed)
    // application. If the
    // probe itself is denied (older rules denied reading a missing
    // doc), fall through to create — create rules still enforce
    // ownership, listing state and blocks.
    DocumentSnapshot<Map<String, dynamic>>? existing;
    try {
      existing = await doc.get();
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
    }
    if (existing != null && existing.exists) {
      // Re-apply after withdraw/reject/not-selected reopens the
      // same deterministic application instead of duplicating it.
      final status = (existing.data()?['status'] ?? '').toString();
      if (status == ApplicationStatus.withdrawn ||
          status == ApplicationStatus.rejected ||
          status == ApplicationStatus.notSelected ||
          status == ApplicationStatus.removed) {
        await doc.update({
          'status': waitlist ? ApplicationStatus.waitlisted : ApplicationStatus.pending,
          'intro': intro.trim(),
        });
        return true;
      }
      // Already pending/chatting/active: duplicate tap, no new
      // interest and no second owner notification.
      return false;
    }
    final application = ApplicationModel(
      id: doc.id,
      requestId: requestId,
      ownerId: ownerId,
      applicantId: applicantId,
      status: waitlist ? ApplicationStatus.waitlisted : ApplicationStatus.pending,
      intro: intro.trim(),
    );
    await doc.set(application.toJson()
      ..remove('id')
      // Server timestamp the client cannot forge (rules require
      // createdAtTs == request.time on create, immutable after).
      ..['createdAtTs'] = FieldValue.serverTimestamp());
    return true;
  }

  /// Status transitions that touch the listing's participant list
  /// (select / remove / withdraw / complete) run as one Firestore
  /// transaction over the application + listing documents: the
  /// capacity check reads the live participants list inside the
  /// transaction, so two concurrent selections for the last spot
  /// cannot both commit (the loser retries, sees the listing full
  /// and throws [CapacityFullException]). Rules independently cap
  /// participants at capacity + 1 and require added participants
  /// to hold a real application.
  @override
  Future<void> setStatus(String applicationId, String status) async {
    final ref = _db.collection('applications').doc(applicationId);
    const transactional = {ApplicationStatus.active, ApplicationStatus.removed, ApplicationStatus.withdrawn, 'completed'};
    if (!transactional.contains(status)) {
      await ref.update({'status': status});
      return;
    }
    await _db.runTransaction((txn) async {
      final appSnap = await txn.get(ref);
      final app = appSnap.data();
      if (app == null) throw StateError('application-missing');
      final requestId = app['requestId'] as String;
      final applicantId = app['applicantId'] as String;
      final listingRef = _db.collection('requests').doc(requestId);
      final listingSnap = await txn.get(listingRef);
      final listing = listingSnap.data();
      final participants = ((listing?['participants'] as List<dynamic>?) ??
              const [])
          .map((e) => e.toString())
          .toList();
      final ownerId = (listing?['ownerId'] ?? app['ownerId']).toString();
      final capacity = (listing?['capacity'] as num?)?.toInt() ?? 1;

      if (status == ApplicationStatus.active) {
        if (!canSelectInto(
          participants: participants,
          ownerId: ownerId,
          capacity: capacity,
          applicantId: applicantId,
        )) {
          throw const CapacityFullException();
        }
        txn.update(ref, {'status': status});
        if (listing != null && !participants.contains(applicantId)) {
          txn.update(listingRef, {
            'participants': [...participants, applicantId],
          });
        }
        return;
      }
      txn.update(ref, {'status': status});
      if (listing == null) return;
      if ((status == ApplicationStatus.removed || status == ApplicationStatus.withdrawn) &&
          participants.contains(applicantId)) {
        // Only touch the listing when the applicant actually holds
        // a spot: a no-op participants write by a non-participant
        // withdrawer would be denied by rules and fail the txn.
        txn.update(listingRef, {
          'participants':
              participants.where((p) => p != applicantId).toList(),
        });
      }
      if (status == 'completed' && capacity <= 1) {
        // One-to-one completion closes the listing atomically with
        // the connection (group events close separately once every
        // participant is resolved).
        txn.update(listingRef, {'status': 'completed'});
      }
    });
  }

  @override
  Future<void> setRsvp(String applicationId, String rsvp) async {
    await _db.collection('applications').doc(applicationId).update({'rsvp': rsvp});
  }
}