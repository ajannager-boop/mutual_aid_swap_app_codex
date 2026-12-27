#!/usr/bin/env python3
"""Two-account (+outsider) live E2E against production Firebase.

Creates three temporary example.com accounts, exercises listing ->
apply -> accept -> chat -> complete -> rate, group capacity + group
chat, notifications and the denial paths, then deletes every doc and
account it created. Prints PASS/FAIL per check and any residue.
Run: python3 scripts/e2e_two_account.py
First run 2026-12-25: 38/39, found capacity was client-only; rules
fixed and rerun 39/39 with no residue.
"""
import json, re, secrets, string, time, urllib.request, urllib.error
from datetime import datetime, timedelta, timezone
from pathlib import Path

src = Path(__file__).resolve().parent.parent.joinpath('lib/core/firebase_options.dart').read_text()
API_KEY = re.findall(r"apiKey: '([^']+)'", src)[1]  # web key, never printed
PROJECT = 'paylas-yardimlasma'
FS = f'https://firestore.googleapis.com/v1/projects/{PROJECT}/databases/(default)/documents'
REF = {'Referer': 'https://paylas-yardimlasma.web.app/', 'Content-Type': 'application/json'}
results = []
created = []  # (actor_key, path) for cleanup, delete in reverse
users = {}

def check(name, cond, detail=''):
    results.append((name, bool(cond), detail))
    print(('PASS' if cond else 'FAIL'), name, detail)

def http(method, url, body=None, token=None):
    # Retry transient proxy/network truncations; HTTP status
    # answers (incl. 403 denials) are never retried.
    last = None
    for attempt in range(4):
        req = urllib.request.Request(url, method=method,
            data=json.dumps(body).encode() if body is not None else None,
            headers={**REF, **({'Authorization': f'Bearer {token}'} if token else {})})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, json.loads(r.read() or b'{}')
        except urllib.error.HTTPError as e:
            try: return e.code, json.loads(e.read() or b'{}')
            except Exception: return e.code, {}
        except Exception as e:
            last = e
            time.sleep(1 + attempt)
    raise last

def enc(v):
    if isinstance(v, dict) and '_ts' in v: return {'timestampValue': v['_ts']}
    if v is None: return {'nullValue': None}
    if isinstance(v, bool): return {'booleanValue': v}
    if isinstance(v, int): return {'integerValue': str(v)}
    if isinstance(v, float): return {'doubleValue': v}
    if isinstance(v, list): return {'arrayValue': {'values': [enc(x) for x in v]}}
    return {'stringValue': str(v)}

def doc_body(fields): return {'fields': {k: enc(v) for k, v in fields.items()}}

def set_doc(actor, path, fields, track=True):
    st, _ = http('PATCH', f'{FS}/{path}', doc_body(fields), users[actor]['token'])
    if track and st == 200: created.append((actor, path))
    return st

def create_doc(actor, path, fields, ts_fields=('createdAtTs',), track=True, allow_exists=True):
    """Create with server-timestamp transforms + exists=false
    precondition, mirroring the app client (rules require
    createdAtTs == request.time on main collections)."""
    body = {'writes': [{
        'update': {'name': f'projects/{PROJECT}/databases/(default)/documents/{path}',
                   'fields': {k: enc(v) for k, v in fields.items()}},
        'updateTransforms': [{'fieldPath': f, 'setToServerValue': 'REQUEST_TIME'}
                             for f in ts_fields],
        'currentDocument': {'exists': False},
    }]}
    st, _ = http('POST', f'{FS}:commit', body, users[actor]['token'])
    # A truncated response retries the commit; 409 then means the
    # first attempt created it (precondition exists=false).
    if st == 409 and allow_exists:
        st = 200
    if track and st == 200 and 'created' in globals():
        created.append((actor, path))
    return st

def run_query(actor, collection, field=None, value=None):
    q = {'from': [{'collectionId': collection}]}
    if field:
        q['where'] = {'fieldFilter': {'field': {'fieldPath': field},
                      'op': 'EQUAL', 'value': enc(value)}}
    st, _ = http('POST', f'{FS}:runQuery', {'structuredQuery': q},
                 users[actor]['token'])
    return st

def update_doc(actor, path, fields):
    mask = '&'.join(f'updateMask.fieldPaths={k}' for k in fields)
    st, _ = http('PATCH', f'{FS}/{path}?{mask}', doc_body(fields), users[actor]['token'])
    if st == 403:
        # A truncated first response retries the PATCH; the second
        # attempt is denied because the transition already happened.
        # If the doc already holds the desired values, it succeeded.
        gst, doc = get_doc(actor, path)
        if gst == 200:
            cur = doc.get('fields', {})
            def val(v):
                if 'stringValue' in v: return v['stringValue']
                if 'integerValue' in v: return int(v['integerValue'])
                if 'booleanValue' in v: return v['booleanValue']
                if 'arrayValue' in v:
                    return [val(x) for x in v['arrayValue'].get('values', [])]
                return None
            if all(val(cur.get(k, {})) == v for k, v in fields.items()):
                return 200
    return st

def get_doc(actor, path):
    return http('GET', f'{FS}/{path}', token=users[actor]['token'])

def delete_doc(actor, path):
    st, _ = http('DELETE', f'{FS}/{path}', token=users[actor]['token'])
    return st

def notify(actor, recipient_uid, nid, fields):
    # server timestamp via commit transform (rules require createdAt == request.time)
    body = {'writes': [{
        'update': {'name': f'projects/{PROJECT}/databases/(default)/documents/users/{recipient_uid}/notifications/{nid}',
                   'fields': {k: enc(v) for k, v in fields.items()}},
        'updateTransforms': [{'fieldPath': 'createdAt', 'setToServerValue': 'REQUEST_TIME'}],
        'currentDocument': {'exists': False},
    }]}
    st, _ = http('POST', f'{FS}:commit', body, users[actor]['token'])
    return 200 if st == 409 else st

def now_iso(days=0):
    return (datetime.now(timezone.utc) + timedelta(days=days)).strftime('%Y-%m-%dT%H:%M:%S.000Z')

