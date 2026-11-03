"""Takes the AI answers the app kept from real use (Firestore trainingData,
written by functions/training_log.js when a player opted in), checks each
one (checks.py) and writes the good ones as training rows.

    python3 export_logged.py                    # everything so far
    python3 export_logged.py --since 2026-11-01 # only rows from that day on
    python3 export_logged.py --forget-uid UID   # deletes one player's rows

Writes out/logged_<today>.jsonl (good rows, the same form as the v5..v7
training files) and out/logged_<today>_rejected.jsonl (each bad one with why),
and prints how many of each task passed. Rows already exported before are
skipped (out/seen.txt), so each run gives only what is new.

Needs gcloud signed in with access to the Firebase project.
"""
import argparse
import datetime
import hashlib
import json
import os
import subprocess
import urllib.parse
import urllib.request

from checks import check, training_row

PROJECT = os.environ.get('NEXUS_PROJECT', 'nexus-90e55')
BASE = f'https://firestore.googleapis.com/v1/projects/{PROJECT}/databases/(default)/documents'
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, 'out')


def token():
    return subprocess.check_output(['gcloud', 'auth', 'print-access-token'], text=True).strip()


def call(method, url, tok, body=None):
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={'Authorization': f'Bearer {tok}', 'Content-Type': 'application/json',
                                          'x-goog-user-project': PROJECT})
    with urllib.request.urlopen(req, timeout=60) as r:
        raw = r.read()
    return json.loads(raw) if raw else {}


def value(v):
    """A Firestore REST value as plain Python."""
    if 'stringValue' in v:
        return v['stringValue']
    if 'integerValue' in v:
        return int(v['integerValue'])
    if 'doubleValue' in v:
        return v['doubleValue']
    if 'booleanValue' in v:
        return v['booleanValue']
    if 'timestampValue' in v:
        return v['timestampValue']
    if 'arrayValue' in v:
        return [value(x) for x in v['arrayValue'].get('values', [])]
    if 'mapValue' in v:
        return {k: value(x) for k, x in v['mapValue'].get('fields', {}).items()}
    return None


def logged(tok):
    """Every trainingData doc, as (name, fields)."""
    page = ''
    while True:
        q = {'pageSize': 300}
        if page:
            q['pageToken'] = page
        got = call('GET', f'{BASE}/trainingData?{urllib.parse.urlencode(q)}', tok)
        for d in got.get('documents', []):
            yield d['name'], {k: value(v) for k, v in d.get('fields', {}).items()}
        page = got.get('nextPageToken')
        if not page:
            return


def player_key(uid):
    """training_log.js playerKey: the one-way key the rows carry."""
    return hashlib.sha256(f'nexus-training|{uid}'.encode()).hexdigest()[:16]


def forget(tok, uid):
    key, n = player_key(uid), 0
    for name, f in logged(tok):
        if f.get('player') == key:
            call('DELETE', f'https://firestore.googleapis.com/v1/{name}', tok)
            n += 1
    print(f'deleted {n} rows of player {key}')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--since', help='only rows from this day on (YYYY-MM-DD)')
    ap.add_argument('--forget-uid', help="delete this player's rows (when they ask)")
    ap.add_argument('--all', action='store_true', help='also rows exported before')
    a = ap.parse_args()
    tok = token()
    if a.forget_uid:
        forget(tok, a.forget_uid)
        return
    os.makedirs(OUT, exist_ok=True)
    seen_path = os.path.join(OUT, 'seen.txt')
    seen = set() if a.all or not os.path.exists(seen_path) else set(open(seen_path).read().split())
    today = datetime.date.today().isoformat()
    good, bad, counts, new_seen = [], [], {}, []
    dupes = set()
    for name, f in logged(tok):
        doc = name.rsplit('/', 1)[-1]
        if doc in seen or (a.since and str(f.get('createdAt', ''))[:10] < a.since):
            continue
        new_seen.append(doc)
        task, msgs, answer = f.get('task'), f.get('messages') or [], f.get('answer', '')
        key = hashlib.sha1(json.dumps([task, msgs], ensure_ascii=False).encode()).hexdigest()
        c = counts.setdefault(task, [0, 0])
        c[1] += 1
        if key in dupes:
            continue
        dupes.add(key)
        ok, why, keep = check(task, msgs, answer)
        if ok:
            c[0] += 1
            good.append(training_row(msgs, keep))
        else:
            bad.append({'doc': doc, 'task': task, 'why': why, 'answer': answer[:3000]})
    with open(os.path.join(OUT, f'logged_{today}.jsonl'), 'a', encoding='utf-8') as fh:
        fh.writelines(json.dumps(r, ensure_ascii=False) + '\n' for r in good)
    with open(os.path.join(OUT, f'logged_{today}_rejected.jsonl'), 'a', encoding='utf-8') as fh:
        fh.writelines(json.dumps(r, ensure_ascii=False) + '\n' for r in bad)
    with open(seen_path, 'a') as fh:
        fh.writelines(d + '\n' for d in new_seen)
    for task, (ok, n) in sorted(counts.items(), key=lambda x: str(x[0])):
        print(f'{task}: {ok} good of {n}')
    print(f'{len(good)} good rows -> out/logged_{today}.jsonl ({len(bad)} rejected, see out/logged_{today}_rejected.jsonl)')


if __name__ == '__main__':
    main()
