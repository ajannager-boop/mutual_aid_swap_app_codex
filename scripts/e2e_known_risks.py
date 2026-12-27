#!/usr/bin/env python3
"""Live E2E for the 2026-12-27 known-risk fixes, temp accounts only:

1. Community owner account deletion: ownership transfers to the
   longest-standing moderator (members notified, invite code /
   pending join requests / community listings survive), transfer
   denials for non-owners / non-members / extra field changes,
   and the no-member case (community deleted, tagged listings
   detached: public untagged, community-only closed).
2. Expiry sweep without Blaze: a stranger flips an expired
   listing open -> expired (status only), denials for premature /
   recurring / multi-field writes, owner notified once with the
   pinned deterministic id, applicant ends own interest and is
   notified once, owner-side sweep + applicant notice.
3. Cursor pagination query shape: owner-scoped orderBy+limit
   pages with a startAt cursor return disjoint older pages.

Mirrors the exact client write sequences. Run after deploying
rules: python3 scripts/e2e_known_risks.py
"""
import json, re, secrets, string, time, urllib.request, urllib.error
from datetime import datetime, timedelta, timezone
from pathlib import Path

src = Path(__file__).resolve().parent.parent.joinpath(
    'lib/core/firebase_options.dart').read_text()
API_KEY = re.search(
    r"FirebaseOptions web = FirebaseOptions\(\s*apiKey: '([^']+)'",
    src).group(1)
PROJECT = 'paylas-yardimlasma'
FS = (f'https://firestore.googleapis.com/v1/projects/{PROJECT}'
      '/databases/(default)/documents')
REF = {'Referer': 'https://paylas-yardimlasma.web.app/',
       'Content-Type': 'application/json'}
results, created, users = [], [], {}


def check(name, cond, detail=''):
    results.append((name, bool(cond), detail))
    print(('PASS' if cond else 'FAIL'), name, detail)


def http(method, url, body=None, token=None):
    last = None
    for attempt in range(15):
        req = urllib.request.Request(
            url, method=method,
            data=json.dumps(body).encode() if body is not None else None,
            headers={**REF, **({'Authorization': f'Bearer {token}'}
                               if token else {})})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, json.loads(r.read() or b'{}')
        except urllib.error.HTTPError as e:
            try:
                return e.code, json.loads(e.read() or b'{}')
            except Exception:
                return e.code, {}
        except Exception as e:
            last = e
            time.sleep(min(2 + attempt, 10))
    raise last


def enc(v):
    if isinstance(v, dict) and '_ts' in v:
        return {'timestampValue': v['_ts']}
    if v is None:
        return {'nullValue': None}
    if isinstance(v, bool):
        return {'booleanValue': v}
    if isinstance(v, int):
        return {'integerValue': str(v)}
    if isinstance(v, float):
        return {'doubleValue': v}
    if isinstance(v, list):
        return {'arrayValue': {'values': [enc(x) for x in v]}}
    return {'stringValue': str(v)}


def commit(actor, writes):
    body = {'writes': []}
    for path, fields, ts_fields, exists, mask in writes:
        if fields is None:
            body['writes'].append({'delete':
                f'projects/{PROJECT}/databases/(default)/documents/{path}'})
            continue
        w = {'update': {
            'name': f'projects/{PROJECT}/databases/(default)/documents/{path}',
            'fields': {k: enc(v) for k, v in fields.items()}}}
        if mask:
            w['updateMask'] = {'fieldPaths': mask}
        if ts_fields:
            w['updateTransforms'] = [
                {'fieldPath': f, 'setToServerValue': 'REQUEST_TIME'}
                for f in ts_fields]
        if exists is not None:
            w['currentDocument'] = {'exists': exists}
        body['writes'].append(w)
    st, _ = http('POST', f'{FS}:commit', body, users[actor]['token'])
    return st


def create(actor, path, fields, ts_fields=('createdAtTs',), track=True):
    st = commit(actor, [(path, fields, ts_fields, False, None)])
    if st == 409:
        st = 200
    if track and st == 200:
        created.append((actor, path))
    return st


def update(actor, path, fields):
    return commit(actor, [(path, fields, (), True, list(fields.keys()))])


def get(actor, path):
    return http('GET', f'{FS}/{path}', token=users[actor]['token'])


def delete(actor, path):
    return http('DELETE', f'{FS}/{path}', token=users[actor]['token'])[0]


