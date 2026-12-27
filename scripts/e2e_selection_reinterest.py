#!/usr/bin/env python3
"""Live E2E: selection notifications + re-interest after removal.

Reproduces Ercan's 2026-12-26 report with three temporary accounts:
A owns a capacity-1 listing, B and C show interest, A selects B
(C must get a visible not_selected notice), A removes B, B shows
interest again (owner must get a fresh application_received and B's
status must leave 'removed'), A selects B again same day (fresh
accepted / not_selected notices, not swallowed by dedupe ids).
Also covers re-interest after rejected / withdrawn / not_selected.

Simulates the client's exact writes, including the fresh-notice
delete-then-create for lifecycle events. Cleans up every doc and
account it creates; prints residue (must be none).
"""
import json, re, secrets, string, time, urllib.request, urllib.error
from datetime import datetime, timedelta, timezone
from pathlib import Path

src = Path(__file__).resolve().parent.parent / 'lib/core/firebase_options.dart'
# Web API key (the Android key is app-restricted and 403s on REST).
API_KEY = re.search(r"static const FirebaseOptions web = FirebaseOptions\(\s*apiKey: '([^']+)'",
                    src.read_text()).group(1)
PROJECT = 'paylas-yardimlasma'
FS = f'https://firestore.googleapis.com/v1/projects/{PROJECT}/databases/(default)/documents'
REF = {'Referer': 'https://paylas-yardimlasma.web.app/', 'Content-Type': 'application/json'}
users, created, results = {}, [], []

def check(name, ok):
    results.append((name, bool(ok)))
    print(('PASS' if ok else 'FAIL'), name)

def http(m, u, b=None, t=None):
    # Retry transient proxy/network truncations (IncompleteRead);
    # HTTP status answers (incl. 403 denials) are never retried.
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

def _state_matches(actor, path, fields):
    # A truncated response retries into a denial (create with
    # exists=false, or a status transition already applied);
    # verify the resulting state instead of trusting the status.
    st, f = get(actor, path)
    if st != 200:
        return False
    for k, v in fields.items():
        if k in ('createdAt', 'expiresAt'):
            continue
        if f.get(k) != enc(v):
            return False
    return True

def create(actor, path, fields, ts=('createdAtTs',)):
    st = commit(actor, [(path, fields, ts, False, None)])
    if st != 200 and _state_matches(actor, path, fields):
        st = 200
    if st == 200: created.append((actor, path))
    return st

def update(actor, path, fields):
    st = commit(actor, [(path, fields, (), True, list(fields))])
    if st != 200 and _state_matches(actor, path, fields):
        st = 200
    return st

def delete(actor, path):
    body = {'writes': [{'delete': f'projects/{PROJECT}/databases/(default)/documents/{path}'}]}
    return http('POST', f'{FS}:commit', body, users[actor]['token'])[0]

def get(actor, path):
    st, r = http('GET', f'{FS}/{path}', t=users[actor]['token'])
    return st, r.get('fields', {})

def now_iso(d=0):
    return (datetime.now(timezone.utc) + timedelta(days=d)).strftime('%Y-%m-%dT%H:%M:%S.000Z')

ts = int(time.time())
pw = ''.join(secrets.choice(string.ascii_letters + string.digits) for _ in range(24)) + 'Aa1!'

def signup(k, name):
    email = f'e2e-sel-{k.lower()}-{ts}@example.com'
    st, r = http('POST', f'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key={API_KEY}',
                 {'email': email, 'password': pw, 'returnSecureToken': True})
    assert st == 200, (k, st)
    users[k] = {'uid': r['localId'], 'token': r['idToken'], 'name': name}
    return create(k, f"users/{r['localId']}", {
        'name': name, 'photoUrl': '', 'skills': [], 'bio': 'e2e', 'languages': ['en'],
        'locationLabel': 'Eindhoven', 'countryCode': 'NL', 'city': 'Eindhoven',
        'latitude': 51.44, 'longitude': 5.48, 'rating': 0.0, 'helpGiven': 0,
        'helpReceived': 0, 'emailVerified': False, 'createdAt': now_iso()})

def listing(lid, title):
    return create('A', f'requests/{lid}', {
        'ownerId': users['A']['uid'], 'ownerName': 'Owner A',
        'ownerVerified': False, 'title': title, 'description': 'e2e',
        'offerCategory': 'food', 'subcategory': '', 'kind': 'request',
        'status': 'open', 'locationLabel': 'Eindhoven', 'countryCode': 'NL',
        'city': 'Eindhoven', 'latitude': 51.44, 'longitude': 5.48,
        'rewardNote': '', 'createdAt': now_iso(), 'expiresAt': now_iso(14),
        'capacity': 1, 'participants': [users['A']['uid']],
        'communityId': '', 'communityName': ''})

