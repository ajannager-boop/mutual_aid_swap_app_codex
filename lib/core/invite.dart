// Invite / growth links. Share and invite links point at the
// static landing page (`/get`, web/landing.html) so recipients
// without the app see install options instead of the bare PWA;
// the landing page forwards listing links into the app.

/// Primary public host (2026-12-27 migration). The legacy host
/// `paylas-yardimlasma.web.app` serves the identical build and
/// stays live for installed PWAs; new links/QR codes use elver.
const String kPrimaryHost = 'elver.web.app';
const String kLegacyHost = 'paylas-yardimlasma.web.app';
const String kLandingUrl = 'https://elver.web.app/get';

/// Google Play listing URL. Empty until the Android release is
/// published (release prep is parked); the platform card and the
/// landing page then show a disabled "coming soon" button. Set
/// this (and PLAY_URL in web/landing.html) when it goes live.
const String kPlayStoreUrl = '';

/// Invite link carrying an optional referral tag (`?ref=`), which
// the app captures at first open and stores as the new user's
// referralSource at signup.
String inviteUrl([String ref = 'invite']) =>
    '$kLandingUrl?ref=${Uri.encodeQueryComponent(ref)}';

/// Plain-text invite payload (clipboard / share sheet fallback).
String inviteShareText(String message, [String ref = 'invite']) =>
    '$message\n${inviteUrl(ref)}';

/// Referral sources offered at signup (stored codes, localized in
// the UI). '' means "not answered".
const List<String> kReferralSources = [
  'friend',
  'qr',
  'poster',
  'social',
  'invite',
  'other',
];

/// Normalizes a raw `?ref=` value to a storable tag: known sources
// pass through, free-form campaign tags are kept if they are short
// and URL-safe, anything else becomes ''.
String normalizeReferralTag(String? raw) {
  final v = (raw ?? '').trim().toLowerCase();
  if (v.isEmpty || v.length > 40) return '';
  if (!RegExp(r'^[a-z0-9_-]+$').hasMatch(v)) return '';
  return v;
}

/// Community invite link: `?community=<id>&code=<invite code>`.
/// Opening it lands on the community screen, which joins
/// immediately when the code is valid (bypassing approval) or
/// offers the normal join/request flow otherwise. The code is
/// the owner's to regenerate/disable, invalidating old links.
String communityInviteUrl(String communityId, [String code = '']) {
  final params = <String, String>{'community': communityId};
  if (code.isNotEmpty) params['code'] = code;
  return Uri.parse(kLandingUrl).replace(queryParameters: params).toString();
}