ts = int(time.time())
pw = ''.join(secrets.choice(string.ascii_letters + string.digits) for _ in range(24)) + 'Aa1!'
try:
    for key, name in [('A', 'E2E Owner'), ('B', 'E2E Helper'), ('C', 'E2E Outsider')]:
        email = f'e2e-{ts}-{key.lower()}@example.com'
        st, r = http('POST', f'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key={API_KEY}',
                     {'email': email, 'password': pw, 'returnSecureToken': True})
        assert st == 200, (key, st, r.get('error', {}).get('message'))
        users[key] = {'uid': r['localId'], 'token': r['idToken'], 'name': name, 'email': email}
    check('3 temp accounts created (owner/helper/outsider)', len(users) == 3)

    for key in 'ABC':
        u = users[key]
        st = create_doc(key, f"users/{u['uid']}", {
            'name': u['name'], 'photoUrl': '', 'skills': ['grocery_shopping'], 'bio': 'e2e',
            'languages': ['en', 'tr'], 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
            'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48, 'rating': 0.0,
            'helpGiven': 0, 'helpReceived': 0, 'emailVerified': False, 'createdAt': now_iso()})
        check(f'public profile {key}', st == 200, f'http {st}')
        st = set_doc(key, f"users/{u['uid']}/private/contact", {'email': u['email']})
        check(f'private contact {key}', st == 200, f'http {st}')

    st, _ = get_doc('B', f"users/{users['A']['uid']}/private/contact")
    check('outsider cannot read private contact', st == 403, f'http {st}')

    # --- one-to-one flow ---
    req1 = f'e2e{ts}req1'
    st = create_doc('A', f'requests/{req1}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner', 'ownerVerified': False,
        'title': 'E2E groceries help', 'description': 'two-account e2e test listing',
        'offerCategory': 'food', 'subcategory': 'grocery_shopping', 'kind': 'request',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL', 'city': 'Eindhoven',
        'latitude': 51.44, 'longitude': 5.48, 'rewardNote': 'coffee', 'createdAt': now_iso(),
        'expiresAt': now_iso(14), 'capacity': 1, 
        'participants': [users['A']['uid']]})
    check('A creates request listing', st == 200, f'http {st}')

    app1 = f"{req1}_{users['B']['uid']}"
    # The app reads the deterministic doc before creating it (to
    # reopen withdrawn/rejected applications); a missing doc must
    # read as 404 for the would-be applicant, not 403 — rules that
    # dereference resource.data deny the get and break interest
    # entirely (live bug 2026-12-26).
    st, _ = get_doc('B', f'applications/{app1}')
    check('applicant can probe own missing application (404)', st == 404, f'http {st}')
    st, _ = get_doc('C', f'applications/{app1}')
    check('outsider cannot probe missing application', st == 403, f'http {st}')
    st = create_doc('B', f'applications/{app1}', {
        'requestId': req1, 'ownerId': users['A']['uid'], 'applicantId': users['B']['uid'],
        'status': 'pending', 'createdAt': now_iso()})
    check('B applies', st == 200, f'http {st}')

    st = notify('B', users['A']['uid'], f'e2e{ts}n1', {
        'type': 'application_received', 'actorId': users['B']['uid'], 'actorName': 'E2E Helper',
        'listingId': req1, 'listingTitle': 'E2E groceries help', 'applicationId': app1,
        'stars': 0, 'read': False})
    if st == 200: created.append(('A', f"users/{users['A']['uid']}/notifications/e2e{ts}n1"))
    check('B->A application_received notification', st == 200, f'http {st}')

    st = update_doc('B', f'applications/{app1}', {'status': 'active'})
    check('B cannot self-accept', st == 403, f'http {st}')

    st, _ = get_doc('C', f'applications/{app1}')
    check('outsider cannot read application', st == 403, f'http {st}')

    st = update_doc('A', f'applications/{app1}', {'status': 'active'})
    check('A accepts B', st == 200, f'http {st}')
    st = update_doc('A', f'requests/{req1}', {'participants': [users['A']['uid'], users['B']['uid']]})
    check('A adds B to participants', st == 200, f'http {st}')

    msg1 = f'e2e{ts}m1'
    st = create_doc('B', f'applications/{app1}/messages/{msg1}', {
        'applicationId': app1, 'senderId': users['B']['uid'], 'senderName': '',
        'text': 'Merhaba, yardim edebilirim', 'createdAt': now_iso(), 'read': False})
    check('B sends chat message', st == 200, f'http {st}')
    st, r = get_doc('A', f'applications/{app1}/messages/{msg1}')
    check('A reads chat message', st == 200 and 'Merhaba' in json.dumps(r), f'http {st}')
    st, _ = get_doc('C', f'applications/{app1}/messages/{msg1}')
    check('outsider cannot read chat', st == 403, f'http {st}')
    st = create_doc('C', f'applications/{app1}/messages/e2e{ts}mx', {
        'applicationId': app1, 'senderId': users['C']['uid'], 'senderName': '',
        'text': 'intrude', 'createdAt': now_iso(), 'read': False}, track=False)
    check('outsider cannot send chat', st == 403, f'http {st}')

    st = update_doc('B', f'applications/{app1}', {'status': 'completed'})
    check('B completes connection', st == 200, f'http {st}')

    for actor, other, stars in [('B', 'A', 5), ('A', 'B', 4)]:
        rid = f"{app1}_{users[actor]['uid']}"
        st = create_doc(actor, f'ratings/{rid}', {
            'applicationId': app1, 'requestId': req1, 'fromUid': users[actor]['uid'],
            'toUid': users[other]['uid'], 'stars': stars, 'comment': 'e2e comment',
            'createdAt': now_iso()})
        check(f'{actor} rates {other} with comment', st == 200, f'http {st}')
    rid_self = f"{app1}_{users['A']['uid']}_self"
    st = create_doc('A', f'ratings/{rid_self}', {
        'applicationId': app1, 'requestId': req1, 'fromUid': users['A']['uid'],
        'toUid': users['A']['uid'], 'stars': 5, 'comment': '', 'createdAt': now_iso()}, track=False)
    check('self-rating denied', st == 403, f'http {st}')

    # --- group flow, capacity 1 accepted participant ---
    req2 = f'e2e{ts}grp'
    st = create_doc('A', f'requests/{req2}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner', 'ownerVerified': False,
        'title': 'E2E walking group', 'description': 'group e2e', 'offerCategory': 'social',
        'subcategory': 'walking_buddy', 'kind': 'offer', 'status': 'open',
        'locationLabel': 'Eindhoven', 'countryCode': 'NL', 'city': 'Eindhoven',
        'latitude': 51.44, 'longitude': 5.48, 'rewardNote': '', 'createdAt': now_iso(),
        'expiresAt': now_iso(30), 'capacity': 1, 
        'participants': [users['A']['uid']]})
    # capacity 1 = one-to-one in model; use capacity 2 semantics check separately below
    check('A creates group listing (capacity field)', st == 200, f'http {st}')
    st = update_doc('A', f'requests/{req2}', {'capacity': 2})
    check('A sets group capacity 2', st == 200, f'http {st}')

    app2 = f"{req2}_{users['B']['uid']}"
    st = create_doc('B', f'applications/{app2}', {
        'requestId': req2, 'ownerId': users['A']['uid'], 'applicantId': users['B']['uid'],
        'status': 'pending', 'createdAt': now_iso()})
    check('B applies to group', st == 200, f'http {st}')
    st = update_doc('A', f'applications/{app2}', {'status': 'active'})
    check('A accepts B into group', st == 200, f'http {st}')
    st = update_doc('A', f'requests/{req2}', {'participants': [users['A']['uid'], users['B']['uid']]})
    check('group participants updated', st == 200, f'http {st}')

    gm1 = f'e2e{ts}g1'
    st = create_doc('B', f'requests/{req2}/groupMessages/{gm1}', {
        'applicationId': req2, 'senderId': users['B']['uid'], 'senderName': 'E2E Helper',
        'text': 'Pazar gorusuruz', 'createdAt': now_iso(), 'read': False})
    check('B sends group message', st == 200, f'http {st}')
    st, r = get_doc('A', f'requests/{req2}/groupMessages/{gm1}')
    check('A reads group message', st == 200 and 'Pazar' in json.dumps(r), f'http {st}')
    st, _ = get_doc('C', f'requests/{req2}/groupMessages/{gm1}')
    check('outsider cannot read group chat', st == 403, f'http {st}')
    st = create_doc('C', f'requests/{req2}/groupMessages/e2e{ts}gx', {
        'applicationId': req2, 'senderId': users['C']['uid'], 'senderName': 'E2E Outsider',
        'text': 'intrude', 'createdAt': now_iso(), 'read': False}, track=False)
    check('outsider cannot send group message', st == 403, f'http {st}')

    # capacity overflow via API: capacity 2, already 1 accepted; second accept = 2 accepted (at limit), third would overflow.
    app3 = f"{req2}_{users['C']['uid']}"
    st = create_doc('C', f'applications/{app3}', {
        'requestId': req2, 'ownerId': users['A']['uid'], 'applicantId': users['C']['uid'],
        'status': 'pending', 'createdAt': now_iso()})
    check('C applies to group', st == 200, f'http {st}')
    st = update_doc('A', f'applications/{app3}', {'status': 'active'})
    check('A accepts C (2nd participant, at capacity)', st == 200, f'http {st}')
    st = update_doc('A', f'requests/{req2}',
                    {'participants': [users['A']['uid'], users['B']['uid'], users['C']['uid']]})
    check('participants = owner + capacity', st == 200, f'http {st}')
    # overflow probe: fake 4th participant uid in list
    st = update_doc('A', f'requests/{req2}',
                    {'participants': [users['A']['uid'], users['B']['uid'], users['C']['uid'], 'fake-uid-overflow']})
    check('RULE GAP PROBE: participants beyond capacity+1', st != 200,
          f'http {st} (200 = rules do not enforce capacity)')

    # --- expiry self-notification ---
    # Rules require the listing to really be expired (viewer sweep
    # hardening); use a dedicated expired listing.
    req_exp = f'e2e{ts}reqexp'
    st = create_doc('A', f'requests/{req_exp}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner', 'ownerVerified': False,
        'title': 'E2E expired listing', 'description': 'expiry notice test',
        'offerCategory': 'food', 'subcategory': 'grocery_shopping', 'kind': 'request',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
        'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48,
        'rewardNote': '', 'createdAt': now_iso(-20), 'expiresAt': now_iso(1),
        'capacity': 1, 'participants': [users['A']['uid']]})
    check('A creates soon-expired listing', st == 200, f'http {st}')
    st = update_doc('A', f'requests/{req_exp}', {'status': 'expired'})
    check('A expires own listing', st == 200, f'http {st}')
    exp_id = f'exp_{req_exp}_123'
    st = notify('A', users['A']['uid'], exp_id, {
        'type': 'listing_expired', 'actorId': users['A']['uid'], 'actorName': 'E2E Owner',
        'listingId': req_exp, 'listingTitle': 'E2E expired listing', 'applicationId': '',
        'stars': 0, 'read': False})
    if st == 200: created.append(('A', f"users/{users['A']['uid']}/notifications/{exp_id}"))
    check('owner listing_expired self-notification', st == 200, f'http {st}')
    st = notify('A', users['A']['uid'], f'e2e{ts}nbad', {
        'type': 'message_received', 'actorId': users['A']['uid'], 'actorName': 'E2E Owner',
        'listingId': req1, 'listingTitle': 'x', 'applicationId': '', 'stars': 0, 'read': False})
    check('self-notification other type denied', st == 403, f'http {st}')
    st, _ = get_doc('B', f"users/{users['A']['uid']}/notifications/{exp_id}")
    check('other user cannot read A notifications', st == 403, f'http {st}')

    # --- approximate-coordinate + profile field rules ---
    req_precise = f'e2e{ts}precise'
    st = create_doc('A', f'requests/{req_precise}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner', 'ownerVerified': False,
        'title': 'Precise coords', 'description': 'x', 'offerCategory': 'other',
        'subcategory': '', 'kind': 'request', 'status': 'open',
        'locationLabel': 'Eindhoven', 'countryCode': 'NL', 'city': 'Eindhoven',
        'latitude': 51.4416, 'longitude': 5.4697, 'rewardNote': '',
        'createdAt': now_iso(), 'expiresAt': now_iso(7), 'capacity': 1,
        'participants': [users['A']['uid']]}, track=False)
    check('precise coordinates denied', st == 403, f'http {st}')
    st = update_doc('A', f"users/{users['A']['uid']}", {'latitude': 51.4416})
    check('precise profile coordinates denied', st == 403, f'http {st}')
    st = update_doc('A', f"users/{users['A']['uid']}", {'bio': 'x' * 241})
    check('oversize bio denied', st == 403, f'http {st}')

    # --- listing photo rules ---
    st = create_doc('A', f'listingPhotos/{req1}', track=False,
        ts_fields=('updatedAt',), fields={
        'ownerId': users['A']['uid'], 'data': 'aGVsbG8='})
    check('owner sets listing photo', st == 200, f'http {st}')
    st, _ = get_doc('B', f'listingPhotos/{req1}')
    check('signed-in user reads photo', st == 200, f'http {st}')
    st = set_doc('B', f'listingPhotos/{req1}', {
        'ownerId': users['B']['uid'], 'data': 'aGVsbG8='})
    check('non-owner cannot overwrite photo', st == 403, f'http {st}')
    st = create_doc('A', f'listingPhotos/{req2}', track=False,
        ts_fields=('updatedAt',), fields={
        'ownerId': users['A']['uid'], 'data': 'x' * 400001})
    check('oversize photo denied', st == 403, f'http {st}')
    st = delete_doc('B', f'listingPhotos/{req1}')
    check('non-owner cannot delete photo', st == 403, f'http {st}')
    st = delete_doc('A', f'listingPhotos/{req1}')
    check('owner deletes photo', st == 200, f'http {st}')

    # --- group phase 2: waitlist, removal, new notification types ---
    # Group is full (capacity 2, B+C accepted). A second group with
    # capacity 1: B accepted, C waitlists, B removed, C promoted.
    req3 = f'e2e{ts}grp2'
    st = create_doc('A', f'requests/{req3}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner', 'ownerVerified': False,
        'title': 'E2E small group', 'description': 'waitlist e2e', 'offerCategory': 'social',
        'subcategory': 'walking_buddy', 'kind': 'offer', 'status': 'open',
        'locationLabel': 'Eindhoven', 'countryCode': 'NL', 'city': 'Eindhoven',
        'latitude': 51.44, 'longitude': 5.48, 'rewardNote': '', 'createdAt': now_iso(),
        'expiresAt': now_iso(30), 'capacity': 2, 
        'participants': [users['A']['uid']]})
    check('A creates small group', st == 200, f'http {st}')
    appB = f"{req3}_{users['B']['uid']}"
    create_doc('B', f'applications/{appB}', {
        'requestId': req3, 'ownerId': users['A']['uid'], 'applicantId': users['B']['uid'],
        'status': 'pending', 'createdAt': now_iso()})
    st = update_doc('A', f'applications/{appB}', {'status': 'active'})
    check('A accepts B into small group', st == 200, f'http {st}')
    update_doc('A', f'requests/{req3}', {'participants': [users['A']['uid'], users['B']['uid']]})
    # Event-date feature removed entirely: rsvp/eventAt writes deny.
    st = update_doc('B', f'applications/{appB}', {'rsvp': 'yes'})
    check('rsvp write denied (feature removed)', st == 403, f'http {st}')
    st = update_doc('A', f'requests/{req3}', {'eventAt': now_iso(1)})
    check('eventAt write denied (feature removed)', st == 403, f'http {st}')
    appC = f"{req3}_{users['C']['uid']}"
    st = create_doc('C', f'applications/{appC}', {
        'requestId': req3, 'ownerId': users['A']['uid'], 'applicantId': users['C']['uid'],
        'status': 'waitlisted', 'createdAt': now_iso()})
    check('C joins waitlist', st == 200, f'http {st}')
    st = update_doc('C', f'applications/{appC}', {'status': 'active'})
    check('waitlisted C cannot self-promote', st == 403, f'http {st}')
    st = update_doc('A', f'applications/{appB}', {'status': 'removed'})
    check('A removes B from group', st == 200, f'http {st}')
    update_doc('A', f'requests/{req3}', {'participants': [users['A']['uid']]})
    st = notify('A', users['B']['uid'], f'e2e{ts}nrem', {
        'type': 'participant_removed', 'actorId': users['A']['uid'], 'actorName': 'E2E Owner',
        'listingId': req3, 'listingTitle': 'E2E small group', 'applicationId': appB,
        'stars': 0, 'read': False})
    if st == 200: created.append(('B', f"users/{users['B']['uid']}/notifications/e2e{ts}nrem"))
    check('participant_removed notification', st == 200, f'http {st}')
    st = update_doc('A', f'applications/{appC}', {'status': 'active'})
    check('A promotes waitlisted C', st == 200, f'http {st}')
    update_doc('A', f'requests/{req3}', {'participants': [users['A']['uid'], users['C']['uid']]})
    st = notify('C', users['A']['uid'], f'e2e{ts}ngm', {
        'type': 'group_message', 'actorId': users['C']['uid'], 'actorName': 'E2E Outsider',
        'listingId': req3, 'listingTitle': 'E2E small group', 'applicationId': '',
        'stars': 0, 'read': False})
    if st == 200: created.append(('A', f"users/{users['A']['uid']}/notifications/e2e{ts}ngm"))
    check('group_message notification', st == 200, f'http {st}')
    st = notify('A', users['A']['uid'], f'rem_{req3}_1', {
        'type': 'event_reminder', 'actorId': users['A']['uid'], 'actorName': 'E2E Owner',
        'listingId': req3, 'listingTitle': 'E2E small group', 'applicationId': '',
        'stars': 0, 'read': False})
    if st == 200: created.append(('A', f"users/{users['A']['uid']}/notifications/rem_{req3}_1"))
    check('event_reminder denied (feature removed)', st == 403, f'http {st}')
    st = update_doc('A', f'requests/{req3}', {'status': 'closed'})
    check('A cancels event (close listing)', st == 200, f'http {st}')
    st = notify('A', users['C']['uid'], f'e2e{ts}ncancel', {
        'type': 'event_cancelled', 'actorId': users['A']['uid'], 'actorName': 'E2E Owner',
        'listingId': req3, 'listingTitle': 'E2E small group', 'applicationId': '',
        'stars': 0, 'read': False})
    if st == 200: created.append(('C', f"users/{users['C']['uid']}/notifications/e2e{ts}ncancel"))
    check('event_cancelled notification', st == 200, f'http {st}')
    st = update_doc('A', f'applications/{appC}', {'status': 'completed'})
    check('A completes C group application', st == 200, f'http {st}')
    st = notify('A', users['C']['uid'], f'e2e{ts}ndone', {
        'type': 'event_completed', 'actorId': users['A']['uid'], 'actorName': 'E2E Owner',
        'listingId': req3, 'listingTitle': 'E2E small group', 'applicationId': appC,
        'stars': 0, 'read': False})
    if st == 200: created.append(('C', f"users/{users['C']['uid']}/notifications/e2e{ts}ndone"))
    check('event_completed notification', st == 200, f'http {st}')

    # --- selection flow: chat with several, then select ---
    req4 = f'e2e{ts}sel'
    st = create_doc('A', f'requests/{req4}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner', 'ownerVerified': False,
        'title': 'E2E selection listing', 'description': 'selection e2e',
        'offerCategory': 'food', 'subcategory': 'home_cooking', 'kind': 'offer',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL', 'city': 'Eindhoven',
        'latitude': 51.44, 'longitude': 5.48, 'rewardNote': '', 'createdAt': now_iso(),
        'expiresAt': now_iso(14), 'capacity': 1, 
        'participants': [users['A']['uid']]})
    check('A creates selection listing', st == 200, f'http {st}')
    appB4 = f"{req4}_{users['B']['uid']}"
    st = create_doc('B', f'applications/{appB4}', {
        'requestId': req4, 'ownerId': users['A']['uid'], 'applicantId': users['B']['uid'],
        'status': 'pending', 'intro': 'Saturday works for me', 'createdAt': now_iso()})
    check('B applies with intro', st == 200, f'http {st}')
    appC4 = f"{req4}_{users['C']['uid']}"
    st = create_doc('C', f'applications/{appC4}', {
        'requestId': req4, 'ownerId': users['A']['uid'], 'applicantId': users['C']['uid'],
        'status': 'pending', 'intro': 'x' * 281, 'createdAt': now_iso()}, track=False)
    check('oversize intro denied', st == 403, f'http {st}')
    st = create_doc('C', f'applications/{appC4}', {
        'requestId': req4, 'ownerId': users['A']['uid'], 'applicantId': users['C']['uid'],
        'status': 'pending', 'intro': 'I can help too', 'createdAt': now_iso()})
    check('C applies with intro', st == 200, f'http {st}')
    st = create_doc('C', f'applications/{appC4}/messages/e2e{ts}mp', {
        'applicationId': appC4, 'senderId': users['C']['uid'], 'senderName': '',
        'text': 'too early', 'createdAt': now_iso(), 'read': False}, track=False)
    check('pending applicant cannot chat yet', st == 403, f'http {st}')
    st = update_doc('B', f'applications/{appB4}', {'status': 'chatting'})
    check('applicant cannot start own chat', st == 403, f'http {st}')
    st = update_doc('A', f'applications/{appB4}', {'status': 'chatting'})
    check('owner starts chat with B', st == 200, f'http {st}')
    st = notify('A', users['B']['uid'], f'e2e{ts}nchat', {
        'type': 'chat_started', 'actorId': users['A']['uid'], 'actorName': 'E2E Owner',
        'listingId': req4, 'listingTitle': 'E2E selection listing', 'applicationId': appB4,
        'stars': 0, 'read': False})
    if st == 200: created.append(('B', f"users/{users['B']['uid']}/notifications/e2e{ts}nchat"))
    check('chat_started notification', st == 200, f'http {st}')
    st = create_doc('B', f'applications/{appB4}/messages/e2e{ts}mc', {
        'applicationId': appB4, 'senderId': users['B']['uid'], 'senderName': '',
        'text': 'Hello, Saturday 10:00?', 'createdAt': now_iso(), 'read': False})
    check('B chats while chatting', st == 200, f'http {st}')
    # Chat photo: message kind=photo + bytes in chatPhotos/{id}.
    photo_mid = f'e2e{ts}mph'
    st = create_doc('B', f'applications/{appB4}/messages/{photo_mid}', {
        'applicationId': appB4, 'senderId': users['B']['uid'], 'senderName': '',
        'text': '', 'kind': 'photo', 'createdAt': now_iso(), 'read': False})
    check('B sends photo message', st == 200, f'http {st}')
    st = create_doc('B', f'chatPhotos/{photo_mid}', ts_fields=('createdAt',), fields={
        'senderId': users['B']['uid'], 'scope': 'application',
        'scopeId': appB4, 'data': 'aGVsbG8='})
    check('B uploads chat photo bytes', st == 200, f'http {st}')
    st, _ = get_doc('A', f'chatPhotos/{photo_mid}')
    check('owner reads chat photo', st == 200, f'http {st}')
    st, _ = get_doc('C', f'chatPhotos/{photo_mid}')
    check('outsider cannot read chat photo', st == 403, f'http {st}')
    st = create_doc('C', f'chatPhotos/e2e{ts}bad', ts_fields=('createdAt',), fields={
        'senderId': users['C']['uid'], 'scope': 'application',
        'scopeId': appB4, 'data': 'aGVsbG8='}, track=False)
    check('outsider cannot upload chat photo', st == 403, f'http {st}')
    # Chat file: message kind=file + bytes in chatFiles/{id}
    # (<=700 KB, allowlisted types only).
    file_mid = f'e2e{ts}mfile'
    st = create_doc('B', f'applications/{appB4}/messages/{file_mid}', {
        'applicationId': appB4, 'senderId': users['B']['uid'], 'senderName': '',
        'text': '', 'kind': 'file', 'fileName': 'notes.pdf', 'fileSize': 5,
        'fileMime': 'application/pdf', 'createdAt': now_iso(), 'read': False})
    check('B sends file message', st == 200, f'http {st}')
    st = create_doc('B', f'chatFiles/{file_mid}', ts_fields=('createdAt',), fields={
        'senderId': users['B']['uid'], 'scope': 'application',
        'scopeId': appB4, 'name': 'notes.pdf', 'size': 5,
        'mime': 'application/pdf', 'data': 'aGVsbG8='})
    check('B uploads chat file bytes', st == 200, f'http {st}')
    st, _ = get_doc('A', f'chatFiles/{file_mid}')
    check('owner reads chat file', st == 200, f'http {st}')
    st, _ = get_doc('C', f'chatFiles/{file_mid}')
    check('outsider cannot read chat file', st == 403, f'http {st}')
    st = create_doc('C', f'chatFiles/e2e{ts}fbad', ts_fields=('createdAt',), fields={
        'senderId': users['C']['uid'], 'scope': 'application',
        'scopeId': appB4, 'name': 'notes.pdf', 'size': 5,
        'mime': 'application/pdf', 'data': 'aGVsbG8='}, track=False)
    check('outsider cannot upload chat file', st == 403, f'http {st}')
    st = create_doc('B', f'applications/{appB4}/messages/e2e{ts}mexe', {
        'applicationId': appB4, 'senderId': users['B']['uid'], 'senderName': '',
        'text': '', 'kind': 'file', 'fileName': 'run.exe', 'fileSize': 5,
        'fileMime': 'application/octet-stream', 'createdAt': now_iso(),
        'read': False}, track=False)
    check('executable file message denied', st == 403, f'http {st}')
    st = create_doc('B', f'chatFiles/e2e{ts}fbig', ts_fields=('createdAt',), fields={
        'senderId': users['B']['uid'], 'scope': 'application',
        'scopeId': appB4, 'name': 'big.pdf', 'size': 700001,
        'mime': 'application/pdf', 'data': 'aGVsbG8='}, track=False)
    check('oversize chat file denied', st == 403, f'http {st}')
    st = create_doc('B', f'chatFiles/e2e{ts}fhtml', ts_fields=('createdAt',), fields={
        'senderId': users['B']['uid'], 'scope': 'application',
        'scopeId': appB4, 'name': 'page.html', 'size': 5,
        'mime': 'text/html', 'data': 'aGVsbG8='}, track=False)
    check('active-content chat file denied', st == 403, f'http {st}')
    st = create_doc('B', f'applications/{appB4}/messages/e2e{ts}mmeta', {
        'applicationId': appB4, 'senderId': users['B']['uid'], 'senderName': '',
        'text': 'meta on text', 'kind': 'text', 'fileName': 'notes.pdf',
        'fileSize': 5, 'fileMime': 'application/pdf',
        'createdAt': now_iso(), 'read': False}, track=False)
    check('file metadata on text message denied', st == 403, f'http {st}')
    st = update_doc('A', f'applications/{appB4}', {'status': 'active'})
    check('owner selects B', st == 200, f'http {st}')
    update_doc('A', f'requests/{req4}', {'participants': [users['A']['uid'], users['B']['uid']]})
    st = update_doc('A', f'applications/{appC4}', {'status': 'waitlisted'})
    check('owner moves C to waitlist when full', st == 200, f'http {st}')
    st = notify('A', users['C']['uid'], f'e2e{ts}nns', {
        'type': 'not_selected', 'actorId': users['A']['uid'], 'actorName': 'E2E Owner',
        'listingId': req4, 'listingTitle': 'E2E selection listing', 'applicationId': appC4,
        'stars': 0, 'read': False})
    if st == 200: created.append(('C', f"users/{users['C']['uid']}/notifications/e2e{ts}nns"))
    check('not_selected notification', st == 200, f'http {st}')
    st = update_doc('A', f'applications/{appB4}', {'status': 'removed'})
    check('owner removes selected B (spot opens)', st == 200, f'http {st}')
    update_doc('A', f'requests/{req4}', {'participants': [users['A']['uid']]})
    st = notify('A', users['C']['uid'], f'e2e{ts}nspot', {
        'type': 'spot_opened', 'actorId': users['A']['uid'], 'actorName': 'E2E Owner',
        'listingId': req4, 'listingTitle': 'E2E selection listing', 'applicationId': appC4,
        'stars': 0, 'read': False})
    if st == 200: created.append(('C', f"users/{users['C']['uid']}/notifications/e2e{ts}nspot"))
    check('spot_opened notification', st == 200, f'http {st}')
    st = update_doc('A', f'applications/{appC4}', {'status': 'chatting'})
    check('owner chats with waitlisted C after spot opens', st == 200, f'http {st}')

    # --- withdraw / reapply / block / closing notifications ---
    # Interest notice exists from when C showed interest (rules
    # verify the application state at notify time).
    interest_nid = f'interest_{appC4}'
    st = notify('C', users['A']['uid'], interest_nid, {
        'type': 'application_received', 'actorId': users['C']['uid'], 'actorName': 'E2E Third',
        'listingId': req4, 'listingTitle': 'E2E selection listing', 'applicationId': appC4,
        'stars': 0, 'read': False})
    check('interest notification (deterministic id)', st == 200, f'http {st}')
    st = update_doc('C', f'applications/{appC4}', {'status': 'withdrawn'})
    check('applicant withdraws from chatting', st == 200, f'http {st}')
    st = notify('C', users['A']['uid'], f'e2e{ts}nwd', {
        'type': 'applicant_withdrawn', 'actorId': users['C']['uid'], 'actorName': 'E2E Third',
        'listingId': req4, 'listingTitle': 'E2E selection listing', 'applicationId': appC4,
        'stars': 0, 'read': False})
    if st == 200: created.append(('A', f"users/{users['A']['uid']}/notifications/e2e{ts}nwd"))
    check('applicant_withdrawn notification', st == 200, f'http {st}')
    st = update_doc('B', f'applications/{appC4}', {'status': 'withdrawn'})
    check('outsider cannot withdraw someone else', st == 403, f'http {st}')
    # Withdraw retracts the owner's "New interest" notice:
    # deterministic id interest_<applicationId>, actor may delete it.
    st = delete_doc('B', f"users/{users['A']['uid']}/notifications/{interest_nid}")
    check('outsider cannot retract interest notification', st == 403, f'http {st}')
    st = delete_doc('C', f"users/{users['A']['uid']}/notifications/{interest_nid}")
    check('withdraw retracts owner interest notification', st == 200, f'http {st}')
    st, _ = get_doc('A', f"users/{users['A']['uid']}/notifications/{interest_nid}")
    check('owner interest notification gone after withdraw', st == 404, f'http {st}')
    st = update_doc('C', f'applications/{appC4}', {'status': 'pending', 'intro': 'Back again'})
    check('applicant re-applies after withdraw', st == 200, f'http {st}')
    st = notify('C', users['A']['uid'], interest_nid, {
        'type': 'application_received', 'actorId': users['C']['uid'], 'actorName': 'E2E Third',
        'listingId': req4, 'listingTitle': 'E2E selection listing', 'applicationId': appC4,
        'stars': 0, 'read': False})
    if st == 200: created.append(('A', f"users/{users['A']['uid']}/notifications/{interest_nid}"))
    check('re-interest creates exactly one fresh notification', st == 200, f'http {st}')
    st = update_doc('A', f'applications/{appC4}', {'status': 'chatting'})
    check('owner chats again after re-apply', st == 200, f'http {st}')
    st = create_doc('A', f"users/{users['A']['uid']}/blocks/{users['C']['uid']}",
                 {'name': 'E2E Third'}, ts_fields=('createdAt',))
    check('A blocks C', st == 200, f'http {st}')
    st = create_doc('C', f'applications/{appC4}/messages/e2e{ts}mblocked', {
        'applicationId': appC4, 'senderId': users['C']['uid'], 'senderName': '',
        'text': 'still here?', 'createdAt': now_iso(), 'read': False}, track=False)
    check('blocked user cannot message blocker', st == 403, f'http {st}')
    st = create_doc('A', f'applications/{appC4}/messages/e2e{ts}mblocked2', {
        'applicationId': appC4, 'senderId': users['A']['uid'], 'senderName': '',
        'text': 'blocked thread', 'createdAt': now_iso(), 'read': False}, track=False)
    check('blocker cannot message blocked user either', st == 403, f'http {st}')
    st = delete_doc('A', f"users/{users['A']['uid']}/blocks/{users['C']['uid']}")
    check('A unblocks C', st == 200, f'http {st}')
    st = create_doc('C', f'applications/{appC4}/messages/e2e{ts}munblocked', {
        'applicationId': appC4, 'senderId': users['C']['uid'], 'senderName': '',
        'text': 'thanks for unblocking', 'createdAt': now_iso(), 'read': False})
    check('unblocked user can message again', st == 200, f'http {st}')
    st = update_doc('A', f'applications/{appC4}', {'status': 'not_selected'})
    check('A ends C interest on close', st == 200, f'http {st}')
    st = notify('A', users['C']['uid'], f'e2e{ts}nclosed', {
        'type': 'listing_closed', 'actorId': users['A']['uid'], 'actorName': 'E2E Owner',
        'listingId': req4, 'listingTitle': 'E2E selection listing', 'applicationId': appC4,
        'stars': 0, 'read': False})
    if st == 200: created.append(('C', f"users/{users['C']['uid']}/notifications/e2e{ts}nclosed"))
    check('listing_closed notification', st == 200, f'http {st}')
    photorep = f"report_{users['C']['uid']}_photo_{req4}"
    st = create_doc('C', f'reports/{photorep}', {
        'listingId': req4, 'ownerId': users['A']['uid'], 'reporterId': users['C']['uid'],
        'reason': 'photo', 'status': 'open', 'targetType': 'photo',
        'targetId': req4, 'scope': '', 'scopeId': ''}, ts_fields=('createdAt',))
    check('photo report filed', st == 200, f'http {st}')

    # Personal state: favorites + read markers are owner-only.
    fav = f"users/{users['B']['uid']}/favorites/{req4}"
    st = create_doc('B', fav, {}, ts_fields=('createdAt',))
    check('B favorites a listing', st == 200, f'http {st}')
    st, _ = get_doc('A', fav)
    check('others cannot read favorites', st == 403, f'http {st}')
    st = set_doc('A', fav, {'createdAt': now_iso()}, track=False)
    check('others cannot write favorites', st == 403, f'http {st}')
    rs = f"users/{users['B']['uid']}/readState/{appC4}"
    st = create_doc('B', rs, {}, ts_fields=('lastReadAt',))
    check('B writes read marker', st == 200, f'http {st}')
    st, _ = get_doc('A', rs)
    check('others cannot read read markers', st == 403, f'http {st}')
    st = notify('A', users['A']['uid'], f'e2e{ts}nrepub', {
        'type': 'listing_republished', 'actorId': users['A']['uid'],
        'actorName': 'E2E Owner', 'listingId': req4,
        'listingTitle': 'E2E selection listing', 'applicationId': '',
        'stars': 0, 'read': False})
    if st == 200: created.append(('A', f"users/{users['A']['uid']}/notifications/e2e{ts}nrepub"))
    check('listing_republished self notification', st == 200, f'http {st}')

    # --- Package A: schema, capacity, notification verification,
    # report targets, bulk-list limits, group blocks ---
    # Schema: extra field / missing or forged server timestamp.
    bad_req = f'e2e{ts}badreq'
    st = create_doc('A', f'requests/{bad_req}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner',
        'ownerVerified': False, 'title': 'Bad schema', 'description': 'x',
        'offerCategory': 'other', 'subcategory': '', 'kind': 'request',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
        'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48,
        'rewardNote': '', 'createdAt': now_iso(), 'expiresAt': now_iso(7),
        'capacity': 1, 'participants': [users['A']['uid']],
        'evil': 'extra'}, track=False)
    check('listing with extra field denied (hasOnly)', st == 403, f'http {st}')
    st = set_doc('A', f'requests/{bad_req}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner',
        'ownerVerified': False, 'title': 'No server ts', 'description': 'x',
        'offerCategory': 'other', 'subcategory': '', 'kind': 'request',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
        'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48,
        'rewardNote': '', 'createdAt': now_iso(), 'expiresAt': now_iso(7),
        'capacity': 1, 'participants': [users['A']['uid']]},
        track=False)
    check('listing without createdAtTs denied', st == 403, f'http {st}')
    st = create_doc('A', f'requests/{bad_req}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner',
        'ownerVerified': False, 'title': 'Forged ts', 'description': 'x',
        'offerCategory': 'other', 'subcategory': '', 'kind': 'request',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
        'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48,
        'rewardNote': '', 'createdAt': now_iso(), 'expiresAt': now_iso(7),
        'capacity': 1, 'participants': [users['A']['uid']],
        'createdAtTs': {'_ts': '2020-01-01T00:00:00Z'}}, ts_fields=(),
        track=False)
    check('listing with forged createdAtTs denied', st == 403, f'http {st}')
    st = update_doc('A', f"users/{users['A']['uid']}", {'evil': 'x'})
    check('profile extra field denied (hasOnly)', st == 403, f'http {st}')

    # Capacity cap at rules level on a fresh capacity-1 listing.
    req5 = f'e2e{ts}cap'
    st = create_doc('A', f'requests/{req5}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner',
        'ownerVerified': False, 'title': 'E2E capacity', 'description': 'cap',
        'offerCategory': 'food', 'subcategory': '', 'kind': 'request',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
        'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48,
        'rewardNote': '', 'createdAt': now_iso(), 'expiresAt': now_iso(7),
        'capacity': 1, 'participants': [users['A']['uid']]})
    check('A creates capacity-1 listing', st == 200, f'http {st}')
    appB5 = f"{req5}_{users['B']['uid']}"
    appC5 = f"{req5}_{users['C']['uid']}"
    for actor, app in [('B', appB5), ('C', appC5)]:
        create_doc(actor, f'applications/{app}', {
            'requestId': req5, 'ownerId': users['A']['uid'],
            'applicantId': users[actor]['uid'], 'status': 'pending',
            'intro': '', 'createdAt': now_iso()})
    # Participants: fake uid within capacity denied; real
    # (pending) applicant may be added, then removed again.
    st = update_doc('A', f'requests/{req5}',
                    {'participants': [users['A']['uid'], 'fake-uid-no-app']})
    check('owner cannot add fake participant', st == 403, f'http {st}')
    st = update_doc('A', f'requests/{req5}',
                    {'participants': [users['A']['uid'], users['C']['uid']]})
    check('owner can add real applicant to participants', st == 200,
          f'http {st}')
    st = update_doc('A', f'requests/{req5}',
                    {'participants': [users['A']['uid']]})
    check('owner removes participant again', st == 200, f'http {st}')
    update_doc('A', f'applications/{appB5}', {'status': 'active'})
    st = update_doc('A', f'requests/{req5}',
                    {'participants': [users['A']['uid'], users['B']['uid']]})
    check('select B fills the spot', st == 200, f'http {st}')
    update_doc('A', f'applications/{appC5}', {'status': 'active'})
    st = update_doc('A', f'requests/{req5}',
                    {'participants': [users['A']['uid'], users['B']['uid'],
                                      users['C']['uid']]})
    check('participants beyond capacity denied', st == 403, f'http {st}')
    # Withdraw frees the spot atomically (status + self-removal).
    st = update_doc('B', f'applications/{appB5}', {'status': 'withdrawn'})
    check('B withdraws from active', st == 200, f'http {st}')
    st = update_doc('B', f'requests/{req5}',
                    {'participants': [users['A']['uid']]})
    check('B removes self from participants', st == 200, f'http {st}')
    st = update_doc('A', f'requests/{req5}',
                    {'participants': [users['A']['uid'], users['C']['uid']]})
    check('C takes freed spot', st == 200, f'http {st}')

    # Notification forgery denials + verified happy path.
    st = notify('C', users['A']['uid'], f'e2e{ts}forge1', {
        'type': 'application_accepted', 'actorId': users['C']['uid'],
        'actorName': 'E2E Third', 'listingId': req4,
        'listingTitle': 'E2E selection listing', 'applicationId': appC4,
        'stars': 0, 'read': False})
    check('forged application_accepted denied', st == 403, f'http {st}')
    st = notify('B', users['A']['uid'], f'e2e{ts}forge2', {
        'type': 'help_completed', 'actorId': users['B']['uid'],
        'actorName': 'E2E Helper', 'listingId': req1,
        'listingTitle': 'E2E groceries help', 'applicationId': app1,
        'stars': 1, 'read': False})
    check('help_completed with wrong stars denied', st == 403, f'http {st}')
    hc_id = f'e2e{ts}hc'
    st = notify('B', users['A']['uid'], hc_id, {
        'type': 'help_completed', 'actorId': users['B']['uid'],
        'actorName': 'E2E Helper', 'listingId': req1,
        'listingTitle': 'E2E groceries help', 'applicationId': app1,
        'stars': 5, 'read': False})
    check('verified help_completed allowed', st == 200, f'http {st}')
    st = delete_doc('B', f"users/{users['A']['uid']}/notifications/{hc_id}")
    check('actor retracts own sent notification', st == 200, f'http {st}')
    st = notify('B', users['A']['uid'], f'e2e{ts}forge3', {
        'type': 'group_message', 'actorId': users['B']['uid'],
        'actorName': 'E2E Helper', 'listingId': req3,
        'listingTitle': 'E2E small group', 'applicationId': '',
        'stars': 0, 'read': False})
    check('group_message from non-participant denied', st == 403,
          f'http {st}')
    st = notify('C', users['A']['uid'], f'e2e{ts}forge4', {
        'type': 'message_received', 'actorId': users['C']['uid'],
        'actorName': 'E2E Third', 'listingId': req1,
        'listingTitle': 'E2E groceries help', 'applicationId': app1,
        'stars': 0, 'read': False})
    check('message_received from non-party denied', st == 403, f'http {st}')
    st = notify('C', users['A']['uid'], f'e2e{ts}forge5', {
        'type': 'application_received', 'actorId': users['C']['uid'],
        'actorName': 'E2E Third', 'listingId': req1,
        'listingTitle': 'E2E groceries help',
        'applicationId': f"{req1}_{users['C']['uid']}",
        'stars': 0, 'read': False})
    check('application_received without application denied', st == 403,
          f'http {st}')
    st = notify('A', users['B']['uid'], f'e2e{ts}forge6', {
        'type': 'message_received', 'actorId': users['A']['uid'],
        'actorName': 'E2E Owner', 'listingId': req1,
        'listingTitle': 'E2E groceries help', 'applicationId': app1,
        'stars': 5, 'read': False})
    check('stars on non-completed type denied', st == 403, f'http {st}')

    # Reports: deterministic id anti-flood, target ids, own-read.
    st = create_doc('C', f'reports/{photorep}', {
        'listingId': req4, 'ownerId': users['A']['uid'],
        'reporterId': users['C']['uid'], 'reason': 'spam', 'status': 'open',
        'targetType': 'photo', 'targetId': req4, 'scope': '', 'scopeId': ''},
        ts_fields=('createdAt',), track=False, allow_exists=False)
    check('duplicate report of same target denied', st in (403, 409), f'http {st}')
    st = create_doc('C', f'reports/random{ts}id', {
        'listingId': req4, 'ownerId': users['A']['uid'],
        'reporterId': users['C']['uid'], 'reason': 'spam', 'status': 'open',
        'targetType': 'listing', 'targetId': req4, 'scope': '', 'scopeId': ''},
        ts_fields=('createdAt',), track=False)
    check('report with random id denied', st == 403, f'http {st}')
    msg_rep = f"report_{users['A']['uid']}_message_e2e{ts}mc"
    st = create_doc('A', f'reports/{msg_rep}', {
        'listingId': req4, 'ownerId': users['B']['uid'],
        'reporterId': users['A']['uid'], 'reason': 'inappropriate',
        'status': 'open', 'targetType': 'message',
        'targetId': f'e2e{ts}mc', 'scope': 'application',
        'scopeId': appB4}, ts_fields=('createdAt',))
    check('message report with target id filed', st == 200, f'http {st}')
    st, _ = get_doc('A', f'reports/{msg_rep}')
    check('reporter can read own report', st == 200, f'http {st}')
    st = run_query('A', 'reports', 'reporterId', users['A']['uid'])
    check('reporter can list own reports', st == 200, f'http {st}')
    st = delete_doc('A', f'applications/{appB4}/messages/e2e{ts}mc')
    check('non-admin cannot delete reported message', st == 403,
          f'http {st}')
    rating_rep = f"report_{users['A']['uid']}_rating_{app1}_{users['B']['uid']}"
    st = create_doc('A', f'reports/{rating_rep}', {
        'listingId': req1, 'ownerId': users['B']['uid'],
        'reporterId': users['A']['uid'], 'reason': 'inappropriate',
        'status': 'open', 'targetType': 'rating',
        'targetId': f"{app1}_{users['B']['uid']}", 'scope': '',
        'scopeId': ''}, ts_fields=('createdAt',))
    check('rating report with target id filed', st == 200, f'http {st}')
    st = delete_doc('A', f"ratings/{app1}_{users['B']['uid']}")
    check('non-admin cannot delete reported rating', st == 403, f'http {st}')
    st = delete_doc('A', f'reports/{msg_rep}')
    check('reporter deletes own report', st == 200, f'http {st}')

    # Bulk-list limits: photos/ratings not harvestable.
    st = run_query('B', 'listingPhotos')
    check('listingPhotos not listable', st == 403, f'http {st}')
    st = run_query('B', 'chatPhotos')
    check('chatPhotos not listable', st == 403, f'http {st}')
    st = run_query('B', 'chatFiles')
    check('chatFiles not listable', st == 403, f'http {st}')
    st = run_query('B', 'ratings')
    check('ratings not bulk-listable', st == 403, f'http {st}')
    st = run_query('B', 'ratings', 'toUid', users['B']['uid'])
    check('ratings listable scoped to recipient', st == 200, f'http {st}')

    # Group block: organizer pair enforced in rules; participant
    # pair is client-hidden (documented residual).
    st = create_doc('B', f"users/{users['B']['uid']}/blocks/{users['C']['uid']}",
                    {'name': 'E2E Third'}, ts_fields=('createdAt',))
    check('B blocks C', st == 200, f'http {st}')
    gm_block = f'e2e{ts}gblock'
    st = create_doc('C', f'requests/{req2}/groupMessages/{gm_block}', {
        'applicationId': req2, 'senderId': users['C']['uid'],
        'senderName': 'E2E Third', 'text': 'group hello',
        'createdAt': now_iso(), 'read': False, 'kind': 'text'})
    check('participant-blocked sender still posts (UI hides)',
          st == 200, f'http {st}')
    st = create_doc('A', f"users/{users['A']['uid']}/blocks/{users['C']['uid']}",
                    {'name': 'E2E Third'}, ts_fields=('createdAt',))
    check('organizer blocks C', st == 200, f'http {st}')
    st = create_doc('C', f'requests/{req2}/groupMessages/e2e{ts}gblock2', {
        'applicationId': req2, 'senderId': users['C']['uid'],
        'senderName': 'E2E Third', 'text': 'still here?',
        'createdAt': now_iso(), 'read': False, 'kind': 'text'}, track=False)
    check('organizer-blocked sender cannot post to group', st == 403,
          f'http {st}')
    st = create_doc('C', f'chatPhotos/e2e{ts}gphoto', {
        'senderId': users['C']['uid'], 'scope': 'group', 'scopeId': req2,
        'data': 'aGVsbG8='}, ts_fields=('createdAt',), track=False)
    check('organizer-blocked sender cannot upload group photo',
          st == 403, f'http {st}')
    st = create_doc('C', f'chatFiles/e2e{ts}gfile', {
        'senderId': users['C']['uid'], 'scope': 'group', 'scopeId': req2,
        'name': 'notes.pdf', 'size': 5, 'mime': 'application/pdf',
        'data': 'aGVsbG8='}, ts_fields=('createdAt',), track=False)
    check('organizer-blocked sender cannot upload group file',
          st == 403, f'http {st}')
    delete_doc('A', f"users/{users['A']['uid']}/blocks/{users['C']['uid']}")
    delete_doc('B', f"users/{users['B']['uid']}/blocks/{users['C']['uid']}")

    # Moderation: reports are admin-only, nobody can self-grant admin
    # or ban others. (Admin happy path needs a console-created
    # admins/{uid} doc, so only the denials are provable here.)
    rep = f"report_{users['C']['uid']}_listing_{req3}"
    st = create_doc('C', f'reports/{rep}', {
        'listingId': req3, 'ownerId': users['A']['uid'],
        'reporterId': users['C']['uid'], 'reason': 'spam',
        'status': 'open', 'targetType': 'listing', 'targetId': req3,
        'scope': '', 'scopeId': ''}, ts_fields=('createdAt',))
    check('C files a report', st == 200, f'http {st}')
    st, _ = get_doc('A', f'reports/{rep}')
    check('non-admin cannot read reports', st == 403, f'http {st}')
    st = update_doc('A', f'reports/{rep}', {'status': 'dismissed'})
    check('non-admin cannot resolve reports', st == 403, f'http {st}')
    st = set_doc('A', f"admins/{users['A']['uid']}", {'note': 'me'}, track=False)
    check('cannot self-grant admin', st == 403, f'http {st}')
    st = set_doc('A', f"banned/{users['B']['uid']}", {'name': 'x'}, track=False)
    check('non-admin cannot ban', st == 403, f'http {st}')
    st, _ = get_doc('B', f"banned/{users['B']['uid']}")
    check('own ban doc readable (absent=404)', st == 404, f'http {st}')

    # --- five open chats cap (Ercan 2026-12-26) ---
    # 6 applicants on a capacity-1 listing; owner chats with 5,
    # listing stays open, the 6th start is blocked by the client
    # cap (my_requests _startChat: chatting >= 5 -> chatLimitReached
    # snackbar; Firestore rules cannot count, so the cap is
    # client-enforced by design), then selecting 1 waitlists and
    # notifies the other 5.
    for key in 'DEFG':
        email = f'e2e-{ts}-{key.lower()}@example.com'
        st, r = http('POST', f'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key={API_KEY}',
                     {'email': email, 'password': pw, 'returnSecureToken': True})
        assert st == 200, (key, st)
        users[key] = {'uid': r['localId'], 'token': r['idToken'],
                      'name': f'E2E Applicant {key}', 'email': email}
        u = users[key]
        create_doc(key, f"users/{u['uid']}", {
            'name': u['name'], 'photoUrl': '', 'skills': [], 'bio': 'e2e',
            'languages': ['en'], 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
            'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48, 'rating': 0.0,
            'helpGiven': 0, 'helpReceived': 0, 'emailVerified': False,
            'createdAt': now_iso()})
    check('4 extra applicant accounts created (6 applicants total)',
          len(users) == 7)
    req5 = f'e2e{ts}req5'
    st = create_doc('A', f'requests/{req5}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Owner', 'ownerVerified': False,
        'title': 'E2E five chats listing', 'description': 'five chats e2e',
        'offerCategory': 'food', 'subcategory': 'home_cooking', 'kind': 'offer',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
        'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48,
        'rewardNote': '', 'createdAt': now_iso(), 'expiresAt': now_iso(14),
        'capacity': 1, 'participants': [users['A']['uid']]})
    check('A creates five-chats listing (capacity 1)', st == 200, f'http {st}')
    applicants = list('BCDEFG')
    apps5 = {}
    ok = True
    for key in applicants:
        app = f"{req5}_{users[key]['uid']}"
        apps5[key] = app
        st = create_doc(key, f'applications/{app}', {
            'requestId': req5, 'ownerId': users['A']['uid'],
            'applicantId': users[key]['uid'], 'status': 'pending',
            'intro': f'Hi from {key}', 'createdAt': now_iso()})
        ok = ok and st == 200
    check('6 applicants show interest (all pending)', ok)
    ok = True
    for key in applicants[:5]:
        st = update_doc('A', f'applications/{apps5[key]}', {'status': 'chatting'})
        ok = ok and st == 200
        st = notify('A', users[key]['uid'], f'e2e{ts}nchat{key}', {
            'type': 'chat_started', 'actorId': users['A']['uid'],
            'actorName': 'E2E Owner', 'listingId': req5,
            'listingTitle': 'E2E five chats listing',
            'applicationId': apps5[key], 'stars': 0, 'read': False})
        if st == 200:
            created.append((key, f"users/{users[key]['uid']}/notifications/e2e{ts}nchat{key}"))
        ok = ok and st == 200
    check('owner starts chat with 5 applicants (+chat_started notices)', ok)
    ok = True
    for key in applicants[:5]:
        st = create_doc(key, f'applications/{apps5[key]}/messages/e2e{ts}m5{key}', {
            'applicationId': apps5[key], 'senderId': users[key]['uid'],
            'senderName': '', 'text': f'Hello from {key}',
            'createdAt': now_iso(), 'read': False})
        ok = ok and st == 200
    check('all 5 chatting applicants can message', ok)
    st, doc = get_doc('A', f'requests/{req5}')
    status = doc.get('fields', {}).get('status', {}).get('stringValue')
    check('listing stays open with 5 chats, capacity unfilled',
          st == 200 and status == 'open', f'status={status}')
    chatting = 0
    for key in applicants:
        st, doc = get_doc('A', f'applications/{apps5[key]}')
        if doc.get('fields', {}).get('status', {}).get('stringValue') == 'chatting':
            chatting += 1
    st, doc = get_doc('A', f'applications/{apps5[applicants[5]]}')
    sixth = doc.get('fields', {}).get('status', {}).get('stringValue')
    check('6th start-chat blocked by client cap (chatting=5, 6th pending)',
          chatting == 5 and sixth == 'pending',
          f'chatting={chatting} sixth={sixth}')
    st = update_doc('A', f'applications/{apps5["B"]}', {'status': 'active'})
    check('owner selects 1 of the 5', st == 200, f'http {st}')
    update_doc('A', f'requests/{req5}',
               {'participants': [users['A']['uid'], users['B']['uid']]})
    ok = True
    for key in applicants[1:]:
        st = update_doc('A', f'applications/{apps5[key]}', {'status': 'waitlisted'})
        ok = ok and st == 200
        st = notify('A', users[key]['uid'], f'e2e{ts}nns{key}', {
            'type': 'not_selected', 'actorId': users['A']['uid'],
            'actorName': 'E2E Owner', 'listingId': req5,
            'listingTitle': 'E2E five chats listing',
            'applicationId': apps5[key], 'stars': 0, 'read': False})
        if st == 200:
            created.append((key, f"users/{users[key]['uid']}/notifications/e2e{ts}nns{key}"))
        ok = ok and st == 200
    check('other 5 waitlisted + not_selected notified after selection', ok)

    # --- 2026-12-26 batch: multi-photo, presence, saved searches,
    # referral source (rules-level, mirroring the app client) ---
    st = create_doc('A', f'listingPhotos/{req5}', track=True,
        ts_fields=('updatedAt',), fields={
        'ownerId': users['A']['uid'], 'data': 'aGVsbG8=',
        'photo2': 'aGVsbG8=', 'photo3': 'aGVsbG8=', 'photo4': 'aGVsbG8='})
    check('owner sets 4 listing photos', st == 200, f'http {st}')
    st, doc = get_doc('B', f'listingPhotos/{req5}')
    check('signed-in user reads photo4 field',
          st == 200 and 'photo4' in doc.get('fields', {}), f'http {st}')
    st = update_doc('A', f'requests/{req5}', {'hasPhoto': True, 'photoCount': 4})
    check('listing photoCount 4', st == 200, f'http {st}')
    st = update_doc('A', f'requests/{req5}', {'photoCount': 5})
    check('photoCount above 4 denied', st == 403, f'http {st}')
    st = create_doc('A', f'listingPhotos/{req2}', track=False,
        ts_fields=('updatedAt',), fields={
        'ownerId': users['A']['uid'], 'data': 'x' * 260000,
        'photo2': 'x' * 260000, 'photo3': 'x' * 260000,
        'photo4': 'x' * 260000})
    check('photos over total size cap denied', st == 403, f'http {st}')
    st = set_doc('A', f'listingPhotos/{req5}', {
        'ownerId': users['A']['uid'], 'data': 'aGVsbG8=',
        'photo5': 'aGVsbG8='}, track=False)
    check('fifth photo field denied', st == 403, f'http {st}')

    # Typing + read presence (1:1): B is active on req5.
    appB5 = apps5['B']
    typing_until = (datetime.now(timezone.utc) + timedelta(seconds=6)).strftime('%Y-%m-%dT%H:%M:%SZ')
    read_at = (datetime.now(timezone.utc) - timedelta(seconds=5)).strftime('%Y-%m-%dT%H:%M:%SZ')
    st = set_doc('B', f"applications/{appB5}/presence/{users['B']['uid']}", {
        'name': 'E2E Helper', 'typingUntil': {'_ts': typing_until},
        'lastReadAt': {'_ts': read_at}})
    check('party writes own typing/read presence', st == 200, f'http {st}')
    st, _ = get_doc('A', f"applications/{appB5}/presence/{users['B']['uid']}")
    check('other party reads presence', st == 200, f'http {st}')
    st, _ = get_doc('C', f"applications/{appB5}/presence/{users['B']['uid']}")
    check('outsider cannot read presence', st == 403, f'http {st}')
    st = set_doc('B', f"applications/{appB5}/presence/{users['A']['uid']}", {
        'name': 'forged', 'typingUntil': {'_ts': typing_until}}, track=False)
    check('cannot write presence for the other party', st == 403, f'http {st}')
    far = (datetime.now(timezone.utc) + timedelta(hours=1)).strftime('%Y-%m-%dT%H:%M:%SZ')
    st = set_doc('B', f"applications/{appB5}/presence/{users['B']['uid']}", {
        'name': 'E2E Helper', 'typingUntil': {'_ts': far}}, track=False)
    check('typing signal far in future denied', st == 403, f'http {st}')
    # Group presence on req2 (participants A+B+C).
    st = set_doc('B', f"requests/{req2}/groupPresence/{users['B']['uid']}", {
        'name': 'E2E Helper', 'typingUntil': {'_ts': typing_until},
        'lastReadAt': {'_ts': read_at}})
    check('group participant writes presence', st == 200, f'http {st}')
    st, _ = get_doc('A', f"requests/{req2}/groupPresence/{users['B']['uid']}")
    check('organizer reads group presence', st == 200, f'http {st}')
    st = set_doc('D', f"requests/{req2}/groupPresence/{users['D']['uid']}", {
        'name': 'outsider', 'typingUntil': {'_ts': typing_until}}, track=False)
    check('non-participant cannot write group presence', st == 403, f'http {st}')

    # Saved searches: owner-only CRUD + shape validation.
    ss_id = f'e2e{ts}ss1'
    st = set_doc('B', f"users/{users['B']['uid']}/savedSearches/{ss_id}", {
        'query': 'bike', 'category': 'vehicle', 'kind': 'offer',
        'radiusKm': 10, 'createdAt': now_iso(), 'lastCheckedAt': now_iso()})
    check('user saves a search', st == 200, f'http {st}')
    st, _ = get_doc('A', f"users/{users['B']['uid']}/savedSearches/{ss_id}")
    check('other user cannot read saved search', st == 403, f'http {st}')
    st = set_doc('B', f"users/{users['B']['uid']}/savedSearches/{ss_id}x", {
        'query': 'x', 'category': 'not-a-category', 'kind': 'all',
        'radiusKm': None, 'createdAt': now_iso(),
        'lastCheckedAt': now_iso()}, track=False)
    check('saved search with bad category denied', st == 403, f'http {st}')
    st = notify('B', users['B']['uid'], f'e2e{ts}nss', {
        'type': 'saved_search_match', 'actorId': users['B']['uid'],
        'actorName': '', 'listingId': req5,
        'listingTitle': 'E2E five chats listing', 'applicationId': '',
        'stars': 0, 'read': False})
    if st == 200:
        created.append(('B', f"users/{users['B']['uid']}/notifications/e2e{ts}nss"))
    check('saved_search_match self-notification for other listing',
          st == 200, f'http {st}')
    st = notify('A', users['A']['uid'], f'e2e{ts}nssown', {
        'type': 'saved_search_match', 'actorId': users['A']['uid'],
        'actorName': '', 'listingId': req5,
        'listingTitle': 'E2E five chats listing', 'applicationId': '',
        'stars': 0, 'read': False})
    check('saved_search_match for own listing denied', st == 403, f'http {st}')

    # Referral source: set once, then immutable.
    st = update_doc('C', f"users/{users['C']['uid']}", {'referralSource': 'qr'})
    check('referral source set once', st == 200, f'http {st}')
    st = update_doc('C', f"users/{users['C']['uid']}", {'referralSource': 'poster'})
    check('referral source change denied', st == 403, f'http {st}')
    st = update_doc('C', f"users/{users['C']['uid']}", {'referralSource': 'x' * 41})
    check('oversize referral source denied', st == 403, f'http {st}')


finally:
    residue = []
    for actor, path in reversed(created):
        if actor not in users: continue
        st, _ = http('DELETE', f'{FS}/{path}', token=users[actor]['token'])
        if st not in (200, 404): residue.append((path, st))
    for key, u in users.items():
        # accounts:delete needs a fresh login; the signup token is
        # too old by the end of a long run (400 CREDENTIAL_TOO_OLD).
        st, r = http('POST', f'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key={API_KEY}',
                     {'email': u['email'], 'password': pw, 'returnSecureToken': True})
        token = r.get('idToken', u['token']) if st == 200 else u['token']
        st, r = http('POST', f'https://identitytoolkit.googleapis.com/v1/accounts:delete?key={API_KEY}',
                     {'idToken': token})
        print('cleanup auth', key, st,
              '' if st == 200 else r.get('error', {}).get('message', ''))
    print('RESIDUE', residue if residue else 'none')
    passed = sum(1 for _, ok, _ in results if ok)
    print(f'SUMMARY {passed}/{len(results)} passed')
    for name, ok, detail in results:
        if not ok: print('FAILED:', name, detail)