def apply_(k, lid, intro='hi'):
    app = f"{lid}_{users[k]['uid']}"
    return app, create(k, f'applications/{app}', {
        'requestId': lid, 'ownerId': users['A']['uid'], 'applicantId': users[k]['uid'],
        'status': 'pending', 'intro': intro, 'createdAt': now_iso()})

def notify(actor, recipient, typ, lid, app, dedupe=None, fresh=True):
    """Client notify(): lifecycle events delete the old deterministic
    notice first, then create a fresh unread one."""
    day = datetime.now().strftime('%Y%m%d')
    key = dedupe or f'{typ}_{app}_{users[actor]["uid"]}_{day}'
    path = f'users/{users[recipient]["uid"]}/notifications/{key}'
    if fresh:
        delete(actor, path)
    st = commit(actor, [(path, {
        'type': typ, 'actorId': users[actor]['uid'], 'actorName': users[actor]['name'],
        'listingId': lid, 'listingTitle': 'E2E selection listing',
        'applicationId': app, 'stars': 0, 'read': False}, ('createdAt',), None, None)])
    if st != 200 and _state_matches(recipient, path, {'type': typ}):
        st = 200
    if st == 200: created.append((actor, path))
    return st

def inbox(k):
    st, r = http('GET', f"{FS}/users/{users[k]['uid']}/notifications?pageSize=50",
                 t=users[k]['token'])
    out = {}
    for d in r.get('documents', []):
        f = d['fields']
        out[d['name'].rsplit('/', 1)[-1]] = (
            f['type']['stringValue'], f.get('read', {}).get('booleanValue', False))
    return out

def has_unread(k, typ):
    return any(t == typ and not read for t, read in inbox(k).values())

def mark_all_read(k):
    for nid in inbox(k):
        update(k, f'users/{users[k]["uid"]}/notifications/{nid}', {'read': True})

def app_status(k, app):
    st, f = get(k, f'applications/{app}')
    return f.get('status', {}).get('stringValue', '') if st == 200 else f'http{st}'

def select(k, lid, app):
    parts = [users['A']['uid'], users[k]['uid']]
    st = commit('A', [(f'applications/{app}', {'status': 'active'}, (), True, ['status']),
                        (f'requests/{lid}', {'participants': parts}, (), True, ['participants'])])
    if st != 200 and _state_matches('A', f'applications/{app}', {'status': 'active'}) \
            and _state_matches('A', f'requests/{lid}', {'participants': parts}):
        st = 200
    return st

