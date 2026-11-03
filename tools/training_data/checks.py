"""Checks one AI answer before it may become a training example for NEXUS's
own model, for every task the server logs (functions/training_log.js):

    check(task, messages, answer) -> (ok, reasons, answer_to_keep)

- workout_plan: the plan rules the server tests use (test_v5_server.py
  problems), with the player's week, list, injury and limits read back from
  the prompt itself, so a real player's prompt is checked like a made one.
- nutrition_plan: the grams set as the app sets them (fitPortions), then the
  app's own check (foods from the Jordan list, calories within 10%, protein,
  budget, 4-6 meals). The kept answer is the one with the app's grams.
- tracking_*: the JSON shape and limits each AI-tracking prompt asks for.
- chat: a real, not cut-off reply in the app's language.

A prompt that asks for Arabic needs an Arabic answer.
"""
import copy
import json
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'nexus_llm_server'))
from test_v5_server import problems as plan_problems  # noqa: E402
from test_v6_server import as_app_shows as meals_as_app_shows, meal_problems  # noqa: E402

TASKS = ('workout_plan', 'nutrition_plan', 'tracking_analysis', 'tracking_plan',
         'tracking_plan_adjust', 'tracking_meals', 'tracking_meals_adjust', 'chat')

# The catalog group of each target muscle the prompt names (the same map the
# made prompts carry in plan_prompts.jsonl).
GROUP = {'Chest': 'Chest', 'Lats': 'Back', 'Upper Back': 'Back', 'Lower Back': 'Back', 'Back': 'Back',
         'Shoulders': 'Shoulders', 'Quads': 'Legs', 'Hamstrings': 'Legs', 'Glutes': 'Legs',
         'Calves': 'Legs', 'Legs': 'Legs', 'Traps': 'Traps', 'Triceps': 'Triceps', 'Biceps': 'Biceps',
         'Abs': 'Abs', 'Obliques': 'Abs', 'Forearms': 'Forearms'}
CAND = re.compile(r'^(\d+)\. (.+?) — ([^,\n]+?)(?:, (Compound|Isolation))?(?:, ([^,\n★]+?))?( ★)?$', re.M)
ARABIC = re.compile(r'[\u0600-\u06FF]')
# How the app's prompts ask for Arabic (languageDirective and the AI-tracking ones).
ARABIC_ASKED = re.compile(r'set to Arabic|conversational Arabic|values in Arabic|in Arabic;')
DAYS = ('MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN')


def parse_json(text):
    """The JSON object in an answer, with or without a ``` fence."""
    t = str(text or '').strip()
    if '```' in t:
        t = t.split('```json')[-1] if '```json' in t else t.split('```')[1]
        t = t.split('```')[0]
    a, b = t.find('{'), t.rfind('}')
    if a < 0 or b < a:
        return None
    try:
        v = json.loads(t[a:b + 1])
    except ValueError:
        return None
    return v if isinstance(v, dict) else None


def plan_row(prompt):
    """What test_v5_server.problems needs, read from a workout-plan prompt
    (gemini_workout_service.dart buildPrompt). None when it can't be read."""
    m = re.search(r'The training days, in this order: (.+)\.$', prompt, re.M)
    if not m:
        return None
    week = [d.strip() for d in m[1].split(', ')]
    cands = []
    for i, (n, name, target, mech, equip, star) in enumerate(CAND.findall(prompt)):
        if int(n) != i:
            return None
        target = target.strip()
        cands.append({'n': i, 'name': name.strip(), 'target': target, 'group': GROUP.get(target, target),
                      'compound': mech == 'Compound', 'equip': (equip or '').strip(), 'liked': bool(star)})
    if not cands:
        return None
    cap = re.search(r'at most (\d+) exercises per day', prompt)
    focus = re.search(r'^- Wants to bring up: (.+)$', prompt, re.M)
    caution = re.search(r'^- Go easy on \(near the injury\): (.+)$', prompt, re.M)
    return {'week': week, 'cands': cands, 'max_per_day': int(cap[1]) if cap else 0,
            'focus': [f.strip() for f in focus[1].split(',')] if focus else [],
            'caution': [c.strip() for c in caution[1].split(',')] if caution else [],
            'low_recovery': 'Recovery is limited right now' in prompt}


def _num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def _text(v, most=2000):
    return isinstance(v, str) and 0 < len(v.strip()) <= most


def analysis_problems(prompt, a):
    out = []
    if not _text(a.get('summary')):
        out.append('no summary')
    if not _num(a.get('score')) or not 0 <= a['score'] <= 100:
        out.append(f'score {a.get("score")!r}')
    cats = {'nutrition', 'performance', 'heart', 'body', 'recovery', 'link'}
    sev = {'info', 'warning', 'critical'}
    for key, lo, hi in (('insights', 2, 5), ('alerts', 0, 3), ('suggestions', 1, 4)):
        xs = a.get(key)
        if not isinstance(xs, list) or not lo <= len(xs) <= hi:
            out.append(f'{key}: {len(xs) if isinstance(xs, list) else "none"}, wanted {lo}-{hi}')
            continue
        for x in xs:
            if not isinstance(x, dict) or not _text(x.get('title'), 200):
                out.append(f'{key}: an item without a title')
                continue
            if key != 'suggestions':
                if not _text(x.get('body')):
                    out.append(f'{key}: {x["title"]!r} has no body')
                if x.get('category') not in cats or x.get('severity') not in sev:
                    out.append(f'{key}: {x["title"]!r} category/severity')
                continue
            kind = x.get('type')
            if kind not in ('exercise_swap', 'nutrition', 'training_adjust'):
                out.append(f'suggestion type {kind!r}')
            elif kind == 'exercise_swap':
                old = str(x.get('oldExerciseName') or '')
                if 'CURRENT WEEKLY PLAN' not in prompt or not old or old not in prompt:
                    out.append(f'swap of {old!r}, not in the plan')
                if not isinstance(x.get('newExercise'), dict) or not _text(x['newExercise'].get('name'), 120):
                    out.append('swap without a new exercise')
            elif not _text(x.get('advice')):
                out.append(f'suggestion {x["title"]!r} has no advice')
            if not _text(x.get('reason')):
                out.append(f'suggestion {x["title"]!r} has no reason')
    return out


