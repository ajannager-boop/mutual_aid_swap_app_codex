#!/usr/bin/env python3
"""Live E2E: completed-chat archive + reopen request.

Two temp accounts complete a connection; archive is read-only,
own-view delete hides only for the deleter, reopen request ->
decline (cooldown) and request -> accept (writable again),
block stops requests, forged notices denied. Cleans up.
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
    print(('PASS' if ok else 'FAIL'), name, flush=True)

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
        if k in ('createdAt', 'expiresAt') or isinstance(v, float):
            continue  # timestamps/double round-trip formats differ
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
    email = f'e2e-arch-{k.lower()}-{ts}@example.com'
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
        'listingId': lid, 'listingTitle': 'E2E archive listing',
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

def commit_raw(actor, writes):
    """writes: list of dicts passed through to Firestore commit."""
    return http('POST', f'{FS}:commit', {'writes': writes},
                users[actor]['token'])[0]

def doc_name(path):
    return f'projects/{PROJECT}/databases/(default)/documents/{path}'

def transform_write(path, fields, transforms):
    return {'update': {'name': doc_name(path),
                       'fields': {k: enc(v) for k, v in fields.items()}},
            'updateMask': {'fieldPaths': list(fields) +
                           [t['fieldPath'] for t in transforms]},
            'updateTransforms': transforms,
            'currentDocument': {'exists': True}}

def message(actor, app, mid, text):
    path = f'applications/{app}/messages/{mid}'
    st = commit(actor, [(path, {
        'applicationId': app, 'senderId': users[actor]['uid'],
        'senderName': users[actor]['name'], 'text': text,
        'createdAt': now_iso(), 'read': False, 'kind': 'text'},
        ('createdAtTs',), False, None)])
    if st != 200 and _state_matches(actor, path, {'text': text}):
        st = 200  # response lost after the write landed; retry denied
    if st == 200:
        created.append((actor, path))
    return st

def app_field(k, app, field):
    st, f = get(k, f'applications/{app}')
    if st != 200:
        return f'http{st}'
    v = f.get(field, {})
    return v.get('stringValue', v)

def hidden_for(k, app):
    st, f = get(k, f'applications/{app}')
    vals = f.get('archiveHiddenFor', {}).get('arrayValue', {}).get('values', [])
    return [v.get('stringValue') for v in vals]

def hide_archive(k, app):
    return commit_raw(k, [transform_write(
        f'applications/{app}', {},
        [{'fieldPath': 'archiveHiddenFor',
          'appendMissingElements': {'values': [enc(users[k]['uid'])]}}])])

def request_reopen(k, app):
    return commit_raw(k, [transform_write(
        f'applications/{app}',
        {'chatReopenState': 'requested',
         'chatReopenRequestedBy': users[k]['uid']},
        [{'fieldPath': 'chatReopenRequestedAtTs',
          'setToServerValue': 'REQUEST_TIME'},
         {'fieldPath': 'archiveHiddenFor',
          'removeAllFromArray': {'values': [enc(users[k]['uid'])]}}])])

def respond_reopen(k, app, accept, requester):
    if not accept:
        return update(k, f'applications/{app}',
                      {'chatReopenState': 'declined'})
    return commit_raw(k, [transform_write(
        f'applications/{app}', {'chatReopenState': 'open'},
        [{'fieldPath': 'archiveHiddenFor',
          'removeAllFromArray': {'values': [enc(users[k]['uid']),
                                            enc(users[requester]['uid'])]}}])])

def complete_connection(lid, app):
    return commit('A', [
        (f'applications/{app}', {'status': 'completed'}, (), True, ['status']),
        (f'requests/{lid}', {'status': 'completed'}, (), True, ['status'])])

def setup_completed(tag):
    lid = f'e2e-arch-{tag}-{ts}'
    assert listing(lid, f'E2E archive {tag}') == 200
    app, st = apply_('B', lid)
    assert st == 200, st
    st = select('B', lid, app)
    assert st == 200, ('select', st)
    st = message('B', app, f'm1-{tag}', 'hello before completion')
    assert st == 200, ('m1', st)
    st = message('A', app, f'm2-{tag}', 'address shared here')
    assert st == 200, ('m2', st)
    st = complete_connection(lid, app)
    if st != 200 and app_status('A', app) == 'completed':
        st = 200
    assert st == 200, ('complete', st)
    return lid, app

def main():
    for k, n in [('A', 'Owner A'), ('B', 'Bee B'), ('C', 'Cee C')]:
        check(f'profile {k}', signup(k, n) == 200)

    # --- Decline path ---
    lid, app = setup_completed('decline')
    check('completed status', app_status('B', app) == 'completed')
    check('archive read history B',
          get('B', f'applications/{app}/messages/m2-decline')[0] == 200)
    check('archive write denied B',
          message('B', app, 'm3-decline', 'still here?') == 403)
    check('archive write denied A',
          message('A', app, 'm4-decline', 'me too') == 403)
    check('outsider read denied',
          get('C', f'applications/{app}/messages/m1-decline')[0] == 403)
    check('hide own archive B', hide_archive('B', app) == 200)
    check('hidden for B only',
          hidden_for('A', app) == [users['B']['uid']])
    check('request reopen B', request_reopen('B', app) == 200)
    check('request unhides requester', hidden_for('B', app) == [])
    check('reopen request notice A',
          notify('B', 'A', 'chat_reopen_request', lid, app) == 200
          and has_unread('A', 'chat_reopen_request'))
    check('self-accept denied', respond_reopen('B', app, True, 'B') == 403)
    check('decline A', respond_reopen('A', app, False, 'B') == 200)
    check('declined notice B',
          notify('A', 'B', 'chat_reopen_declined', lid, app) == 200
          and has_unread('B', 'chat_reopen_declined'))
    check('immediate re-request denied (cooldown)',
          request_reopen('B', app) == 403)
    check('write still denied after decline',
          message('B', app, 'm5-decline', 'please') == 403)
    check('forged reopen notice denied',
          notify('B', 'A', 'chat_reopen_accepted', lid, app) == 403)

    # --- Accept path ---
    lid2, app2 = setup_completed('accept')
    check('hide own archive A', hide_archive('A', app2) == 200)
    check('request reopen B2', request_reopen('B', app2) == 200)
    check('reopen request notice A2',
          notify('B', 'A', 'chat_reopen_request', lid2, app2) == 200)
    check('accept A', respond_reopen('A', app2, True, 'B') == 200)
    check('accept unhides both', hidden_for('A', app2) == [])
    check('accepted notice B',
          notify('A', 'B', 'chat_reopen_accepted', lid2, app2) == 200
          and has_unread('B', 'chat_reopen_accepted'))
    check('message after reopen B',
          message('B', app2, 'm3-accept', 'one more question') == 200)
    check('message after reopen A',
          message('A', app2, 'm4-accept', 'of course') == 200)
    check('message notice after reopen',
          notify('B', 'A', 'message_received', lid2, app2) == 200)

    # --- Block respected ---
    lid3, app3 = setup_completed('block')
    block_path = f"users/{users['A']['uid']}/blocks/{users['B']['uid']}"
    st = commit('A', [(block_path,
          {'name': 'Bee B'}, ('createdAt',), False, None)])
    if st != 200 and _state_matches('A', block_path, {'name': 'Bee B'}):
        st = 200
    check('A blocks B', st == 200)
    created.append(('A', block_path))
    check('reopen request blocked denied', request_reopen('B', app3) == 403)
    check('unblock', delete('A', block_path) == 200)
    st = request_reopen('B', app3)
    if st != 200 and app_field('B', app3, 'chatReopenState') == 'requested':
        st = 200  # response lost after the write landed
    check('reopen request after unblock', st == 200)
    group_checks()

def group_message(actor, lid, mid):
    path = f'requests/{lid}/groupMessages/{mid}'
    st = commit(actor, [(path, {
        'applicationId': lid, 'senderId': users[actor]['uid'],
        'senderName': users[actor]['name'], 'text': 'group hello',
        'createdAt': now_iso(), 'read': False, 'kind': 'text'},
        ('createdAtTs',), False, None)])
    if st != 200 and _state_matches(actor, path, {'text': 'group hello'}):
        st = 200
    if st == 200:
        created.append((actor, path))
    return st

def group_listing(tag, capacity, group_activity):
    lid = f'e2e-arch-{tag}-{ts}'
    fields = {
        'ownerId': users['A']['uid'], 'ownerName': 'Owner A',
        'ownerVerified': False, 'title': f'E2E {tag}',
        'description': 'e2e', 'offerCategory': 'food', 'subcategory': '',
        'kind': 'offer', 'status': 'open', 'locationLabel': 'Eindhoven',
        'countryCode': 'NL', 'city': 'Eindhoven', 'latitude': 51.44,
        'longitude': 5.48, 'rewardNote': '', 'createdAt': now_iso(),
        'expiresAt': now_iso(14), 'capacity': capacity,
        'participants': [users['A']['uid']],
        'communityId': '', 'communityName': ''}
    if group_activity is not None:
        fields['groupActivity'] = group_activity
    assert create('A', f'requests/{lid}', fields) == 200
    app, st = apply_('B', lid)
    assert st == 200
    assert select('B', lid, app) == 200
    return lid, app

def group_checks():
    # Soup distribution: capacity 10, toggle off -> no group chat.
    lid, app = group_listing('soup', 10, False)
    check('capacity>1 non-group: group message denied',
          group_message('A', lid, 'gm-soup') == 403)
    check('capacity>1 non-group: 1:1 message ok',
          message('A', app, 'm-soup', 'your shift is Saturday') == 200)
    # Walk: toggle on -> group chat for selected participants.
    lid2, app2 = group_listing('walk', 8, True)
    check('group activity: group message ok',
          group_message('A', lid2, 'gm-walk') == 200)
    check('group activity: participant group message ok',
          group_message('B', lid2, 'gm-walk-b') == 200)
    # Legacy: no field, capacity > 1 -> group (migration).
    lid3, app3 = group_listing('legacy', 8, None)
    check('legacy capacity>1: group message ok',
          group_message('A', lid3, 'gm-legacy') == 200)

def cleanup():
    seen = set()
    for actor, path in reversed(created):
        if path in seen:
            continue
        seen.add(path)
        delete(actor, path)
    # Applications/listings/messages created via helpers:
    for tag in ('decline', 'accept', 'block', 'soup', 'walk', 'legacy'):
        lid = f'e2e-arch-{tag}-{ts}'
        app = f"{lid}_{users['B']['uid']}"
        for mid in (f'm1-{tag}', f'm2-{tag}', f'm3-{tag}', f'm4-{tag}',
                    f'm-{tag}'):
            delete('B', f'applications/{app}/messages/{mid}')
            delete('A', f'applications/{app}/messages/{mid}')
        for mid in (f'gm-{tag}', f'gm-{tag}-b'):
            delete('A', f'requests/{lid}/groupMessages/{mid}')
            delete('B', f'requests/{lid}/groupMessages/{mid}')
        for mid in (f'm1-{tag}', f'm2-{tag}', f'm3-{tag}', f'm4-{tag}'):
            delete('B', f'applications/{app}/messages/{mid}')
            delete('A', f'applications/{app}/messages/{mid}')
        delete('A', f'applications/{app}')
        delete('A', f'requests/{lid}')
    residue = []
    for tag in ('decline', 'accept', 'block', 'soup', 'walk', 'legacy'):
        lid = f'e2e-arch-{tag}-{ts}'
        st, _ = get('A', f'requests/{lid}')
        if st == 200:
            residue.append(lid)
    for k in users:
        st, _ = http('POST',
                     f'https://identitytoolkit.googleapis.com/v1/accounts:delete?key={API_KEY}',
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