def main():
    for k, n in [('A', 'Owner A'), ('B', 'Bee B'), ('C', 'Cee C')]:
        check(f'profile {k}', signup(k, n) == 200)
    lid = f'e2e-sel-{ts}'
    check('listing', listing(lid, 'E2E selection listing') == 200)
    app_b, st = apply_('B', lid); check('B interest', st == 200)
    app_c, st = apply_('C', lid); check('C interest', st == 200)
    check('B interest notice', notify('B', 'A', 'application_received', lid, app_b,
          dedupe=f"interest_{lid}_{users['B']['uid']}") == 200)
    check('C interest notice', notify('C', 'A', 'application_received', lid, app_c,
          dedupe=f"interest_{lid}_{users['C']['uid']}") == 200)
    check('owner sees both interests',
          sum(1 for t, _ in inbox('A').values() if t == 'application_received') == 2)

    # --- Scenario 1: select B, C must see not_selected ---
    check('select B', select('B', lid, app_b) == 200)
    check('accepted notice B', notify('A', 'B', 'application_accepted', lid, app_b) == 200)
    check('C waitlisted', update('A', f'applications/{app_c}', {'status': 'waitlisted'}) == 200)
    check('not_selected notice C', notify('A', 'C', 'not_selected', lid, app_c) == 200)
    check('C inbox has unread not_selected', has_unread('C', 'not_selected'))
    check('C status waitlisted', app_status('C', app_c) == 'waitlisted')

    # --- Scenario 2: remove B, B re-interests ---
    check('remove B', commit('A', [
        (f'applications/{app_b}', {'status': 'removed'}, (), True, ['status']),
        (f'requests/{lid}', {'participants': [users['A']['uid']]}, (), True, ['participants'])]) == 200)
    check('participant_removed notice B',
          notify('A', 'B', 'participant_removed', lid, app_b) == 200)
    check('spot_opened notice C', notify('A', 'C', 'spot_opened', lid, app_c) == 200)
    mark_all_read('A'); mark_all_read('B'); mark_all_read('C')
    check('B re-interest removed->pending',
          update('B', f'applications/{app_b}', {'status': 'pending', 'intro': 'again'}) == 200)
    check('B status pending (Connections label leaves removed)',
          app_status('B', app_b) == 'pending')
    check('fresh interest notice to owner',
          notify('B', 'A', 'application_received', lid, app_b,
                 dedupe=f"interest_{lid}_{users['B']['uid']}") == 200)
    check('owner inbox fresh unread application_received',
          has_unread('A', 'application_received'))

    # --- Second selection same day: fresh notices, no dedupe swallow ---
    check('select B again', select('B', lid, app_b) == 200)
    check('fresh accepted notice B',
          notify('A', 'B', 'application_accepted', lid, app_b) == 200)
    check('B inbox fresh unread accepted', has_unread('B', 'application_accepted'))
    check('C waitlisted again',
          update('A', f'applications/{app_c}', {'status': 'waitlisted'}) == 200)
    check('fresh not_selected notice C',
          notify('A', 'C', 'not_selected', lid, app_c) == 200)
    check('C inbox fresh unread not_selected', has_unread('C', 'not_selected'))

    # --- Re-interest variants on a second listing ---
    lid2 = f'e2e-sel2-{ts}'
    check('listing 2', listing(lid2, 'E2E variants listing') == 200)
    app2, st = apply_('B', lid2); check('B interest 2', st == 200)
    notify('B', 'A', 'application_received', lid2, app2,
           dedupe=f"interest_{lid2}_{users['B']['uid']}")
    check('reject B', update('A', f'applications/{app2}', {'status': 'rejected'}) == 200)
    notify('A', 'B', 'application_rejected', lid2, app2)
    mark_all_read('A')
    check('re-interest after rejected',
          update('B', f'applications/{app2}', {'status': 'pending', 'intro': 'retry'}) == 200)
    check('fresh notice after rejected',
          notify('B', 'A', 'application_received', lid2, app2,
                 dedupe=f"interest_{lid2}_{users['B']['uid']}") == 200
          and has_unread('A', 'application_received'))
    check('withdraw B', update('B', f'applications/{app2}', {'status': 'withdrawn'}) == 200)
    mark_all_read('A')
    check('re-interest after withdrawn',
          update('B', f'applications/{app2}', {'status': 'pending', 'intro': 'back'}) == 200)
    check('fresh notice after withdrawn',
          notify('B', 'A', 'application_received', lid2, app2,
                 dedupe=f"interest_{lid2}_{users['B']['uid']}") == 200
          and has_unread('A', 'application_received'))
    check('not_selected B', update('A', f'applications/{app2}',
          {'status': 'not_selected'}) == 200)
    mark_all_read('A')
    check('re-interest after not_selected',
          update('B', f'applications/{app2}', {'status': 'pending', 'intro': 'once more'}) == 200)
    check('fresh notice after not_selected',
          notify('B', 'A', 'application_received', lid2, app2,
                 dedupe=f"interest_{lid2}_{users['B']['uid']}") == 200
          and has_unread('A', 'application_received'))

def cleanup():
    seen = set()
    for actor, path in reversed(created):
        if path in seen: continue
        seen.add(path)
        # Owner of the doc deletes it; notifications also deletable by actor.
        delete(actor, path)
    # Residue probe: listings + applications must be gone for owner A.
    residue = []
    for path in [f'requests/e2e-sel-{ts}', f'requests/e2e-sel2-{ts}']:
        st, _ = get('A', path)
        if st == 200: residue.append(path)
    for k in users:
        st, _ = http('POST', f'https://identitytoolkit.googleapis.com/v1/accounts:delete?key={API_KEY}',
                     {'idToken': users[k]['token']})
        print('cleanup auth', k, st)
    print('residue:', residue or 'none')

if __name__ == '__main__':
    try:
        main()
    finally:
        cleanup()
    passed = sum(1 for _, ok in results if ok)
    print(f'{passed}/{len(results)} passed')
    raise SystemExit(0 if passed == len(results) else 1)