def week_problems(a, new):
    days = a.get('days')
    if not isinstance(days, dict) or not days:
        return ['no days']
    out = []
    if set(days) - set(DAYS):
        out.append(f'day keys {sorted(set(days) - set(DAYS))}')
    lo, hi = (3, 6) if new else (1, 7)
    if not lo <= len(days) <= hi:
        out.append(f'{len(days)} days, wanted {lo}-{hi}')
    for k, d in days.items():
        exs = d.get('exercises') if isinstance(d, dict) else None
        if not isinstance(exs, list):
            out.append(f'{k}: no exercises')
            continue
        if not _text(d.get('routineName'), 80):
            out.append(f'{k}: no routineName')
        if not ((4 <= len(exs) <= 6) if new else (1 <= len(exs) <= 10)):
            out.append(f'{k}: {len(exs)} exercises')
        names = []
        for e in exs:
            if not isinstance(e, dict) or not _text(e.get('name'), 80):
                out.append(f'{k}: an exercise without a name')
                continue
            names.append(e['name'].strip().lower())
            if not isinstance(e.get('sets'), int) or not 1 <= e['sets'] <= 6:
                out.append(f'{k}: {e["name"]} sets {e.get("sets")!r}')
            if not re.match(r'^\d{1,2}(-\d{1,2})?$', str(e.get('reps', '')).strip()):
                out.append(f'{k}: {e["name"]} reps {e.get("reps")!r}')
            if not _num(e.get('weight', 0)) or e.get('weight', 0) < 0:
                out.append(f'{k}: {e["name"]} weight {e.get("weight")!r}')
            if not _num(e.get('restTime')) or not 15 <= e['restTime'] <= 600:
                out.append(f'{k}: {e["name"]} rest {e.get("restTime")!r}')
        if len(set(names)) < len(names):
            out.append(f'{k}: an exercise twice')
    return out


def schedule_problems(a):
    meals = a.get('meals')
    if not isinstance(meals, list) or not 4 <= len(meals) <= 6:
        return [f'{len(meals) if isinstance(meals, list) else "no"} meals, wanted 4-6']
    out = []
    kcal = prot = 0
    for m in meals:
        if not isinstance(m, dict) or not _text(m.get('name'), 80) or not _text(m.get('items'), 600):
            out.append('a meal without a name or items')
            continue
        if not re.match(r'^\d{1,2}:\d{2}', str(m.get('time', ''))):
            out.append(f'{m["name"]}: time {m.get("time")!r}')
        if not _num(m.get('calories')) or not 50 <= m['calories'] <= 2000 or not _num(m.get('protein')):
            out.append(f'{m["name"]}: calories/protein')
            continue
        kcal += m['calories']
        prot += m['protein']
    for key, have in (('totalCalories', kcal), ('totalProtein', prot)):
        v = a.get(key)
        if not _num(v) or abs(v - have) > max(v, 1) * 0.1:
            out.append(f'{key} {v!r}, the meals add up to {have:.0f}')
    if _num(a.get('totalCalories')) and not 1200 <= a['totalCalories'] <= 5000:
        out.append(f'{a["totalCalories"]} kcal a day')
    if not _text(a.get('note'), 400):
        out.append('no note')
    return out


def chat_problems(answer):
    t = str(answer or '').strip()
    out = []
    if len(t) < 2:
        out.append('empty')
    if len(t) > 4000:
        out.append(f'{len(t)} characters')
    if t.count('```') % 2:
        out.append('cut off')
    return out


def check(task, messages, answer):
    """(ok, reasons, answer_to_keep) for one logged or made example."""
    if task not in TASKS:
        return False, [f'task {task!r}'], answer
    prompt = '\n'.join(str(m.get('content', '')) for m in messages)
    reasons = []
    keep = str(answer or '').strip()
    if task == 'chat':
        reasons = chat_problems(keep)
    else:
        a = parse_json(keep)
        if a is None:
            return False, ['no JSON'], keep
        if task == 'workout_plan':
            row = plan_row(prompt)
            reasons = ['prompt not readable'] if row is None else plan_problems(row, a)
        elif task == 'nutrition_plan':
            fitted = meals_as_app_shows(prompt, copy.deepcopy(a))
            reasons = meal_problems(prompt, fitted)
            keep = json.dumps(fitted, ensure_ascii=False)
        elif task == 'tracking_analysis':
            reasons = analysis_problems(prompt, a)
        elif task in ('tracking_plan', 'tracking_plan_adjust'):
            reasons = week_problems(a, new=task == 'tracking_plan')
        else:
            reasons = schedule_problems(a)
        if not reasons and task != 'nutrition_plan':
            keep = json.dumps(a, ensure_ascii=False)
    # A workout plan has no text for the player, only numbers and day types.
    arabic = task != 'workout_plan' and ARABIC_ASKED.search(prompt)
    if arabic and not ARABIC.search(keep):
        reasons.append('the prompt is Arabic, the answer is not')
    return not reasons, reasons, keep


def training_row(messages, answer):
    """One line of the training files: the prompt's messages, then the answer."""
    return {'messages': [{'role': m['role'], 'content': m['content']} for m in messages]
            + [{'role': 'assistant', 'content': answer}]}
