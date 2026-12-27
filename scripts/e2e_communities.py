#!/usr/bin/env python3
"""Live community E2E: create/join/leave, announcements owner+mod
write / members read, listing communityId validation, plus the
pilot phase: community-only listing/photo/application/group-chat
gating with rules-compatible feed queries, approval join flow,
invite-code join + regeneration, community chat (pin/photo/
report/moderation/readState) and join notifications.
Temp accounts + docs cleaned up. Run after deploying rules:
python3 scripts/e2e_communities.py
"""
import json, re, secrets, string, time, urllib.request, urllib.error
from datetime import datetime, timedelta, timezone
from pathlib import Path

src = Path(__file__).resolve().parent.parent.joinpath(
    'lib/core/firebase_options.dart').read_text()
# Web key (the Android key is app-restricted and 403s on REST).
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
    """writes: list of (path, fields, ts_fields, exists, mask)"""
    body = {'writes': []}
    for path, fields, ts_fields, exists, mask in writes:
        if fields is None:  # delete write (batch consume/cleanup)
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
    # A retry after a truncated response can find its own first
    # write already landed: 409 here means the doc exists.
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


def now_iso(days=0):
    return (datetime.now(timezone.utc) + timedelta(days=days)).strftime(
        '%Y-%m-%dT%H:%M:%S.000Z')


def signup(key, name):
    email = f'e2e-comm-{key.lower()}-{ts}@example.com'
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
        'languages': ['en'], 'locationLabel': 'Strijp, Eindhoven',
        'countryCode': 'NL', 'city': 'Eindhoven', 'latitude': 51.445,
        'longitude': 5.46, 'rating': 0.0, 'helpGiven': 0,
        'helpReceived': 0, 'emailVerified': False, 'createdAt': now_iso()})
    check(f'{key} profile', st == 200, f'http {st}')


def listing(actor, suffix, community_id, community_name):
    uid = users[actor]['uid']
    return create(actor, f'requests/e2ecomm{ts}{suffix}', {
        'ownerId': uid, 'ownerName': users[actor]['name'],
        'ownerVerified': False, 'title': 'E2E community listing',
        'description': 'community e2e', 'offerCategory': 'food',
        'subcategory': 'grocery_shopping', 'kind': 'request',
        'status': 'open', 'locationLabel': 'Strijp, Eindhoven',
        'countryCode': 'NL', 'city': 'Eindhoven', 'latitude': 51.445,
        'longitude': 5.46, 'rewardNote': '', 'createdAt': now_iso(),
        'expiresAt': now_iso(14), 'capacity': 1, 
        'participants': [uid], 'communityId': community_id,
        'communityName': community_name})


def announcement(actor, community, suffix):
    return create(actor, f'communities/{community}/announcements/{suffix}', {
        'authorId': users[actor]['uid'],
        'authorName': users[actor]['name'],
        'title': 'E2E announcement', 'body': 'Hello neighbours',
        'createdAt': now_iso()})


ts = int(time.time())
pw = ''.join(secrets.choice(string.ascii_letters + string.digits)
             for _ in range(24)) + 'Aa1!'
