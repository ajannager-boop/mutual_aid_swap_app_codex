import 'models/request_model.dart';

/// Client-side expiry sweep (known-risk fix 2026-12-27).
///
/// There is no server scheduler on the Spark plan, so an expired
/// listing used to stay `status: open` until its owner next opened
/// the app. Now any signed-in user whose client encounters an
/// expired listing (home feed, community page, saved-search check)
/// flips it to `expired`. Firestore rules allow exactly that one
/// transition — status only, open -> expired, only after the
/// stored expiry instant (`expiresAtTs`) has passed — so a
/// stranger cannot close, edit or prematurely expire a listing.
///
/// Residual, by design: a listing nobody ever views stays `open`
/// in storage. It is still hidden everywhere by the client date
/// filter (`isOpen && !isExpired`), and the first person to
/// encounter it sweeps it. Weekly-recurring listings are never
/// swept by others: only the owner republishes them, so a
/// stranger cannot kill a recurring offer before the owner opens
/// the app. Legacy listings without `expiresAtTs` (created before
/// the field existed) can only be swept by their owner until the
/// owner's client backfills the field on feed load.
bool isSweepableExpired(RequestModel listing, DateTime now) =>
    listing.isOpen &&
    !listing.repeatWeekly &&
    listing.expiresAt.isBefore(now);

/// Expired listings in [listings] worth a sweep attempt, oldest
/// expiry first, capped so one feed emission cannot fan out an
/// unbounded write burst. [alreadyTried] holds listing ids this
/// session already attempted (success removes them from the open
/// set anyway; failure — e.g. a legacy listing without
/// `expiresAtTs` — must not retry on every emission).
List<RequestModel> sweepCandidates(
  Iterable<RequestModel> listings,
  DateTime now, {
  required Set<String> alreadyTried,
  int cap = 20,
}) {
  final out = listings
      .where((r) =>
          isSweepableExpired(r, now) && !alreadyTried.contains(r.id))
      .toList()
    ..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
  return out.length <= cap ? out : out.sublist(0, cap);
}

/// Deterministic dedupe id for the owner's expiry notice. Owner
/// self-notice and stranger sweep use the same id, so whoever
/// gets there first wins and the owner is told exactly once.
/// Rules pin the id shape for non-owner senders, so the notice
/// cannot be re-sent under random ids.
String expiryNoticeKey(RequestModel listing) =>
    'exp_${listing.id}_${listing.expiresAt.millisecondsSinceEpoch}';

/// Deterministic dedupe id for an applicant's "interest ended"
/// notice. The owner flow and the applicant's own next-open flow
/// share the id, so the applicant is told exactly once whoever
/// ends the interest first.
String expiryClosedNoticeKey(String applicationId, RequestModel listing) =>
    'closed_${applicationId}_${listing.expiresAt.millisecondsSinceEpoch}';
