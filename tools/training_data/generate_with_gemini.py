"""Makes new training rows by itself: builds new players' prompts with the
app's own code, asks Gemini (Vertex, like the server does), checks every
answer (checks.py) and keeps only the good ones. No copying from ChatGPT.

    python3 generate_with_gemini.py --task workout_plan --n 200
    python3 generate_with_gemini.py --task nutrition_plan --n 200
    python3 generate_with_gemini.py --task all --n 200     # both, 200 each

--seed picks the players (a new seed, new players; the default is today's
date, so each day gives new ones). Run from the repo (it calls
`flutter test` on the generators in dart/).

Writes out/gemini_<task>_<seed>.jsonl (good rows, the form of the v5..v7
training files) and ..._rejected.jsonl with why. Stops early when Gemini
keeps failing. The AI-tracking prompts and the chat need a real player's
data, so they come from export_logged.py only.

Needs gcloud signed in with access to Vertex AI in the Firebase project.
"""
import argparse
import datetime
import json
import os
import shutil
import subprocess
import time
import urllib.error
import urllib.request

from checks import check, training_row

PROJECT = os.environ.get('NEXUS_PROJECT', 'nexus-90e55')
HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
OUT = os.path.join(HERE, 'out')
GENERATORS = {
    'workout_plan': ('gen_plan_prompts_test.dart', 'PLANS'),
    'nutrition_plan': ('gen_meal_data_test.dart', 'MEALS'),
}


def prompts(task, n, seed):
    """n new prompts from the app's own code (the generator in dart/)."""
    name, env = GENERATORS[task]
    os.makedirs(OUT, exist_ok=True)
    out = os.path.join(OUT, f'prompts_{task}_{seed}.jsonl')
    test = os.path.join(REPO, 'test', f'_tmp_{name}')
    shutil.copy(os.path.join(HERE, 'dart', name), test)
    try:
        subprocess.run(['flutter', 'test', test], cwd=REPO, check=True,
                       env={**os.environ, f'{env}_OUT': out, f'{env}_N': str(n), f'{env}_SEED': str(seed)})
    finally:
        os.remove(test)
    with open(out, encoding='utf-8') as f:
        return [json.loads(line)['prompt'] for line in f if line.strip()]


def token():
    return subprocess.check_output(['gcloud', 'auth', 'print-access-token'], text=True).strip()


def gemini(prompt, model, tok):
    url = (f'https://aiplatform.googleapis.com/v1/projects/{PROJECT}/locations/global'
           f'/publishers/google/models/{model}:generateContent')
    body = {'contents': [{'role': 'user', 'parts': [{'text': prompt}]}],
            'generationConfig': {'responseMimeType': 'application/json'}}
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method='POST',
                                 headers={'Authorization': f'Bearer {tok}', 'Content-Type': 'application/json'})
    with urllib.request.urlopen(req, timeout=120) as r:
        got = json.loads(r.read())
    parts = got['candidates'][0]['content'].get('parts', [])
    return ''.join(p.get('text', '') for p in parts)


def run(task, n, seed, model):
    todo = prompts(task, n, seed)
    tok, tok_at = token(), time.time()
    good_path = os.path.join(OUT, f'gemini_{task}_{seed}.jsonl')
    bad_path = os.path.join(OUT, f'gemini_{task}_{seed}_rejected.jsonl')
    good = errors = 0
    with open(good_path, 'w', encoding='utf-8') as g, open(bad_path, 'w', encoding='utf-8') as b:
        for i, prompt in enumerate(todo, 1):
            if time.time() - tok_at > 45 * 60:  # a gcloud token lasts an hour
                tok, tok_at = token(), time.time()
            msgs = [{'role': 'user', 'content': prompt}]
            try:
                answer = gemini(prompt, model, tok)
                errors = 0
            except (urllib.error.URLError, KeyError, IndexError, ValueError) as e:
                errors += 1
                print(f'{i}/{len(todo)} Gemini error: {e}')
                if errors >= 5:
                    print('5 errors in a row, stopping (see the error above).')
                    break
                time.sleep(10 * errors)
                continue
            ok, why, keep = check(task, msgs, answer)
            if ok:
                good += 1
                g.write(json.dumps(training_row(msgs, keep), ensure_ascii=False) + '\n')
            else:
                b.write(json.dumps({'why': why, 'prompt': prompt, 'answer': answer}, ensure_ascii=False) + '\n')
            if i % 10 == 0:
                print(f'{task}: {i}/{len(todo)} asked, {good} good')
    print(f'{task}: {good} good of {len(todo)} -> {os.path.relpath(good_path, REPO)}')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--task', choices=['workout_plan', 'nutrition_plan', 'all'], default='all')
    ap.add_argument('--n', type=int, default=100, help='prompts per task')
    ap.add_argument('--seed', type=int, default=int(datetime.date.today().strftime('%Y%m%d')))
    ap.add_argument('--model', default=os.environ.get('GEMINI_MODEL', 'gemini-3.8-flash'))
    a = ap.parse_args()
    for task in (GENERATORS if a.task == 'all' else [a.task]):
        run(task, a.n, a.seed, a.model)


if __name__ == '__main__':
    main()