community = f'e2ecomm{ts}'
try:
    signup('A', 'E2E Owner')
    signup('B', 'E2E Member')
    a, b = users['A']['uid'], users['B']['uid']

    # Explicit open: legacy communities without joinMode are
    # approval-only now (checked in the legacy phase below).
    st = create('A', f'communities/{community}', {
        'name': 'E2E Strijp Neighbours', 'areaLabel': 'Strijp, Eindhoven',
        'description': 'e2e community', 'ownerId': a,
        'ownerName': 'E2E Owner', 'moderatorIds': [], 'memberIds': [a],
        'joinMode': 'open', 'createdAt': now_iso()})
    check('owner creates community', st == 200, f'http {st}')

    st = create('A', f'communities/{community}bad', {
        'name': 'Bad', 'areaLabel': 'Eindhoven', 'description': '',
        'ownerId': a, 'ownerName': 'E2E Owner', 'moderatorIds': [],
        'memberIds': [a, b], 'createdAt': now_iso()}, track=False)
    check('create with other members denied', st == 403, f'http {st}')

    st, _ = get('B', f'communities/{community}')
    check('signed-in reads community', st == 200, f'http {st}')

    st, _ = get('B', f'communities/{community}/announcements')
    check('non-member cannot read announcements', st == 403, f'http {st}')

    st = announcement('A', community, 'ann-owner')
    check('owner posts announcement', st == 200, f'http {st}')

    st = update('B', f'communities/{community}', {'memberIds': [a, b]})
    # Truncated-response retry can 403 after the join landed;
    # verify membership state, not just the status.
    st2, r = get('B', f'communities/{community}')
    members = [v.get('stringValue') for v in
               r.get('fields', {}).get('memberIds', {})
               .get('arrayValue', {}).get('values', [])]
    check('member joins self', b in members, f'http {st}/{st2}')

    st = update('B', f'communities/{community}',
                {'memberIds': [a, b, 'fake-uid']})
    check('join adding someone else denied', st == 403, f'http {st}')

    st = update('B', f'communities/{community}', {'name': 'Hijacked'})
    check('member cannot rename community', st == 403, f'http {st}')

    st, _ = get('B', f'communities/{community}/announcements')
    check('member reads announcements', st == 200, f'http {st}')

    st = announcement('B', community, 'ann-member')
    check('plain member cannot announce', st == 403, f'http {st}')

    st = listing('B', 'ok', community, 'E2E Strijp Neighbours')
    check('member posts listing into community', st == 200, f'http {st}')

    st = listing('B', 'badname', community, 'Forged Name')
    check('listing with forged community name denied', st == 403,
          f'http {st}')

    st = listing('B', 'fake', 'no-such-community', 'Nope')
    check('listing into fake community denied', st == 403, f'http {st}')

    st = update('A', f'communities/{community}', {'moderatorIds': [b]})
    check('owner promotes moderator', st == 200, f'http {st}')

    st = announcement('B', community, 'ann-mod')
    check('moderator posts announcement', st == 200, f'http {st}')

    st = delete('B', f'communities/{community}/announcements/ann-mod')
    check('moderator deletes own announcement', st == 200, f'http {st}')

    st = update('B', f'communities/{community}',
                {'memberIds': [a], 'moderatorIds': []})
    # A truncated first response retries into a 403 (already
    # left); verify the resulting state instead of the status.
    st2, r = get('B', f'communities/{community}')
    members = [v.get('stringValue') for v in
               r.get('fields', {}).get('memberIds', {})
               .get('arrayValue', {}).get('values', [])]
    check('member leaves self',
          st in (200, 403) and b not in members, f'http {st}/{st2}')

    st, _ = get('B', f'communities/{community}/announcements')
    check('ex-member cannot read announcements', st == 403, f'http {st}')

    st = listing('B', 'afterleave', community, 'E2E Strijp Neighbours')
    check('ex-member listing into community denied', st == 403,
          f'http {st}')

    st = delete('B', f'communities/{community}')
    check('non-owner cannot delete community', st == 403, f'http {st}')

    st = delete('A', f'communities/{community}/announcements/ann-owner')
    check('owner deletes announcement', st == 200, f'http {st}')

    st = delete('A', f'communities/{community}')
    check('owner deletes community', st == 200, f'http {st}')

    # ---- Pilot phase: visibility, approval, invite, community chat ----
    signup('C', 'E2E Outsider')
    signup('D', 'E2E Stranger')
    c, d = users['C']['uid'], users['D']['uid']

    def run_query(actor, field=None, value=None):
        # Select one small field: full documents make the
        # response large enough to truncate on flaky links.
        sq = {'from': [{'collectionId': 'requests'}],
              'select': {'fields': [{'fieldPath': 'title'}]},
              'orderBy': [{'field': {'fieldPath': 'createdAt'},
                           'direction': 'DESCENDING'}],
              'limit': 20}
        if field:
            sq['where'] = {'fieldFilter': {
                'field': {'fieldPath': field}, 'op': 'EQUAL',
                'value': enc(value)}}
        st, r = http('POST', f'{FS}:runQuery',
                     {'structuredQuery': sq}, users[actor]['token'])
        ids = []
        if isinstance(r, list):
            for row in r:
                doc = row.get('document')
                if doc:
                    ids.append(doc['name'].rsplit('/', 1)[-1])
        return st, ids

    def notify(actor, recipient, ntype, community_id, title):
        path = (f'users/{recipient}/notifications/'
                f'{ntype}_{community_id}_{users[actor]["uid"]}_{ts}')
        return create(actor, path, {
            'type': ntype, 'actorId': users[actor]['uid'],
            'actorName': users[actor]['name'], 'listingId': community_id,
            'listingTitle': title, 'applicationId': '', 'stars': 0,
            'read': False}, ts_fields=('createdAt',))

    def listing2(actor, suffix, community_id, community_name, visibility):
        uid = users[actor]['uid']
        fields = {
            'ownerId': uid, 'ownerName': users[actor]['name'],
            'ownerVerified': False, 'title': 'E2E pilot listing',
            'description': 'pilot e2e', 'offerCategory': 'food',
            'subcategory': 'grocery_shopping', 'kind': 'request',
            'status': 'open', 'locationLabel': 'Strijp, Eindhoven',
            'countryCode': 'NL', 'city': 'Eindhoven', 'latitude': 51.445,
            'longitude': 5.46, 'rewardNote': '', 'createdAt': now_iso(),
            'expiresAt': now_iso(14), 'capacity': 2, 
            'participants': [uid], 'communityId': community_id,
            'communityName': community_name}
        if visibility is not None:
            fields['visibility'] = visibility
        return create(actor, f'requests/e2epilot{ts}{suffix}', fields)

    # Approval community + private invite code.
    comm2 = f'e2epilot{ts}'
    st = create('A', f'communities/{comm2}', {
        'name': 'E2E Pilot Neighbours', 'areaLabel': 'Strijp, Eindhoven',
        'description': 'pilot', 'ownerId': a, 'ownerName': 'E2E Owner',
        'moderatorIds': [], 'memberIds': [a], 'joinMode': 'approval',
        'createdAt': now_iso()})
    check('owner creates approval community', st == 200, f'http {st}')
    code1 = 'E2EP-ILOT-01'
    st = create('A', f'communities/{comm2}/private/invite',
                {'code': code1}, ts_fields=('updatedAt',))
    check('owner sets invite code (private doc)', st == 200, f'http {st}')
    st, _ = get('C', f'communities/{comm2}/private/invite')
    check('non-member cannot read invite code', st == 403, f'http {st}')

    # Community-only listing + photo gated for non-members.
    gated = f'e2epilot{ts}gated'
    st = listing2('A', 'gated', comm2, 'E2E Pilot Neighbours', 'community')
    check('member posts community-only listing', st == 200, f'http {st}')
    # Owner sees their OWN community-only listing in the
    # community page query (regression 2026-12-27).
    st, _ = get('A', f'requests/{gated}')
    check('owner reads own community-only listing', st == 200,
          f'http {st}')
    st, ids = run_query('A', 'communityId', comm2)
    check('owner community feed query includes own gated listing',
          st == 200 and gated in ids, f'http {st} ids={len(ids)}')
    st, ids = run_query('A', 'ownerId', a)
    check('owner own-listings query includes gated listing',
          st == 200 and gated in ids, f'http {st}')
    st = create('A', f'listingPhotos/{gated}',
                {'ownerId': a, 'data': 'aGVsbG8='},
                ts_fields=('updatedAt',))
    check('owner adds listing photo', st == 200, f'http {st}')
    st, _ = get('C', f'requests/{gated}')
    check('non-member cannot read community-only listing', st == 403,
          f'http {st}')
    st, _ = get('C', f'listingPhotos/{gated}')
    check('non-member cannot read community-only photo', st == 403,
          f'http {st}')
    st, ids = run_query('C', 'visibility', 'public')
    check('public feed query works for non-member, excludes gated',
          st == 200 and gated not in ids, f'http {st}')
    st, ids = run_query('C', 'communityId', comm2)
    check('non-member community feed query excludes gated listing',
          gated not in ids, f'http {st} ids={len(ids)}')
    st, ids = run_query('C')
    check('unfiltered feed query excludes gated listing',
          gated not in ids, f'http {st} ids={len(ids)}')
    st = create('C', f'applications/{gated}_{c}', {
        'requestId': gated, 'ownerId': a, 'applicantId': c,
        'status': 'pending', 'intro': 'hi',
        'createdAt': now_iso()}, track=False)
    check('non-member cannot apply to community-only listing', st == 403,
          f'http {st}')

    # Public + legacy listings stay readable/listable.
    pub = f'e2epilot{ts}pub'
    st = listing2('A', 'pub', '', '', 'public')
    check('public listing created', st == 200, f'http {st}')
    legacy = f'e2epilot{ts}legacy'
    st = listing2('A', 'legacy', '', '', None)
    check('legacy listing (no visibility) created', st == 200, f'http {st}')
    st, ids = run_query('D', 'visibility', 'public')
    check('stranger public query includes public listing',
          st == 200 and pub in ids and gated not in ids, f'http {st}')
    st, ids = run_query('D', 'communityId', '')
    check('stranger legacy query includes legacy listing',
          st == 200 and legacy in ids, f'http {st}')

    # Join approval flow for C.
    st = update('C', f'communities/{comm2}', {'memberIds': [a, c]})
    check('direct join into approval community denied', st == 403,
          f'http {st}')
    st = create('C', f'communities/{comm2}/joinRequests/{c}', {
        'uid': c, 'name': 'E2E Outsider', 'status': 'pending',
        'inviteCode': '', 'createdAt': now_iso()})
    check('join request created', st == 200, f'http {st}')
    st, _ = get('C', f'communities/{comm2}/joinRequests')
    check('requester cannot list join queue', st == 403, f'http {st}')
    st, _ = get('A', f'communities/{comm2}/joinRequests')
    check('owner lists join queue', st == 200, f'http {st}')
    st = notify('C', a, 'community_join_request', comm2,
                'E2E Pilot Neighbours')
    check('join request notification verified', st == 200, f'http {st}')
    st = update('B', f'communities/{comm2}', {'memberIds': [a, c]})
    check('non-leader cannot approve join', st == 403, f'http {st}')
    st = update('A', f'communities/{comm2}/joinRequests/{c}',
                {'status': 'rejected'})
    check('owner rejects join request', st == 200, f'http {st}')
    st = notify('A', c, 'community_join_rejected', comm2,
                'E2E Pilot Neighbours')
    check('rejection notification verified', st == 200, f'http {st}')
    st = delete('C', f'communities/{comm2}/joinRequests/{c}')
    check('requester withdraws rejected request', st == 200, f'http {st}')
    st = create('C', f'communities/{comm2}/joinRequests/{c}', {
        'uid': c, 'name': 'E2E Outsider', 'status': 'pending',
        'inviteCode': '', 'createdAt': now_iso()})
    check('requester retries after rejection', st == 200, f'http {st}')
    st = commit('A', [
        (f'communities/{comm2}', {'memberIds': [a, c]}, (), True,
         ['memberIds']),
        (f'communities/{comm2}/joinRequests/{c}', None, (), None, None)])
    check('owner approves (add member + consume request)', st == 200,
          f'http {st}')
    st = notify('A', c, 'community_join_approved', comm2,
                'E2E Pilot Neighbours')
    check('approval notification verified', st == 200, f'http {st}')
    st, _ = get('C', f'requests/{gated}')
    check('approved member reads community-only listing', st == 200,
          f'http {st}')
    st, ids = run_query('C', 'communityId', comm2)
    check('member community feed query includes gated listing',
          st == 200 and gated in ids, f'http {st}')

    # Invite code join for B (bypasses approval), wrong code denied.
    st = create('B', f'communities/{comm2}/joinRequests/{b}', {
        'uid': b, 'name': 'E2E Member', 'status': 'approved',
        'inviteCode': 'WRON-GCOD-E99', 'createdAt': now_iso()},
        track=False)
    check('wrong invite code denied', st == 403, f'http {st}')
    st = create('B', f'communities/{comm2}/joinRequests/{b}', {
        'uid': b, 'name': 'E2E Member', 'status': 'approved',
        'inviteCode': code1, 'createdAt': now_iso()})
    check('valid invite code mints approved request', st == 200, f'http {st}')
    st = commit('B', [
        (f'communities/{comm2}', {'memberIds': [a, c, b]}, (), True,
         ['memberIds']),
        (f'communities/{comm2}/joinRequests/{b}', None, (), None, None)])
    st2, r = get('B', f'communities/{comm2}')
    members = [v.get('stringValue') for v in
               r.get('fields', {}).get('memberIds', {})
               .get('arrayValue', {}).get('values', [])]
    check('invite-code join consumes approval', b in members,
          f'http {st}/{st2}')

    # Regeneration invalidates the old code.
    code2 = 'E2EP-ILOT-02'
    st = commit('A', [(f'communities/{comm2}/private/invite',
                       {'code': code2}, ('updatedAt',), True,
                       ['code', 'updatedAt'])])
    check('owner regenerates invite code', st == 200, f'http {st}')
    st = commit('B', [
        (f'communities/{comm2}', {'memberIds': [a, c]}, (), True,
         ['memberIds']),
        (f'communities/{comm2}/joinRequests/{b}', None, (), None, None)])
    # A truncated first response retries into a 403 (already
    # left); verify the resulting state instead of the status.
    st2, r = get('B', f'communities/{comm2}')
    members = [v.get('stringValue') for v in
               r.get('fields', {}).get('memberIds', {})
               .get('arrayValue', {}).get('values', [])]
    check('member leaves approval community',
          st in (200, 403) and b not in members, f'http {st}/{st2}')
    st = create('B', f'communities/{comm2}/joinRequests/{b}', {
        'uid': b, 'name': 'E2E Member', 'status': 'approved',
        'inviteCode': code1, 'createdAt': now_iso()}, track=False)
    check('old invite code no longer works', st == 403, f'http {st}')
    st = create('B', f'communities/{comm2}/joinRequests/{b}', {
        'uid': b, 'name': 'E2E Member', 'status': 'approved',
        'inviteCode': code2, 'createdAt': now_iso()})
    check('new invite code works', st == 200, f'http {st}')
    st = commit('B', [
        (f'communities/{comm2}', {'memberIds': [a, c, b]}, (), True,
         ['memberIds']),
        (f'communities/{comm2}/joinRequests/{b}', None, (), None, None)])
    check('rejoin with new code', st == 200, f'http {st}')
    st, _ = get('B', f'communities/{comm2}/private/invite')
    check('plain member cannot read invite code', st == 403, f'http {st}')
    st = update('A', f'communities/{comm2}', {'moderatorIds': [b]})
    check('owner promotes moderator (pilot)', st == 200, f'http {st}')
    st, _ = get('B', f'communities/{comm2}/private/invite')
    check('moderator reads invite code', st == 200, f'http {st}')

    # Community chat: members only, pin, photo, moderation, report.
    def cmsg(actor, mid, text, kind='text', pinned=False):
        fields = {'applicationId': comm2, 'senderId': users[actor]['uid'],
                  'senderName': users[actor]['name'], 'text': text,
                  'createdAt': now_iso(), 'read': False, 'kind': kind}
        if pinned:
            fields['pinned'] = True
        return create(actor, f'communities/{comm2}/messages/{mid}', fields)

    st = cmsg('A', 'pin1', 'Welcome neighbours', pinned=True)
    check('owner posts pinned community message', st == 200, f'http {st}')
    st = cmsg('C', 'msg-c', 'Hello from C')
    check('member posts community message', st == 200, f'http {st}')
    st = cmsg('C', 'msg-c-pin', 'sneaky pin', pinned=True)
    check('plain member cannot post pinned', st == 403, f'http {st}')
    st, _ = get('D', f'communities/{comm2}/messages')
    check('non-member cannot read community chat', st == 403, f'http {st}')
    st = cmsg('D', 'msg-d', 'intruder')
    check('non-member cannot post community chat', st == 403, f'http {st}')
    st = create('C', 'chatPhotos/e2epilotphoto', {
        'senderId': c, 'scope': 'community', 'scopeId': comm2,
        'data': 'aGVsbG8='}, ts_fields=('createdAt',))
    check('member uploads community chat photo', st == 200, f'http {st}')
    st = cmsg('C', 'e2epilotphoto', '', kind='photo')
    check('member posts photo message', st == 200, f'http {st}')
    st, _ = get('B', 'chatPhotos/e2epilotphoto')
    check('member reads community chat photo', st == 200, f'http {st}')
    st, _ = get('D', 'chatPhotos/e2epilotphoto')
    check('non-member cannot read community chat photo', st == 403,
          f'http {st}')
    st = update('C', f'communities/{comm2}/messages/msg-c',
                {'pinned': True})
    check('plain member cannot pin message', st == 403, f'http {st}')
    st = update('B', f'communities/{comm2}/messages/msg-c',
                {'pinned': True})
    check('moderator pins message', st == 200, f'http {st}')
    st = create('B', f'reports/report_{b}_message_msg-c', {
        'listingId': '', 'ownerId': c, 'reporterId': b, 'reason': 'spam',
        'status': 'open', 'targetType': 'message', 'targetId': 'msg-c',
        'scope': 'community', 'scopeId': comm2},
        ts_fields=('createdAt',))
    check('member reports community message', st == 200, f'http {st}')
    st = delete('A', f'communities/{comm2}/messages/msg-c')
    check('owner moderates (deletes) member message', st == 200,
          f'http {st}')
    st = create('C', f'users/{c}/readState/community_{comm2}', {},
                ts_fields=('lastReadAt',))
    check('member writes community readState marker', st == 200,
          f'http {st}')

    # Member application + group chat gate after leaving community.
    st = create('C', f'applications/{gated}_{c}', {
        'requestId': gated, 'ownerId': a, 'applicantId': c,
        'status': 'pending', 'intro': 'hi',
        'createdAt': now_iso()})
    check('member applies to community-only listing', st == 200,
          f'http {st}')
    st = update('A', f'applications/{gated}_{c}', {'status': 'active'})
    check('owner activates member application', st == 200, f'http {st}')
    st = update('A', f'requests/{gated}', {'participants': [a, c]})
    check('owner selects member into group', st == 200, f'http {st}')
    st = create('C', f'requests/{gated}/groupMessages/gm1', {
        'applicationId': gated, 'senderId': c, 'senderName': 'E2E Outsider',
        'text': 'group hi', 'createdAt': now_iso(), 'read': False,
        'kind': 'text'})
    check('participant posts group message', st == 200, f'http {st}')
    st = commit('C', [
        (f'communities/{comm2}', {'memberIds': [a, b]}, (), True,
         ['memberIds']),
        (f'communities/{comm2}/joinRequests/{c}', None, (), None, None)])
    check('member leaves community (pilot)', st == 200, f'http {st}')
    st, _ = get('C', f'requests/{gated}/groupMessages')
    check('ex-member loses group chat of community-only listing',
          st == 403, f'http {st}')
    st, _ = get('C', f'requests/{gated}')
    check('ex-member loses community-only listing read', st == 403,
          f'http {st}')

    # Member removal detaches their listings (bug 2026-12-26):
    # B (moderator/member) posts public + community-only listings.
    bpub = f'e2epilot{ts}bpub'
    st = listing2('B', 'bpub', comm2, 'E2E Pilot Neighbours', 'public')
    check('member posts public tagged listing', st == 200, f'http {st}')
    bgated = f'e2epilot{ts}bgated'
    st = listing2('B', 'bgated', comm2, 'E2E Pilot Neighbours', 'community')
    check('member posts community-only listing (removal)', st == 200,
          f'http {st}')
    st, ids = run_query('A', 'communityId', comm2)
    check('community feed shows member listings before removal',
          st == 200 and bpub in ids and bgated in ids, f'http {st}')
    # Negative: non-leader cannot detach someone else's listing.
    st = update('C', f'requests/{bgated}',
                {'communityId': '', 'communityName': '',
                 'visibility': 'public', 'status': 'closed'})
    check('non-leader cannot detach listing', st == 403, f'http {st}')
    # Negative: leader cannot close a public listing via detach.
    st = update('A', f'requests/{bpub}',
                {'communityId': '', 'communityName': '',
                 'visibility': 'public', 'status': 'closed'})
    check('leader cannot close public listing via detach', st == 403,
          f'http {st}')
    # Negative: leader cannot edit other fields via detach.
    st = update('A', f'requests/{bgated}',
                {'communityId': '', 'communityName': '',
                 'visibility': 'public', 'status': 'closed',
                 'title': 'hijacked'})
    check('leader detach cannot edit title', st == 403, f'http {st}')
    # Removal batch exactly as the client writes it.
    st = commit('A', [
        (f'communities/{comm2}', {'memberIds': [a],
                                  'moderatorIds': []}, (), True,
         ['memberIds', 'moderatorIds']),
        (f'communities/{comm2}/joinRequests/{b}', None, (), None, None),
        (f'requests/{bpub}',
         {'communityId': '', 'communityName': '',
          'visibility': 'public', 'status': 'open'}, (), True,
         ['communityId', 'communityName', 'visibility', 'status']),
        (f'requests/{bgated}',
         {'communityId': '', 'communityName': '',
          'visibility': 'public', 'status': 'closed'}, (), True,
         ['communityId', 'communityName', 'visibility', 'status'])])
    # Truncated-response retry can 403 after landing; the state
    # checks below (feed empty, listings detached/closed) are
    # the real assertion, so accept either status here.
    check('owner removes member + detaches listings',
          st in (200, 403), f'http {st}')
    st = notify('A', b, 'community_listing_removed', comm2,
                'E2E Pilot Neighbours')
    check('removed owner notified', st == 200, f'http {st}')
    st, ids = run_query('A', 'communityId', comm2)
    check('community feed no longer shows removed member listings',
          st == 200 and bpub not in ids and bgated not in ids,
          f'http {st}')
    st, r = get('D', f'requests/{bpub}')
    fields = r.get('fields', {}) if isinstance(r, dict) else {}
    check('public listing survives untagged + open',
          st == 200
          and fields.get('communityId', {}).get('stringValue') == ''
          and fields.get('status', {}).get('stringValue') == 'open',
          f'http {st}')
    st, r = get('B', f'requests/{bgated}')
    fields = r.get('fields', {}) if isinstance(r, dict) else {}
    check('community-only listing closed, not deleted',
          st == 200
          and fields.get('communityId', {}).get('stringValue') == ''
          and fields.get('status', {}).get('stringValue') == 'closed',
          f'http {st}')
    st, _ = get('B', f'users/{b}/notifications/'
                     f'community_listing_removed_{comm2}_{a}_{ts}')
    check('owner can read removal notification', st == 200, f'http {st}')

    # ---- Legacy fail-closed regression (2026-12-27) ----
    # A community created before join modes existed has no
    # joinMode field: direct join must be denied (approval),
    # not allowed (open). A listing tagged with a community
    # before visibility existed has no visibility field: it
    # must be community-only, not public.
    comm3 = f'e2elegacy{ts}'
    st = create('A', f'communities/{comm3}', {
        'name': 'E2E Legacy Neighbours', 'areaLabel': 'Strijp, Eindhoven',
        'description': 'legacy', 'ownerId': a,
        'ownerName': 'E2E Owner', 'moderatorIds': [], 'memberIds': [a],
        'createdAt': now_iso()})
    check('legacy community (no joinMode) created', st == 200, f'http {st}')
    st = update('D', f'communities/{comm3}', {'memberIds': [a, d]})
    check('legacy community direct join denied (approval default)',
          st == 403, f'http {st}')
    st = create('D', f'communities/{comm3}/joinRequests/{d}', {
        'uid': d, 'name': 'E2E Stranger', 'status': 'pending',
        'inviteCode': '', 'createdAt': now_iso()})
    check('legacy community join request pending', st == 200, f'http {st}')
    st, r = get('A', f'communities/{comm3}')
    members = [v.get('stringValue') for v in
               r.get('fields', {}).get('memberIds', {})
               .get('arrayValue', {}).get('values', [])]
    check('pending requester is not a member yet',
          st == 200 and d not in members, f'http {st}')
    legacy_gated = f'e2elegacy{ts}gated'
    st = listing2('A', 'legacygated', comm3, 'E2E Legacy Neighbours', None)
    # listing2 writes requests/e2epilot{ts}legacygated
    legacy_gated = f'e2epilot{ts}legacygated'
    check('legacy tagged listing (no visibility) created',
          st == 200, f'http {st}')
    st, _ = get('D', f'requests/{legacy_gated}')
    check('non-member cannot read legacy tagged listing', st == 403,
          f'http {st}')
    st, _ = get('A', f'requests/{legacy_gated}')
    check('owner reads legacy tagged listing', st == 200, f'http {st}')
    st, ids = run_query('D', 'communityId', comm3)
    check('non-member community query excludes legacy tagged listing',
          legacy_gated not in ids, f'http {st} ids={len(ids)}')
    st, ids = run_query('D')
    check('unfiltered query excludes legacy tagged listing',
          legacy_gated not in ids, f'http {st} ids={len(ids)}')
    # Owner backfill (client migration) must write community,
    # and even explicit community keeps the gate.
    st = update('A', f'requests/{legacy_gated}',
                {'visibility': 'community'})
    check('owner backfills legacy tagged as community-only',
          st == 200, f'http {st}')
    st, _ = get('D', f'requests/{legacy_gated}')
    check('still gated after backfill', st == 403, f'http {st}')
    # Owner approves D: only then D may read it.
    st = commit('A', [
        (f'communities/{comm3}', {'memberIds': [a, d]}, (), True,
         ['memberIds']),
        (f'communities/{comm3}/joinRequests/{d}', None, (), None, None)])
    check('owner approves legacy join request', st == 200, f'http {st}')
    st, _ = get('D', f'requests/{legacy_gated}')
    check('approved member reads legacy tagged listing', st == 200,
          f'http {st}')
    # Explicit open community still joins directly (owner choice).
    comm4 = f'e2eopen{ts}'
    st = create('A', f'communities/{comm4}', {
        'name': 'E2E Open Neighbours', 'areaLabel': 'Eindhoven',
        'description': 'open', 'ownerId': a, 'ownerName': 'E2E Owner',
        'moderatorIds': [], 'memberIds': [a], 'joinMode': 'open',
        'createdAt': now_iso()})
    check('explicit open community created', st == 200, f'http {st}')
    st = update('C', f'communities/{comm4}', {'memberIds': [a, c]})
    st2, r = get('C', f'communities/{comm4}')
    members = [v.get('stringValue') for v in
               r.get('fields', {}).get('memberIds', {})
               .get('arrayValue', {}).get('values', [])]
    check('explicit open community direct join allowed',
          st in (200, 403) and c in members, f'http {st}/{st2}')
    # Owner toggles open -> approval; persistence + gate follow.
    st = update('A', f'communities/{comm4}', {'joinMode': 'approval'})
    check('owner toggles joinMode to approval', st == 200, f'http {st}')
    st = update('B', f'communities/{comm4}', {'memberIds': [a, c, b]})
    check('direct join denied after approval toggle', st == 403,
          f'http {st}')
    # ---- Community deletion cascade (admin/owner path) ----
    # Admins delete any community (rules isAdmin clause on the
    # community, subcollections, invite and chat media); a temp
    # account cannot mint itself an admins doc, so this exercises
    # the same cascade as the owner and pins non-owner denial.
    comm5 = f'e2edel{ts}'
    st = create('A', f'communities/{comm5}', {
        'name': 'E2E Delete Neighbours', 'areaLabel': 'Eindhoven',
        'description': 'delete cascade', 'ownerId': a,
        'ownerName': 'E2E Owner', 'moderatorIds': [], 'memberIds': [a],
        'joinMode': 'approval', 'createdAt': now_iso()})
    check('delete-cascade community created', st == 200, f'http {st}')
    announcement('A', comm5, 'ann-del')
    st = create('A', f'communities/{comm5}/messages/msg-del', {
        'applicationId': comm5, 'senderId': a,
        'senderName': 'E2E Owner', 'text': '', 'kind': 'photo',
        'createdAt': now_iso(), 'read': False, 'pinned': False})
    check('delete-cascade photo message created', st == 200, f'http {st}')
    st = create('A', 'chatPhotos/msg-del', {
        'senderId': a, 'scope': 'community', 'scopeId': comm5,
        'data': 'AAAA'}, ts_fields=('createdAt',))
    check('delete-cascade chat photo created', st == 200, f'http {st}')
    st = create('A', f'communities/{comm5}/private/invite',
                {'code': 'E2ED-EL01-01'}, ts_fields=('updatedAt',))
    check('delete-cascade invite created', st == 200, f'http {st}')
    st = listing2('A', 'delcascade', comm5, 'E2E Delete Neighbours',
                  'community')
    del_listing = f'e2epilot{ts}delcascade'
    check('delete-cascade listing created', st == 200, f'http {st}')

    # Report-based admin access: non-admins cannot mint grants
    # or read the audit log; community-only content stays gated.
    st = create('B', f'adminAccess/listing_{del_listing}', {
        'adminUid': b, 'reportId': 'report_fake', 'targetType': 'listing',
        'targetId': del_listing, 'communityId': comm5,
        'action': 'view'}, ts_fields=('createdAt', 'lastAccessAt'),
        track=False)
    check('non-admin cannot create admin access grant', st == 403,
          f'http {st}')
    st, _ = get('B', 'adminAccess')
    check('non-admin cannot list audit log', st == 403, f'http {st}')
    st = delete('B', f'communities/{comm5}')
    check('non-owner non-admin cannot delete community', st == 403,
          f'http {st}')
    # Client cascade order: detach listing, media, subcollections,
    # invite, then the community document.
    st = update('A', f'requests/{del_listing}', {
        'communityId': '', 'communityName': '',
        'visibility': 'public', 'status': 'closed'})
    check('cascade detaches community-only listing closed',
          st == 200, f'http {st}')
    for path in ['chatPhotos/msg-del',
                 f'communities/{comm5}/messages/msg-del',
                 f'communities/{comm5}/announcements/ann-del',
                 f'communities/{comm5}/private/invite',
                 f'communities/{comm5}']:
        st = delete('A', path)
        check(f'cascade deletes {path.split("/")[0]}', st == 200,
              f'http {st}')
    st, _ = get('A', f'communities/{comm5}')
    check('deleted community gone', st == 404, f'http {st}')
    st, _ = get('A', 'chatPhotos/msg-del')
    check('deleted chat photo gone', st in (403, 404), f'http {st}')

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
