# Security notes — Elver (no-Blaze architecture)

Elver runs on the Spark plan: no Cloud Functions, no server code.
Everything below is enforced by `firestore.rules` plus client
transactions, and proven by `scripts/e2e_two_account.py` against
the live project. This file records what that architecture can
and cannot guarantee, so residual risks are explicit.

## Capacity / selection integrity

Selecting, removing, withdrawing and completing run as a Firestore
transaction over the application + listing documents
(`ApplicationRepositoryImpl.setStatus`): the capacity check reads
the live `participants` list inside the transaction, so concurrent
selections for the last spot cannot both commit — the loser
retries, sees the listing full, and the UI shows "group full".
Rules independently cap `participants` at `capacity + 1`, require
the owner to stay in the list, and require any added participant
to hold a real application on that listing (no fake-uid group
access via direct API).

## Notifications without a server

Notification documents are written by the actor's client into the
recipient's inbox. Rules verify each type against live state: the
referenced application/listing must exist with the actor,
recipient and status the type claims (e.g. `application_accepted`
only from the listing owner to the applicant while the application
is active; `help_completed` only between the parties of a
completed application, with stars matching the actual rating
document; `group_message` only between current participants).
Forging an event therefore requires a real connection in the
claimed state. Client ids are deterministic per type + target +
actor + day, so repeats collide instead of stacking.

Residual: a party to a real thread can still send repeat
`message_received`-style notices with random ids via direct API
(rules cannot count writes), and `actorName` is display text
(`actorId` is the verified identity). Full closure needs Cloud
Functions (Blaze) generating events server-side, or App Check
enforcement (see `docs/APP_CHECK.md`) to raise the cost of API
abuse. Blocked/banned actors cannot notify at all.

## Bans

A `banned/{uid}` document (moderator-written) blocks creating or
updating anything meaningful: profile, private contact, blocks,
favorites/read markers, listings, listing photos, applications
(select/reject/complete/RSVP/re-apply), chat and group messages,
chat photos, chat files, ratings, reports and notifications. Reads, leaving a
group, withdrawing interest, deleting own content and deleting
the account stay allowed, so a ban never traps a user or their
data. There is no email-verification requirement for writing;
`emailVerified`/`ownerVerified` are pinned to the ID-token claim
and only drive the badge.

## Blocks, including group chat

1:1 chat, applications and notifications check blocks in both
directions in rules. Group chat: rules check the sender against
the organizer (both directions). Rules cannot iterate the
participants list, so "blocked by any participant" is not
expressible without a server function; instead the client hides
messages from senders the reader blocked, and any group message
can be reported (long-press) for moderation deletion. A blocked
participant can still read group history until removed by the
organizer. Pre-join history is visible to anyone who joins later;
that is inherent to the group model.

## Moderation

Reports carry an exact target (`targetType` listing/photo/
message/rating/user, `targetId`, plus `scope`/`scopeId` for
messages) and a deterministic id
`report_{reporterId}_{targetType}_{targetId}`, so one reporter
cannot flood the queue with repeats of the same target.
Moderators (console-created `admins/{uid}`) can delete the
reported message (+ photo/file bytes), listing photo (also clears
`hasPhoto`), rating, or the whole listing with cascade, and ban
the reported user. To do that, admin rules allow reading
application/group threads, chat photos and chat files; that is a deliberate
moderation capability — keep the admin list to trusted people.
Reporters can list/delete their own reports; nobody else can read
the queue.

## Listing deletion cascade

Deleting a listing (owner or moderator) best-effort deletes its
applications, deletable messages + chat-photo/file bytes, group
messages and listing photo first. The owner can delete every
application on their listing but only their own messages;
counterparty messages remain in the orphaned subcollection,
unreachable because rules gate threads on the parent application.
Moderators can delete all of it.

## Account deletion: what is erased, what remains

Erased (client-side, per-step isolated so one denied query cannot
abort deletion half-way): own listings + photos, own group
messages in own and joined groups, own 1:1 messages in readable
threads, participants-list membership in other people's groups,
deterministic notifications sent to others (30-day id sweep;
actor retraction is allowed by rules), reports filed by the user,
ratings given, applications on both sides, profile subcollections
(private contact, blocks, notifications, favorites, read markers),
the public profile, and finally the Auth account.

Remains, by design or by platform limit:

- Counterparty messages in deleted threads (orphaned,
  unreadable: rules gate on the deleted parent application), and
  own messages in threads whose status rules make unreadable
  (e.g. withdrawn after chatting) — their ids cannot be queried.
- Ratings *about* the user (the other party's record; the profile
  they pointed at is gone).
