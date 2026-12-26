#!/usr/bin/env python3
"""Live community E2E: create/join/leave, announcements owner+mod
write / members read, listing communityId validation.
Two temp accounts + docs cleaned up. Run after deploying rules:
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
    for attempt in range(4):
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
            time.sleep(1 + attempt)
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
        'expiresAt': now_iso(14), 'capacity': 1, 'eventAt': None,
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

    st = create('A', f'communities/{community}', {
        'name': 'E2E Strijp Neighbours', 'areaLabel': 'Strijp, Eindhoven',
        'description': 'e2e community', 'ownerId': a,
        'ownerName': 'E2E Owner', 'moderatorIds': [], 'memberIds': [a],
        'createdAt': now_iso()})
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
    check('member joins self', st == 200, f'http {st}')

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
    check('member leaves self', st == 200, f'http {st}')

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
