import 'package:shared_preferences/shared_preferences.dart';
import 'application_flow.dart';
import 'expiry_sweep.dart';
import 'models/application_model.dart';
import 'models/notification_model.dart';
import 'models/request_model.dart';
import 'repositories/application_repository.dart';
import 'repositories/notification_repository.dart';
import 'repositories/request_repository.dart';
import 'status.dart';

class InterestResult {
  final int changed;
  final bool incomplete;
  final Set<String> missedParticipants;
  bool get needsRetry => incomplete || missedParticipants.isNotEmpty;
  const InterestResult(this.changed,
      {this.incomplete = false, this.missedParticipants = const {}});
}

/// Primary decisions commit once. Retrying the remaining work always fetches
/// current candidates and never replays the primary decision.
class OwnerActions {
  final ApplicationRepository apps;
  final RequestRepository listings;
  final NotificationRepository notices;
  const OwnerActions(this.apps, this.listings, this.notices);

  Future<List<ApplicationModel>> forListing(RequestModel r) async {
    final rows = await apps
        .watchForListing(r.ownerId, r.id)
        .first
        .timeout(const Duration(seconds: 10));
    return rows
        .where((a) => a.ownerId == r.ownerId && a.requestId == r.id)
        .toList();
  }

  Future<void> notify(RequestModel r, ApplicationModel a, String type) async {
    try {
      await notices.notify(
          recipientId: a.applicantId,
          type: type,
          actorId: r.ownerId,
          actorName: r.ownerName,
          listingId: r.id,
          listingTitle: r.title,
          applicationId: a.id,
          dedupeKey:
              r.status == 'expired' && type == NotificationType.listingClosed
                  ? expiryClosedNoticeKey(a.id, r)
                  : null);
    } catch (_) {
      /* Delivery is best effort, independent of the committed status. */
    }
  }

  Future<InterestResult> select(RequestModel r, ApplicationModel app) async {
    if (app.ownerId != r.ownerId ||
        app.requestId != r.id ||
        !kOpenInterestStatuses.contains(app.status)) {
      throw StateError('invalid-selection');
    }
    await apps.setStatus(app.id, ApplicationStatus.active);
    await notify(r, app, NotificationType.applicationAccepted);
    return reconcile(r, InterestUpdate.waitlist);
  }

  Future<InterestResult> cancelEvent(RequestModel r) async {
    final rows = await forListing(r);
    final cancelled = await listings.cancelEvent(r);
    final recipients = <String>{
      ...cancelled.participants,
      for (final a in rows)
        if (a.status == ApplicationStatus.active) a.applicantId,
    }..removeAll(['', r.ownerId]);
    return retry(cancelled, InterestUpdate.close,
        InterestResult(0, incomplete: true, missedParticipants: recipients));
  }

  /// Never replay the cancellation. Retry just unconfirmed recipients and
  /// re-query applications only if their status changes were interrupted.
  Future<InterestResult> retry(
      RequestModel r, InterestUpdate update, InterestResult previous) async {
    final result = previous.incomplete
        ? await reconcile(r, update)
        : const InterestResult(0);
    final missed = <String>{};
    final ids = previous.missedParticipants.toList();
    for (var i = 0; i < ids.length; i += 8) {
      await Future.wait(ids.skip(i).take(8).map((uid) async {
        try {
          await notices.notify(
              recipientId: uid,
              type: NotificationType.eventCancelled,
              actorId: r.ownerId,
              actorName: r.ownerName,
              listingId: r.id,
              listingTitle: r.title,
              dedupeKey:
                  'cancelled_${r.id}_${r.createdAt.millisecondsSinceEpoch}');
        } catch (_) {
          missed.add(uid);
        }
      }));
    }
    return InterestResult(result.changed,
        incomplete: result.incomplete, missedParticipants: missed);
  }

  Future<InterestResult> close(RequestModel r) async {
    await listings.setStatus(r.id, 'closed');
    return reconcile(r, InterestUpdate.close);
  }

  /// Cache only completed end checks, scoped to this account and listing
  /// cycle. A visible pending row bypasses the cache. Recheck the next day
  /// even if an old client wrote an unexpected application after expiry.
  Future<InterestResult> resumeEnd(RequestModel r,
      {required DateTime now, required bool pendingVisible}) async {
    if (r.status != 'expired' && !r.isCancelled) return const InterestResult(0);
    final key = 'end_checks_v1_${r.ownerId}';
    final day =
        now.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    final stamp =
        '$day:${r.status}:${r.createdAt.microsecondsSinceEpoch}:${expiryNoticeKey(r)}';
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      if (!pendingVisible &&
          (prefs.getStringList(key) ?? const []).contains(stamp)) {
        return const InterestResult(0);
      }
    } catch (_) {
      // Storage is optional. Fall through to the authoritative check.
    }
    final result = await reconcile(r, InterestUpdate.close);
    if (!result.incomplete && prefs != null) {
      try {
        final prior = prefs.getStringList(key) ?? const <String>[];
        await prefs.setStringList(key, [
          stamp,
          ...prior.where((s) => s.startsWith('$day:') && s != stamp).take(255)
        ]);
      } catch (_) {
        // A storage error only means a future visit will check again.
      }
    }
    return result;
  }

  Future<InterestResult> reconcile(
      RequestModel r, InterestUpdate update) async {
    var changed = 0;
    try {
      final current =
          await listings.getRequest(r.id).timeout(const Duration(seconds: 10));
      if (current == null ||
          current.ownerId != r.ownerId ||
          !current.createdAt.isAtSameMomentAs(r.createdAt)) {
        return const InterestResult(0, incomplete: true);
      }
      if (!update.allowed(
          listingStatus: current.status, full: current.isFull)) {
        return const InterestResult(0);
      }
      final rows = (await forListing(current))
          .where((a) => update.appliesTo(a.status))
          .toList();
      // Keep transactions small. A failed batch leaves a retryable remainder.
      for (var i = 0; i < rows.length; i += 8) {
        final batch = rows.skip(i).take(8).toList();
        final committed = await apps.updateInterests(current, batch, update);
        changed += committed.length;
        await Future.wait(committed.map((a) => notify(
            current,
            a,
            update == InterestUpdate.waitlist
                ? NotificationType.notSelected
                : NotificationType.listingClosed)));
      }
      return InterestResult(changed);
    } catch (_) {
      return InterestResult(changed, incomplete: true);
    }
  }
}
