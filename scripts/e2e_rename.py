#!/usr/bin/env python3
"""Live E2E: profile rename propagation.

Temp owner creates a listing + community under an old name, then
renames exactly like UserRepositoryImpl.saveUser does (profile
name + ownerName rewrite on own listings/communities). A second
account must read the new name everywhere. Also verifies listing
deletion removes the doc. Cleans up.
"""
import json, re, secrets, string, time, urllib.request, urllib.error
from datetime import datetime, timedelta, timezone
from pathlib import Path

src = Path(__file__).resolve().parent.parent / 'lib/core/firebase_options.dart'
# Web API key (the Android key is app-restricted and 403s on REST).
API_KEY = re.search(
    r"static const FirebaseOptions web = FirebaseOptions\(\s*apiKey: '([^']+)'",
    src.read_text()).group(1)
PROJECT = 'paylas-yardimlasma'
FS = f'https://firestore.googleapis.com/v1/projects/{PROJECT}/databases/(default)/documents'
REF = {'Referer': 'https://paylas-yardimlasma.web.app/', 'Content-Type': 'application/json'}
users, created, results = {}, [], []

def check(name, ok):
    results.append((name, bool(ok)))
    print(('PASS' if ok else 'FAIL'), name, flush=True)

def http(m, u, b=None, t=None):
    last = None
    for attempt in range(4):
        req = urllib.request.Request(u, method=m,
            data=json.dumps(b).encode() if b else None,
            headers={**REF, **({'Authorization': f'Bearer {t}'} if t else {})})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, json.loads(r.read() or b'{}')
        except urllib.error.HTTPError as e:
            try: return e.code, json.loads(e.read() or b'{}')
            except Exception: return e.code, {}
        except Exception as e:
            last = e
            time.sleep(2 * (attempt + 1))
    raise last

def enc(v):
    if v is None: return {'nullValue': None}
    if isinstance(v, bool): return {'booleanValue': v}
    if isinstance(v, int): return {'integerValue': str(v)}
    if isinstance(v, float): return {'doubleValue': v}
    if isinstance(v, list): return {'arrayValue': {'values': [enc(x) for x in v]}}
    return {'stringValue': str(v)}

def commit(actor, writes):
    body = {'writes': []}
    for path, fields, ts, exists, mask in writes:
        w = {'update': {'name': f'projects/{PROJECT}/databases/(default)/documents/{path}',
                        'fields': {k: enc(v) for k, v in fields.items()}}}
        if mask: w['updateMask'] = {'fieldPaths': mask}
        if ts: w['updateTransforms'] = [{'fieldPath': f, 'setToServerValue': 'REQUEST_TIME'} for f in ts]
        if exists is not None: w['currentDocument'] = {'exists': exists}
        body['writes'].append(w)
    return http('POST', f'{FS}:commit', body, users[actor]['token'])[0]

def create(actor, path, fields, ts=('createdAtTs',)):
    st = commit(actor, [(path, fields, ts, False, None)])
    if st == 200: created.append((actor, path))
    return st

def update(actor, path, fields):
    return commit(actor, [(path, fields, (), True, list(fields))])

def delete(actor, path):
    body = {'writes': [{'delete': f'projects/{PROJECT}/databases/(default)/documents/{path}'}]}
    return http('POST', f'{FS}:commit', body, users[actor]['token'])[0]

def get(actor, path):
    st, r = http('GET', f'{FS}/{path}', t=users[actor]['token'])
    return st, r.get('fields', {})

def field(actor, path, name):
    st, f = get(actor, path)
    return f.get(name, {}).get('stringValue', '') if st == 200 else f'http{st}'

def now_iso(d=0):
    return (datetime.now(timezone.utc) + timedelta(days=d)).strftime('%Y-%m-%dT%H:%M:%S.000Z')

ts = int(time.time())
pw = ''.join(secrets.choice(string.ascii_letters + string.digits) for _ in range(24)) + 'Aa1!'
OLD, NEW = 'Old Name E2E', 'New Name E2E'

def signup(k, name):
    email = f'e2e-rename-{k.lower()}-{ts}@example.com'
    st, r = http('POST', f'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key={API_KEY}',
                 {'email': email, 'password': pw, 'returnSecureToken': True})
    assert st == 200, (k, st)
    users[k] = {'uid': r['localId'], 'token': r['idToken'], 'name': name}
    return create(k, f"users/{r['localId']}", {
        'name': name, 'photoUrl': '', 'skills': [], 'bio': 'e2e', 'languages': ['en'],
        'locationLabel': 'Eindhoven', 'countryCode': 'NL', 'city': 'Eindhoven',
        'latitude': 51.44, 'longitude': 5.48, 'rating': 0.0, 'helpGiven': 0,
        'helpReceived': 0, 'emailVerified': False, 'createdAt': now_iso()})

try:
    check('signup owner', signup('A', OLD) == 200)
    check('signup reader', signup('B', 'Reader E2E') == 200)
    lid = f'e2e-rename-listing-{ts}'
    cid = f'e2e-rename-community-{ts}'
    check('create listing with old name', create('A', f'requests/{lid}', {
        'ownerId': users['A']['uid'], 'ownerName': OLD,
        'ownerVerified': False, 'title': 'E2E rename listing', 'description': 'e2e',
        'offerCategory': 'food', 'subcategory': '', 'kind': 'request',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
        'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48,
        'rewardNote': '', 'createdAt': now_iso(), 'expiresAt': now_iso(14),
        'capacity': 1, 'participants': [users['A']['uid']],
        'communityId': '', 'communityName': ''}) == 200)
    check('create community with old name', create('A', f'communities/{cid}', {
        'name': 'E2E Rename Neighbours', 'areaLabel': 'Eindhoven',
        'description': 'e2e', 'ownerId': users['A']['uid'], 'ownerName': OLD,
        'moderatorIds': [], 'memberIds': [users['A']['uid']],
        'createdAt': now_iso(), 'joinMode': 'approval'}) == 200)
    check('reader sees old listing name first',
          field('B', f'requests/{lid}', 'ownerName') == OLD)

    # Rename exactly like the client: profile + propagation.
    check('rename profile', update('A', f"users/{users['A']['uid']}",
                                   {'name': NEW}) == 200)
    check('propagate to listing',
          update('A', f'requests/{lid}', {'ownerName': NEW}) == 200)
    check('propagate to community',
          update('A', f'communities/{cid}', {'ownerName': NEW}) == 200)
    check('reader sees new profile name',
          field('B', f"users/{users['A']['uid']}", 'name') == NEW)
    check('reader sees new listing ownerName',
          field('B', f'requests/{lid}', 'ownerName') == NEW)
    check('reader sees new community ownerName',
          field('B', f'communities/{cid}', 'ownerName') == NEW)

    # Listing deletion removes the doc for readers too.
    check('delete listing', delete('A', f'requests/{lid}') == 200)
    check('listing gone for reader', get('B', f'requests/{lid}')[0] in (403, 404))
finally:
    for actor, path in reversed(created):
        try: delete(actor, path)
        except Exception: pass
    for k in list(users):
        try:
            http('POST', f'https://identitytoolkit.googleapis.com/v1/accounts:delete?key={API_KEY}',
                 {'idToken': users[k]['token']})
        except Exception:
            pass

passed = sum(1 for _, ok in results if ok)
print(f'{passed}/{len(results)} passed')
raise SystemExit(0 if passed == len(results) else 1)