def field(doc, name):
    f = doc.get('fields', {}).get(name, {})
    if 'stringValue' in f:
        return f['stringValue']
    if 'arrayValue' in f:
        return [v.get('stringValue') for v in
                f['arrayValue'].get('values', [])]
    return None


def now_iso(days=0, hours=0):
    return (datetime.now(timezone.utc)
            + timedelta(days=days, hours=hours)).strftime(
                '%Y-%m-%dT%H:%M:%S.000Z')


def _iso_in(seconds):
    return (datetime.now(timezone.utc)
            + timedelta(seconds=seconds)).strftime(
                '%Y-%m-%dT%H:%M:%S.000Z')


def signup(key, name):
    email = f'e2e-risks-{key.lower()}-{ts}@example.com'
    st, r = http('POST',
                 'https://identitytoolkit.googleapis.com/v1/'
                 f'accounts:signUp?key={API_KEY}',
                 {'email': email, 'password': pw,
                  'returnSecureToken': True})
    assert st == 200, st
    users[key] = {'uid': r['localId'], 'token': r['idToken'],
                  'name': name, 'email': email}
    st = create(key, f"users/{r['localId']}", {
        'name': name, 'photoUrl': '', 'skills': [], 'bio': 'e2e',
        'languages': ['en'], 'locationLabel': 'Eindhoven',
        'countryCode': 'NL', 'city': 'Eindhoven', 'latitude': 51.445,
        'longitude': 5.46, 'rating': 0.0, 'helpGiven': 0,
        'helpReceived': 0, 'emailVerified': False, 'createdAt': now_iso()})
    check(f'{key} profile', st == 200, f'http {st}')


def listing(actor, suffix, *, expires_days=14, repeat=False,
            community_id='', community_name='', visibility='public',
            created_hours=0, kind='request', capacity=1,
            expires_seconds=None):
    uid = users[actor]['uid']
    lid = f'e2erisk{ts}{suffix}'
    st = create(actor, f'requests/{lid}', {
        'ownerId': uid, 'ownerName': users[actor]['name'],
        'ownerVerified': False, 'title': f'E2E risk listing {suffix}',
        'description': 'known risks e2e', 'offerCategory': 'food',
        'subcategory': 'grocery_shopping', 'kind': kind,
        'status': 'open', 'locationLabel': 'Eindhoven',
        'countryCode': 'NL', 'city': 'Eindhoven', 'latitude': 51.445,
        'longitude': 5.46, 'rewardNote': '',
        'createdAt': now_iso(hours=created_hours),
        'expiresAt': (_iso_in(expires_seconds)
                      if expires_seconds is not None
                      else now_iso(expires_days)),
        'expiresAtTs': {'_ts': _iso_in(expires_seconds)
                        if expires_seconds is not None
                        else now_iso(expires_days)},
        'capacity': capacity, 'participants': [uid],
        'repeatWeekly': repeat, 'repeatDays': 7 if repeat else 0,
        'communityId': community_id, 'communityName': community_name,
        'visibility': visibility})
    return st, lid


def notify(actor, recipient, nid, ntype, listing_id, title,
           application_id=''):
    # Raw commit (no 409->200 mapping) so duplicate-id denials are
    # visible as their real status.
    path = f'users/{recipient}/notifications/{nid}'
    st = commit(actor, [(path, {
        'type': ntype, 'actorId': users[actor]['uid'],
        'actorName': users[actor]['name'], 'listingId': listing_id,
        'listingTitle': title, 'applicationId': application_id,
        'stars': 0, 'read': False}, ('createdAt',), False, None)])
    if st == 200:
        created.append((actor, path))
    return st


def join_via_invite(actor, community, code):
    uid = users[actor]['uid']
    st = create(actor, f'communities/{community}/joinRequests/{uid}', {
        'uid': uid, 'name': users[actor]['name'], 'status': 'approved',
        'inviteCode': code, 'createdAt': now_iso()})
    if st != 200:
        return st
    st, doc = get(actor, f'communities/{community}')
    members = field(doc, 'memberIds') or []
    return commit(actor, [
        (f'communities/{community}', {'memberIds': members + [uid]},
         (), True, ['memberIds']),
        (f'communities/{community}/joinRequests/{uid}', None,
         (), None, None)])


