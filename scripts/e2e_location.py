#!/usr/bin/env python3
"""Live location-snap E2E: neighbourhood-grid coordinates accepted,
precise coordinates denied by rules, legacy city grid still works.
Temp account + listings cleaned up. Run after deploying rules:
python3 scripts/e2e_location.py
"""
import json, secrets, string, time, urllib.request, urllib.error
from datetime import datetime, timedelta, timezone
from pathlib import Path

src = Path(__file__).resolve().parent.parent.joinpath(
    'lib/core/firebase_options.dart').read_text()
import re
API_KEY = re.findall(r"apiKey: '([^']+)'", src)[1]  # web key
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
    """writes: list of (path, fields, ts_fields, exists_precondition)"""
    body = {'writes': []}
    for path, fields, ts_fields, exists in writes:
        w = {'update': {
            'name': f'projects/{PROJECT}/databases/(default)/documents/{path}',
            'fields': {k: enc(v) for k, v in fields.items()}}}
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
    st = commit(actor, [(path, fields, ts_fields, False)])
    if st == 409:
        st = 200
    if track and st == 200:
        created.append((actor, path))
    return st


def get(actor, path):
    return http('GET', f'{FS}/{path}', token=users[actor]['token'])


def list_sub(actor, path):
    return http('GET', f'{FS}/{path}?pageSize=10',
                token=users[actor]['token'])


def query(actor, collection, field, value):
    q = {'structuredQuery': {
        'from': [{'collectionId': collection}],
        'where': {'fieldFilter': {'field': {'fieldPath': field},
                                  'op': 'EQUAL', 'value': enc(value)}}}}
    return http('POST', f'{FS}:runQuery', q, users[actor]['token'])


def now_iso(days=0):
    return (datetime.now(timezone.utc) + timedelta(days=days)).strftime(
        '%Y-%m-%dT%H:%M:%S.000Z')


ts = int(time.time())
pw = ''.join(secrets.choice(string.ascii_letters + string.digits)
             for _ in range(24)) + 'Aa1!'
try:
    email = f'e2e-loc-{ts}@example.com'
    st, r = http('POST',
                 'https://identitytoolkit.googleapis.com/v1/'
                 f'accounts:signUp?key={API_KEY}',
                 {'email': email, 'password': pw, 'returnSecureToken': True})
    assert st == 200, st
    uid = r['localId']
    users['A'] = {'uid': uid, 'token': r['idToken'], 'name': 'E2E Loc',
                  'email': email}
    st = create('A', f'users/{uid}', {
        'name': 'E2E Loc', 'photoUrl': '', 'skills': [], 'bio': 'e2e',
        'languages': ['en'], 'locationLabel': 'Strijp, Eindhoven',
        'countryCode': 'NL', 'city': 'Eindhoven', 'latitude': 51.445,
        'longitude': 5.46, 'rating': 0.0, 'helpGiven': 0,
        'helpReceived': 0, 'emailVerified': False, 'createdAt': now_iso()})
    check('profile with neighbourhood-grid coords', st == 200, f'http {st}')

    def listing(suffix, lat, lng, label):
        return create('A', f'requests/e2eloc{ts}{suffix}', {
            'ownerId': uid, 'ownerName': 'E2E Loc', 'ownerVerified': False,
            'title': 'E2E location listing', 'description': 'location e2e',
            'offerCategory': 'food', 'subcategory': 'grocery_shopping',
            'kind': 'request', 'status': 'open', 'locationLabel': label,
            'countryCode': 'NL', 'city': 'Eindhoven', 'latitude': lat,
            'longitude': lng, 'rewardNote': '', 'createdAt': now_iso(),
            'expiresAt': now_iso(14), 'capacity': 1, 'eventAt': None,
            'participants': [uid]}, track=True)

    st = listing('grid', 51.445, 5.46, 'Strijp, Eindhoven')
    check('listing on 0.005 grid accepted', st == 200, f'http {st}')
    st = listing('legacy', 51.44, 5.48, 'Eindhoven')
    check('legacy city-grid listing accepted', st == 200, f'http {st}')
    st = listing('precise', 51.4416, 5.4697, 'Eindhoven')
    check('precise coordinates denied', st == 403, f'http {st}')
    st = listing('offgrid', 51.446, 5.46, 'Strijp, Eindhoven')
    check('off-grid 3-decimal denied', st == 403, f'http {st}')
finally:
    residue = []
    for actor, path in reversed(created):
        if actor not in users:
            continue
        st, _ = http('DELETE', f'{FS}/{path}', token=users[actor]['token'])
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
