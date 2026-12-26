#!/usr/bin/env python3
"""Live moderation E2E (bulk actions + warnings) against production.

Temp accounts are never admins (admins/{uid} is console-only), so
this proves the data path from the denial side plus the reads a
warned user / reporter may do: non-admin bulk report updates,
warning creation, admin_warning notifications and other people's
warning lists must all be denied; own warnings list and own
reports history must work. The admin happy path is covered by
demo/unit tests. Cleans up every doc and account it creates.
Run: python3 scripts/e2e_moderation.py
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
    for key, name in [('A', 'E2E Warned'), ('B', 'E2E Reporter'),
                      ('C', 'E2E Reporter2')]:
        email = f'e2e-mod-{ts}-{key.lower()}@example.com'
        st, r = http('POST',
                     'https://identitytoolkit.googleapis.com/v1/'
                     f'accounts:signUp?key={API_KEY}',
                     {'email': email, 'password': pw,
                      'returnSecureToken': True})
        assert st == 200, (key, st)
        users[key] = {'uid': r['localId'], 'token': r['idToken'],
                      'name': name, 'email': email}
        st = create(key, f"users/{r['localId']}", {
            'name': name, 'photoUrl': '', 'skills': [], 'bio': 'e2e',
            'languages': ['en'], 'locationLabel': 'Eindhoven',
            'countryCode': 'NL', 'city': 'Eindhoven', 'latitude': 51.44,
            'longitude': 5.48, 'rating': 0.0, 'helpGiven': 0,
            'helpReceived': 0, 'emailVerified': False,
            'createdAt': now_iso()})
        check(f'profile {key}', st == 200, f'http {st}')

    req = f'e2emod{ts}req'
    st = create('A', f'requests/{req}', {
        'ownerId': users['A']['uid'], 'ownerName': 'E2E Warned',
        'ownerVerified': False, 'title': 'E2E moderation listing',
        'description': 'moderation e2e listing', 'offerCategory': 'food',
        'subcategory': 'grocery_shopping', 'kind': 'request',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
        'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48,
        'rewardNote': '', 'createdAt': now_iso(), 'expiresAt': now_iso(14),
        'capacity': 1, 'eventAt': None, 'participants': [users['A']['uid']]})
    check('A creates listing', st == 200, f'http {st}')

    reps = []
    for key in 'BC':
        rep = f"report_{users[key]['uid']}_listing_{req}"
        reps.append((key, rep))
        st = create(key, f'reports/{rep}', {
            'listingId': req, 'ownerId': users['A']['uid'],
            'reporterId': users[key]['uid'], 'reason': 'spam',
            'status': 'open', 'targetType': 'listing', 'targetId': req,
            'scope': '', 'scopeId': ''}, ts_fields=('createdAt',))
        check(f'{key} reports listing', st == 200, f'http {st}')

    # Bulk moderation data path: one batched commit updating both
    # reports (what setReportStatuses sends) must be admin-only.
    st = commit('B', [(f'reports/{rep}',
                       {'status': 'reviewed'}, ('reviewedAt',), True)
                      for _, rep in reps])
    check('non-admin bulk report update denied', st == 403, f'http {st}')

    # Report history queries are admin-only except own filings.
    st, _ = query('B', 'reports', 'ownerId', users['A']['uid'])
    check('non-admin owner-history query denied', st == 403, f'http {st}')
    st, _ = query('B', 'reports', 'listingId', req)
    check('non-admin listing-history query denied', st == 403, f'http {st}')
    st, _ = query('B', 'reports', 'reporterId', users['B']['uid'])
    check('reporter lists own reports (history)', st == 200, f'http {st}')

    # Warnings: only admins create; user reads own; others denied.
    warn_path = f"users/{users['A']['uid']}/warnings/e2e{ts}w1"
    st = create('B', warn_path, {
        'adminId': users['B']['uid'], 'reason': 'spam', 'note': 'x',
        'reportId': reps[0][1], 'listingId': req},
        ts_fields=('createdAt',), track=False)
    check('non-admin cannot create warning', st == 403, f'http {st}')
    st = create('A', warn_path, {
        'adminId': users['A']['uid'], 'reason': 'spam', 'note': '',
        'reportId': '', 'listingId': ''},
        ts_fields=('createdAt',), track=False)
    check('user cannot warn themselves', st == 403, f'http {st}')
    st, _ = list_sub('A', f"users/{users['A']['uid']}/warnings")
    check('user lists own warnings', st == 200, f'http {st}')
    st, _ = list_sub('B', f"users/{users['A']['uid']}/warnings")
    check('other user cannot list warnings', st == 403, f'http {st}')
    st, _ = get('B', warn_path)
    check('other user cannot read a warning', st == 403, f'http {st}')

    # admin_warning notification is admin-only, even with a real
    # listing attached; warning fields cannot ride other types.
    notif = f"users/{users['A']['uid']}/notifications/warn_e2e{ts}"
    st = create('B', notif, {
        'type': 'admin_warning', 'actorId': users['B']['uid'],
        'actorName': 'Elver', 'listingId': req, 'listingTitle': '',
        'applicationId': '', 'stars': 0, 'warningReason': 'spam',
        'warningNote': 'x', 'read': False},
        ts_fields=('createdAt',), track=False)
    check('non-admin admin_warning notification denied', st == 403,
          f'http {st}')
    st = create('B', f"users/{users['A']['uid']}/notifications/e2e{ts}smuggle", {
        'type': 'saved_search_match', 'actorId': users['B']['uid'],
        'actorName': '', 'listingId': req, 'listingTitle': 'x',
        'applicationId': '', 'stars': 0, 'warningReason': 'spam',
        'warningNote': 'x', 'read': False},
        ts_fields=('createdAt',), track=False)
    check('warning payload on other type denied', st == 403, f'http {st}')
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