- Reports *about* the user (moderation record), and block entries
  naming the uid in other users' private block lists (invisible
  to everyone except the blocker; exposing them for cleanup would
  leak who blocked whom).
- Legacy random-id notifications sent before deterministic ids.

A server-side cascade (Cloud Functions, Blaze) is the only way to
erase the first group completely.

## Schema, timestamps, bulk reads

Every main collection has a `hasOnly` field whitelist and size
caps in rules. Display/order dates stay ISO strings for
compatibility with existing documents (mixed string/timestamp
ordering would bury new documents under legacy ones in feed and
thread limits); each main collection additionally carries
`createdAtTs`, a server timestamp rules require to equal
`request.time` on create and forbid changing afterwards, so
creation time cannot be forged even though the display string is
client-written (bounded, and only affects ordering of one's own
content). `listingPhotos`, `chatPhotos` and `chatFiles` are fetch-by-id only
(not listable); `ratings` are listable only scoped to one side of
the rating. Listings and public profiles remain readable by
signed-in members by design; approximate coordinates are rounded
server-side.

## Chat file attachments

Small files (<=700 KB) can be sent in 1:1 and group chat. Bytes
live base64 in `chatFiles/{messageId}` (same no-Storage pattern
as chat photos; the cap keeps the document under Firestore's
1 MiB limit) and the message doc carries name/size/mime only.
Rules mirror the client allowlist: documents, images, audio and
zip only — executables, scripts and active web content
(html/svg/js) are denied in rules, not just hidden in the UI, and
the MIME is re-derived from the extension on download. Read is
participants-only (waitlisted/not-selected parties keep read
history like photos), write is sender-only with block/ban
enforced, and the collection is not listable. Account deletion,
listing cascade and moderation message deletion remove the file
bytes with the message. Picking/opening uses a small platform
bridge instead of a file_picker plugin (the build machine cannot
reliably download new pub packages): Android
ACTION_OPEN_DOCUMENT + cache file opened via FileProvider
(share-sheet fallback when no viewer exists), web file input +
Blob download. iOS/desktop have no picker yet and show an error;
larger files need Firebase Storage (Blaze).

## Community succession, expiry sweep, pagination (2026-12-27)

Owner account deletion transfers each owned community to the
longest-standing moderator/member in one rules-checked write
(successor must already be a member, old owner leaves, nothing
else may change; allowed while banned so deletion can always
hand over). Notices to the successor/members are sent by the
still-current owner before the transfer with rule-pinned
deterministic ids, so each person is told once; a member who
blocked the departing owner does not receive theirs. With no
successor the community is deleted after detaching tagged
listings. Residual: the successor cannot decline in-app (they
can delete the community, or transfer onwards only via the same
account-deletion path / direct API), and a banned successor
cannot be detected client-side (ban docs are not readable by
other users), so ownership could pass to a banned member, whom
a moderator can then remove by deleting/banning as usual.

Expiry has no server scheduler: any signed-in user encountering
an expired listing flips it open -> expired, rules permitting
only that status-only transition once `expiresAtTs` has passed
and never for weekly-recurring listings. The owner notice id is
pinned in rules (`exp_<listingId>_<digits>`) so it cannot be
re-sent under random ids; a sweeper blocked by (or blocking) the
owner still flips the listing but their notice is denied.
Applicants are never enumerated by a sweeper (that would leak
applicant ids/intros): each applicant ends their own open
interest on next open, a transition rules allow only when the
listing is expired/closed, with the same pinned dedupe id the
owner flow uses. Residual: a listing nobody views stays `open`
in storage (hidden by the client date filter), legacy listings
without `expiresAtTs` are owner-swept only until the owner's
client backfills the field, and the owner can forge their own
`expiresAtTs` (only affects when their own listing can be swept;
the displayed expiry is the ISO string).

Pagination is client cursor paging over the existing
rules-compatible sub-queries (no rule changes): live first page
plus `startAfterDocument` older pages, merged and de-duplicated.
Documents deleted while sitting in a fetched older page linger
until refresh; filters/search/sorts are exact over loaded pages
and auto-load more (bounded, manual show-more continues), so a
global sort is only guaranteed once all pages are loaded.

## Unlimited capacity (2026-12-27)

`capacity: 0` is the unlimited sentinel and valid only for
`kind == 'offer'` (rules reject it for requests, and reject
negative/over-50 capacities). Participant growth on an unlimited
offer is capped at 501 entries (owner + 500) as a document-size
guard; each added participant must still hold a real application
on the listing, exactly as for capped listings. The 5-open-chat
cap is a client-side selection aid and is lifted for unlimited
offers; selection itself stays transactional.
