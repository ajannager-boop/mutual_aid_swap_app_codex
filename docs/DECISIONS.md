# Product decisions

Decisions by Ercan, recorded so they are not re-litigated in code
reviews or feature batches. Newest first.

## 2026-12-26

- **No voice messages.** Chat stays text, photo and file. Do not add
  audio recording/playback or a microphone permission.
- **No manual backup/restore.** Data continuity across updates is
  guaranteed by schema guards and backward-compatible reads instead
  (see [DATA_CONTINUITY.md](DATA_CONTINUITY.md)); the JSON data export
  in Settings stays as a transparency feature, not a restore path.
- **No release preparation** (Play listing, AAB, store assets,
  signing) until Ercan explicitly reopens it. The landing page shows
  Android as "coming soon" with a configurable Play URL placeholder.
- **No waitlist ranks or position numbers.** Waitlisted people see
  that they are waitlisted and are notified if a spot opens; the app
  never shows "position 3" or any ordering of the waitlist.
- Listings may carry **up to 4 photos**; the first is the card cover.
- **Typing indicator + read receipts** in 1:1 and group chat, with a
  privacy toggle in Settings (turning it off is reciprocal: you
  neither send nor see them).
- **Saved searches** with in-app new-listing alerts, checked when
  the app opens (no push sender on the Spark plan).
- Group events can be added to a calendar via an **.ics** file.
- Growth basics: invite link + QR, optional referral source on
  signup, admin metrics in moderation, pilot invite templates
  ([PILOT_INVITES.md](PILOT_INVITES.md)).
- **First launch** asks for language (EN/TR/NL/DE) before onboarding,
  only on a fresh install; existing users are never forced.
- A static **landing/share page** (`/get`) is the target of share and
  invite links: Android coming-soon, web/PWA install, iOS
  Add-to-Home-Screen instructions.

## Earlier standing decisions

- Global, multilingual (EN/TR/NL/DE UI; other people's listings and
  messages translated on-device where supported, original toggle).
- Mobile-first: Android + PWA (iOS bridge), iOS native much later;
  keep libraries iOS-compatible, spend no iOS effort now.
- Approximate location only (~1 km grid); exact address only if the
  owner shares it in chat.
- Capacity/selection model: owner chats with up to 5 interested
  people, selects up to listing capacity, others waitlisted.
- Spark plan only: no Blaze, no paid push, no phone verification,
  App Check enforcement off until Ercan decides otherwise.
- Goal: community benefit + portfolio; money secondary.