ts = int(time.time())
pw = ''.join(secrets.choice(string.ascii_letters + string.digits)
             for _ in range(24)) + 'Aa1!'
try:
    signup('O', 'E2E Owner')
    signup('M1', 'E2E Older Member')
    signup('M2', 'E2E Moderator')
    signup('X', 'E2E Applicant')
    signup('S', 'E2E Sweeper')
    o, m1, m2, x, s = (users[k]['uid'] for k in ('O', 'M1', 'M2', 'X', 'S'))

    # ---- 1) Ownership succession ----
    comm = f'e2eriskcomm{ts}'
    st = create('O', f'communities/{comm}', {
        'name': 'E2E Succession Neighbours', 'areaLabel': 'Eindhoven',
        'description': 'succession e2e', 'ownerId': o,
        'ownerName': 'E2E Owner', 'moderatorIds': [], 'memberIds': [o],
        'joinMode': 'approval', 'createdAt': now_iso()})
    check('owner creates approval community', st == 200, f'http {st}')
    code = 'E2ER-ISKS-01'
    st = create('O', f'communities/{comm}/private/invite',
                {'code': code}, ts_fields=('updatedAt',))
    check('invite code stored', st == 200, f'http {st}')
    check('older member joins via invite',
          join_via_invite('M1', comm, code) == 200)
    check('moderator-to-be joins via invite (later)',
          join_via_invite('M2', comm, code) == 200)
    st = update('O', f'communities/{comm}', {'moderatorIds': [m2]})
    check('owner promotes moderator', st == 200, f'http {st}')
    # Pending join request that must survive the handover.
    st = create('X', f'communities/{comm}/joinRequests/{x}', {
        'uid': x, 'name': 'E2E Applicant', 'status': 'pending',
        'inviteCode': '', 'createdAt': now_iso()})
    check('pending join request filed', st == 200, f'http {st}')
    # Community-only listing by the older member.
    st, comm_listing = listing(
        'M1', 'comm', community_id=comm,
        community_name='E2E Succession Neighbours',
        visibility='community')
    check('member posts community-only listing', st == 200, f'http {st}')

    # Transfer denials.
    st = update('M1', f'communities/{comm}', {
        'ownerId': m1, 'ownerName': 'E2E Older Member',
        'memberIds': [m1, m2], 'moderatorIds': [m2]})
    check('non-owner cannot transfer ownership', st == 403, f'http {st}')
    st = update('O', f'communities/{comm}', {
        'ownerId': x, 'ownerName': 'E2E Applicant',
        'memberIds': [m1, m2], 'moderatorIds': [m2]})
    check('transfer to non-member denied', st == 403, f'http {st}')
    st = update('O', f'communities/{comm}', {
        'ownerId': m2, 'ownerName': 'E2E Moderator',
        'memberIds': [m1, m2], 'moderatorIds': [],
        'name': 'Renamed During Transfer'})
    check('transfer with extra field change denied', st == 403,
          f'http {st}')
    st = update('O', f'communities/{comm}', {
        'ownerId': m2, 'ownerName': 'E2E Moderator',
        'memberIds': [o, m1, m2], 'moderatorIds': []})
    check('transfer keeping old owner as member denied', st == 403,
          f'http {st}')

    # Notices first (rules verify current owner), pinned ids.
    nid = f'community_ownership_transferred_{comm}_{o}'
    st = notify('O', m2, nid, 'community_ownership_transferred',
                comm, 'E2E Succession Neighbours')
    check('successor notified', st == 200, f'http {st}')
    st = notify('O', m2, nid, 'community_ownership_transferred',
                comm, 'E2E Succession Neighbours')
    check('successor notice deduped (second denied)', st in (400, 403, 409),
          f'http {st}')
    st = notify('O', m1, f'community_owner_changed_{comm}_{o}',
                'community_owner_changed', comm,
                'E2E Succession Neighbours')
    check('member notified of owner change', st == 200, f'http {st}')
    st = notify('O', m1, f'random-notice-{ts}', 'community_owner_changed',
                comm, 'E2E Succession Neighbours')
    check('owner-change notice with random id denied', st == 403,
          f'http {st}')

    # The transfer write itself (client sequence).
    st = update('O', f'communities/{comm}', {
        'ownerId': m2, 'ownerName': 'E2E Moderator',
        'memberIds': [m1, m2], 'moderatorIds': []})
    check('ownership transfers to moderator', st == 200, f'http {st}')
    st, doc = get('M2', f'communities/{comm}')
    check('new owner recorded, old owner out',
          field(doc, 'ownerId') == m2
          and o not in (field(doc, 'memberIds') or [])
          and field(doc, 'moderatorIds') == [])
    st, _ = get('M2', f'communities/{comm}/private/invite')
    check('invite code survives for new owner', st == 200, f'http {st}')
    st, _ = get('M2', f'communities/{comm}/joinRequests/{x}')
    check('pending join request survives', st == 200, f'http {st}')
    st, _ = get('O', f'communities/{comm}/announcements')
    check('old owner loses member access', st == 403, f'http {st}')
    st, _ = get('X', f'requests/{comm_listing}')
    check('community listing still gated for outsider', st == 403,
          f'http {st}')
    st, _ = get('M2', f'requests/{comm_listing}')
    check('community listing readable by new owner', st == 200,
          f'http {st}')
    # New owner can run the community: approve the pending request.
    st = commit('M2', [
        (f'communities/{comm}', {'memberIds': [m1, m2, x]}, (),
         True, ['memberIds']),
        (f'communities/{comm}/joinRequests/{x}', None, (), None, None)])
    check('new owner approves pending join', st == 200, f'http {st}')

    # ---- 1b) No-member community: deleted, listings detached ----
    solo = f'e2erisksolo{ts}'
    st = create('O', f'communities/{solo}', {
        'name': 'E2E Solo Neighbours', 'areaLabel': 'Eindhoven',
        'description': 'solo e2e', 'ownerId': o,
        'ownerName': 'E2E Owner', 'moderatorIds': [], 'memberIds': [o],
        'joinMode': 'open', 'createdAt': now_iso()})
    check('solo community created', st == 200, f'http {st}')
    st = update('M1', f'communities/{solo}', {'memberIds': [o, m1]})
    check('member joins solo (open)', st == 200, f'http {st}')
    st, pub = listing('M1', 'solopub', community_id=solo,
                      community_name='E2E Solo Neighbours',
                      visibility='public')
    st2, gated = listing('M1', 'sologated', community_id=solo,
                         community_name='E2E Solo Neighbours',
                         visibility='community')
    check('member listings tagged', st == 200 and st2 == 200)
    # Member leaves via API only (legacy residue: listings stay
    # tagged), leaving the owner alone in the community.
    st = update('M1', f'communities/{solo}', {'memberIds': [o]})
    check('member leaves, owner alone', st == 200, f'http {st}')
    # Client delete sequence: detach listings, then delete.
    st = update('O', f'requests/{pub}', {
        'communityId': '', 'communityName': '', 'visibility': 'public',
        'status': 'open'})
    check('public listing detached untagged, stays open', st == 200,
          f'http {st}')
    st = update('O', f'requests/{gated}', {
        'communityId': '', 'communityName': '', 'visibility': 'public',
        'status': 'closed'})
    check('community-only listing detached closed', st == 200,
          f'http {st}')
    st = delete('O', f'communities/{solo}')
    check('solo community deleted', st == 200, f'http {st}')
    st, doc = get('X', f'requests/{pub}')
    check('detached public listing readable, untagged',
          st == 200 and field(doc, 'communityId') == ''
          and field(doc, 'status') == 'open')
    st, doc = get('M1', f'requests/{gated}')
    check('detached gated listing closed, owner keeps it',
          st == 200 and field(doc, 'status') == 'closed')

    # ---- 2) Expiry sweep ----
    # Expires 30s out: applicant applies while live, then we wait
    # for the instant to pass before sweeping. (Creating an
    # already-expired listing races any real client online, whose
    # sweep would flip it before the applicant can apply.)
    st, expired = listing('O', 'expired', expires_seconds=30)
    check('expired listing created (open)', st == 200, f'http {st}')
    app_id = f'{expired}_{x}'
    st = create('X', f'applications/{app_id}', {
        'requestId': expired, 'ownerId': o, 'applicantId': x,
        'status': 'pending', 'intro': 'I can help',
        'createdAt': now_iso()})
    check('applicant interested in expired listing', st == 200,
          f'http {st}')
    st, live = listing('O', 'live', expires_days=14)
    st = update('S', f'requests/{live}', {'status': 'expired'})
    check('premature sweep denied', st == 403, f'http {st}')
    st, recurring = listing('O', 'recurring', expires_seconds=30,
                            repeat=True)
    st, expired2 = listing('O', 'expired2', expires_seconds=30)
    app2 = f'{expired2}_{x}'
    create('X', f'applications/{app2}', {
        'requestId': expired2, 'ownerId': o, 'applicantId': x,
        'status': 'pending', 'intro': '', 'createdAt': now_iso()})
    print('waiting for expiry instant...')
    time.sleep(34)
    st = update('S', f'requests/{recurring}', {'status': 'expired'})
    check('recurring listing sweep by stranger denied', st == 403,
          f'http {st}')
    st = update('S', f'requests/{expired}',
                {'status': 'expired', 'title': 'Hijacked'})
    check('sweep with extra field denied', st == 403, f'http {st}')
    st = update('S', f'requests/{expired}', {'status': 'closed'})
    check('stranger close (not expire) denied', st == 403, f'http {st}')
    st = update('S', f'requests/{expired}', {'status': 'expired'})
    check('stranger sweeps expired listing', st == 200, f'http {st}')
    st, doc = get('S', f'requests/{expired}')
    check('listing now expired', field(doc, 'status') == 'expired')
    exp_ms = int(datetime.now(timezone.utc).timestamp() * 1000)
    # Dedupe id shape is exp_<id>_<digits>; exact ms is the
    # client's expiresAt, rules pin the shape.
    nid = f'exp_{expired}_{exp_ms}'
    st = notify('S', o, nid, 'listing_expired', expired,
                'E2E risk listing expired')
    check('owner notified by sweeper', st == 200, f'http {st}')
    st = notify('S', o, nid, 'listing_expired', expired,
                'E2E risk listing expired')
    check('expiry notice deduped', st in (400, 403, 409), f'http {st}')
    st = notify('S', o, f'exp-random-{ts}', 'listing_expired', expired,
                'E2E risk listing expired')
    check('expiry notice random id denied', st == 403, f'http {st}')
    # Applicant ends own interest + self notice, once.
    st = update('X', f'applications/{app_id}', {'status': 'not_selected'})
    check('applicant ends interest on expired listing', st == 200,
          f'http {st}')
    nid = f'closed_{app_id}_{exp_ms}'
    st = notify('X', x, nid, 'listing_closed', expired,
                'E2E risk listing expired', application_id=app_id)
    check('applicant self-notified once', st == 200, f'http {st}')
    st = notify('X', x, nid, 'listing_closed', expired,
                'E2E risk listing expired', application_id=app_id)
    check('applicant notice deduped', st in (400, 403, 409), f'http {st}')
    # Applicant cannot end interest on a live listing this way.
    live_app = f'{live}_{x}'
    st = create('X', f'applications/{live_app}', {
        'requestId': live, 'ownerId': o, 'applicantId': x,
        'status': 'pending', 'intro': '', 'createdAt': now_iso()})
    check('applicant interested in live listing', st == 200, f'http {st}')
    st = update('X', f'applications/{live_app}',
                {'status': 'not_selected'})
    check('applicant cannot self-end on live listing', st == 403,
          f'http {st}')
    # Owner-side sweep ends applicants + notifies.
    st = update('O', f'requests/{expired2}', {'status': 'expired'})
    check('owner sweeps own expired listing', st == 200, f'http {st}')
    st = update('O', f'applications/{app2}', {'status': 'not_selected'})
    check('owner ends applicant interest', st == 200, f'http {st}')
    exp2_ms = int(datetime.now(timezone.utc).timestamp() * 1000)
    st = notify('O', x, f'closed_{app2}_{exp2_ms}', 'listing_closed',
                expired2, 'E2E risk listing expired2',
                application_id=app2)
    check('owner notifies applicant of expiry close', st == 200,
          f'http {st}')

    # ---- 2b) Unlimited-capacity offers ----
    st, unl = listing('O', 'unlimited', kind='offer', capacity=0)
    check('unlimited offer created (capacity 0)', st == 200, f'http {st}')
    st, _bad = listing('O', 'badunl', kind='request', capacity=0)
    check('capacity 0 denied for requests', st == 403, f'http {st}')
    st, _bad2 = listing('O', 'badneg', kind='offer', capacity=-1)
    check('negative capacity denied', st == 403, f'http {st}')
    # Three applicants all selected: participants grow past any
    # capped size, nobody waitlisted (client never waitlists
    # unlimited; rules allow the participant growth).
    parts = [o]
    for actor in ('X', 'M1', 'S'):
        uid_a = users[actor]['uid']
        app_u = f'{unl}_{uid_a}'
        st = create(actor, f'applications/{app_u}', {
            'requestId': unl, 'ownerId': o, 'applicantId': uid_a,
            'status': 'pending', 'intro': '', 'createdAt': now_iso()})
        check(f'{actor} interested in unlimited offer', st == 200,
              f'http {st}')
        parts = parts + [uid_a]
        st = commit('O', [
            (f'applications/{app_u}', {'status': 'active'}, (), True,
             ['status']),
            (f'requests/{unl}', {'participants': parts}, (), True,
             ['participants'])])
        check(f'owner selects {actor} into unlimited offer',
              st == 200, f'http {st}')
    st, doc = get('O', f'requests/{unl}')
    check('unlimited offer holds all selected, still open',
          field(doc, 'status') == 'open'
          and len(field(doc, 'participants') or []) == 4)
    # Fake participant without an application still denied.
    st = update('O', f'requests/{unl}',
                {'participants': parts + ['fake-uid-123']})
    check('fake participant on unlimited denied', st == 403,
          f'http {st}')

    # ---- 3) Cursor pagination query shape ----
    page_ids = []
    for i in range(3):
        st, lid = listing('S', f'page{i}', created_hours=-i)
        page_ids.append(lid)

    def run_page(actor, start_after=None, limit=2):
        sq = {'from': [{'collectionId': 'requests'}],
              'select': {'fields': [{'fieldPath': 'createdAt'}]},
              'where': {'fieldFilter': {
                  'field': {'fieldPath': 'ownerId'}, 'op': 'EQUAL',
                  'value': enc(users[actor]['uid'])}},
              'orderBy': [{'field': {'fieldPath': 'createdAt'},
                           'direction': 'DESCENDING'}],
              'limit': limit}
        if start_after:
            sq['startAt'] = {'values': [enc(start_after)],
                             'before': False}
        st, r = http('POST', f'{FS}:runQuery',
                     {'structuredQuery': sq}, users[actor]['token'])
        rows = []
        if isinstance(r, list):
            for row in r:
                doc = row.get('document')
                if doc:
                    rows.append((doc['name'].rsplit('/', 1)[-1],
                                 field(doc, 'createdAt')))
        return st, rows

    st, page1 = run_page('S')
    check('first page newest two',
          st == 200 and [r[0] for r in page1] == page_ids[:2],
          f'http {st} {page1}')
    st, page2 = run_page('S', start_after=page1[-1][1] if page1 else None)
    check('cursor page returns older, disjoint',
          st == 200 and [r[0] for r in page2] == page_ids[2:],
          f'http {st} {page2}')
    # Cleanup the transferred community as its new owner (the
    # generic cleanup below deletes as the creator, who is no
    # longer owner and would be denied, leaving residue).
    st = delete('M2', f'communities/{comm}/private/invite')
    check('new owner deletes invite code (cleanup)', st == 200,
          f'http {st}')
    st = delete('M2', f'communities/{comm}')
    check('new owner deletes community (cleanup)', st == 200,
          f'http {st}')
finally:
    residue = []
    for actor, path in reversed(created):
        if actor not in users:
            continue
        st = delete(actor, path)
        if st not in (200, 404):
            residue.append((path, st))
    for key, u in users.items():
        st, r = http('POST',
                     'https://identitytoolkit.googleapis.com/v1/'
                     f'accounts:signInWithPassword?key={API_KEY}',
                     {'email': u['email'], 'password': pw,
                      'returnSecureToken': True})
        token = r.get('idToken', u['token'])
        st, r = http('POST',
                     'https://identitytoolkit.googleapis.com/v1/'
                     f'accounts:delete?key={API_KEY}', {'idToken': token})
        print('cleanup auth', key, st)
    print('RESIDUE', residue if residue else 'none')
    passed = sum(1 for _, ok, _ in results if ok)
    print(f'SUMMARY {passed}/{len(results)} passed')
    for name, ok, detail in results:
        if not ok:
            print('FAILED:', name, detail)
    raise SystemExit(0 if passed == len(results) else 1)
