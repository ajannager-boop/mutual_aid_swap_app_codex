# App Check readiness — Elver

Status (2026-12-26): App Check is registered and the client sends
tokens, but **enforcement is deliberately OFF** for every service.
Do not enable enforcement until the metrics below show verified
traffic from real clients; enforcing early locks out real users
whose build/platform is not yet attesting.

What is already in place:

- Android: Play Integrity provider in release builds, debug
  provider in debug builds (`lib/main.dart` /
  `lib/core/app_check_config.dart`).
- Web/PWA: reCAPTCHA Enterprise site key is in
  `lib/core/app_check_config.dart` (public client key, ships in
  the web bundle).
- API keys are application- and API-restricted (web referrer /
  Android package + debug SHA-1); the Firebase App Check API is
  in both keys' API restrictions, so token requests are not 403.
- Firestore rules do not depend on App Check; they are the
  security boundary today (see `docs/SECURITY_NOTES.md`).

## Exact console steps to enforce (when ready)

Prerequisites first:

1. Release signing exists and its SHA-256 (and the Play App
   Signing SHA-256, once Play Console manages signing) is added
   in Firebase Console → Project settings → Your apps → Android
   app → SHA certificate fingerprints. Play Integrity attests the
   signing certificate; without the release fingerprint, release
   builds fail attestation. Also add the release SHA-1 to the
   Android API key restriction in Google Cloud Console → APIs &
   Services → Credentials, or the published build cannot connect
   at all.
2. A release/closed-test build with App Check has been in real
   users' hands for at least 1–2 weeks, and the PWA in use.

Then, in Firebase Console → Build → App Check:

3. Open the **APIs** tab. For **Cloud Firestore**, click the
   metrics/graph icon and check the verified vs. unverified
   request ratio over the last 7–14 days. Proceed only when
   verified is effectively 100% of legitimate traffic (a small
   unverified tail is usually bots/scrapers — that is the point
   of enforcing — but a large unverified share from your own
   platforms means a client is not attesting yet).
4. Repeat the metrics check for **Authentication** if it is
   listed for this project.
5. Click **Enforce** for Cloud Firestore first. Confirm the
   dialog. Enforcement can take a few minutes to propagate.
6. Immediately smoke-test: PWA sign-in, feed load, create a
   listing, send a chat message; Android closed-test build:
   sign-in, feed, chat. Watch App Check metrics and Firestore
   usage for denied-request spikes for a day.
7. Only after Firestore enforcement is clean for a few days,
   enforce Authentication the same way, and re-smoke-test
   sign-in/sign-up/Google sign-in on web and Android.

Rollback: App Check → APIs → the service → **Unenforce**. This is
immediate and safe; rules keep protecting data either way.

Debug builds after enforcement: each developer machine/emulator
prints a debug secret on first run; allowlist it under App Check
→ Apps → Android app → Manage debug tokens (and the web debug
token equivalent). Never ship a build with the debug provider.

Notes:

- Enforcement is per service, not per app; there is no partial
  rollout. The metrics gate in step 3 is the rollout control.
- App Check proves "a real copy of the app", not "a good user".
  It complements, and does not replace, the Firestore rules,
  bans, blocks and rate sanity in `docs/SECURITY_NOTES.md`.
- No Blaze/billing change is needed for App Check enforcement.
