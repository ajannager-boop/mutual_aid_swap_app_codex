# Data continuity across updates

**Guarantee:** updating Elver never deletes or strands user data.
Listings, applications, chats, profile, favorites, read markers,
saved searches, demo data and local preferences created by any older
version keep working in every newer version. Downgrading (installing
an older build over newer data) must not wipe anything either.

How this is enforced:

1. **Additive schema only.** New Firestore fields are always optional
   with a safe default on read (`photoCount` defaults from the legacy
   `hasPhoto`, `referralSource` defaults to `''`, presence/saved-search
   docs live in new subcollections). Existing fields are never
   renamed, retyped or removed in place; legacy values (old category
   codes, district labels, Turkish skill names, precise coordinates)
   are mapped/rounded on read.
2. **Tolerant parsers.** Every model `fromJson` accepts missing,
   null, wrong-typed and legacy-shaped values (see
   `lib/core/model_parse.dart`) and never throws on stored data.
   Dates accept ISO strings and Firestore `Timestamp`s.
3. **Rules stay backward-compatible.** `firestore.rules` accepts
   documents written by older clients (fields added since are
   optional in every `hasOnly` list and validated only when present),
   so an old installed build keeps working against new rules, and a
   new build keeps reading old documents.
4. **Local prefs migration.** `lib/core/prefs_migration.dart` runs at
   startup: it stamps `prefs_schema`, fills defaults for new keys
   (language-chosen flag, typing/read-receipts toggle), and derives
   "existing user" state so updates never re-show first-launch
   screens. Migrations only add keys; they never delete user keys.
   A schema newer than the running build is left untouched.
5. **Demo data is never wiped by an update.** The demo schema bump
   only re-seeds missing seed content idempotently; user-created demo
   listings/messages/notifications survive. (Before 2026-12-26 a
   schema bump cleared demo requests/messages/notifications — that
   behaviour is removed and covered by tests.)
6. **Fixtures + tests.** `test/data_continuity_test.dart` pins
   old-version document shapes (pre-taxonomy listing, pre-capacity
   application, pre-kind message, legacy profile, free-text
   notification) and asserts they parse, round-trip and keep their
   meaning. Add a fixture there whenever a stored shape changes.

Manual backup/restore is intentionally **not** a feature (decision
2026-12-26, see DECISIONS.md); continuity is the app's job, not the
user's.
