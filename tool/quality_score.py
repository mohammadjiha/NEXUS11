#!/usr/bin/env python3
"""NEXUS quality score: one fixed rubric, measured from the code.

Every evaluation of the app uses this script, so two scores can always be
compared metric by metric. The rubric itself is documented in
docs/QUALITY_SCORE.md; change the weights or thresholds only there and here,
together, and say so in the commit.

Usage (from the repo root):
    flutter test --coverage          # writes coverage/lcov.info
    python3 tool/quality_score.py    # runs `dart analyze`, reads the rest

Options:
    --dart PATH        the dart binary (default: dart on PATH)
    --lcov PATH        coverage file (default: coverage/lcov.info)
    --analyzer-issues N   skip running the analyzer and use N
"""

import argparse
import glob
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# ── The rubric ───────────────────────────────────────────────────────────────
# (key, title, weight, value at which the metric earns 0, value for full marks)
# Each metric scores linearly between the two values and is clamped.
RUBRIC = [
    ('coverage', 'Test line coverage (%)', 25, 10, 60),
    ('screens', 'Screens with a widget test (%)', 10, 0, 50),
    ('firebase', 'Firebase calls outside the data layer', 15, 100, 0),
    ('analyzer', 'Analyzer issues (lib + test)', 10, 50, 0),
    ('strict', 'Strict analyzer modes on (of 3)', 5, 0, 3),
    ('catches', 'Silent `catch (_)` blocks', 10, 200, 0),
    ('bigfiles', 'Dart files over 800 lines', 10, 40, 0),
    ('fnfile', 'Largest Cloud Functions file (lines)', 5, 8000, 1500),
    ('fntests', 'Cloud Functions lines in a tested file (%)', 10, 0, 80),
]


def dart_files(*dirs):
    out = []
    for d in dirs:
        for p in glob.glob(os.path.join(ROOT, d, '**', '*.dart'), recursive=True):
            if p.endswith(('.g.dart', '.freezed.dart')) or p.endswith('firebase_options.dart'):
                continue
            out.append(p)
    return sorted(out)


def read(p):
    with open(p, encoding='utf-8') as f:
        return f.read()


def coverage(lcov):
    lf = lh = 0
    for line in read(lcov).splitlines():
        if line.startswith('LF:'):
            lf += int(line[3:])
        elif line.startswith('LH:'):
            lh += int(line[3:])
    return 100.0 * lh / lf if lf else 0.0


def screens_tested():
    names = set()
    for p in dart_files('lib'):
        names.update(re.findall(r'class (\w+Screen) extends', read(p)))
    tests = '\n'.join(read(p) for p in dart_files('test'))
    tested = {n for n in names if re.search(r'\b%s\b' % n, tests)}
    return 100.0 * len(tested) / len(names) if names else 0.0, len(tested), len(names)


FIREBASE = re.compile(
    r'FirebaseFirestore\.instance|FirebaseAuth\.instance|'
    r'FirebaseFunctions\.instance|FirebaseStorage\.instance|\.collection\(')


def firebase_outside_data():
    n = 0
    for p in dart_files('lib'):
        rel = os.path.relpath(p, ROOT)
        if '/data/' in rel or '/services/' in rel or 'repository' in rel:
            continue
        n += sum(1 for line in read(p).splitlines() if FIREBASE.search(line))
    return n


def analyzer_issues(dart):
    r = subprocess.run([dart, 'analyze', 'lib', 'test'], cwd=ROOT,
                       capture_output=True, text=True)
    out = r.stdout + r.stderr
    if 'No issues found' in out:
        return 0
    m = re.search(r'(\d+) issues? found', out)
    if not m:
        sys.exit('Could not read the analyzer result:\n' + out[-2000:])
    return int(m.group(1))


def strict_modes():
    text = read(os.path.join(ROOT, 'analysis_options.yaml'))
    return sum(1 for k in ('strict-casts', 'strict-inference', 'strict-raw-types')
               if re.search(r'^\s*%s:\s*true' % k, text, re.M))


def silent_catches():
    return sum(len(re.findall(r'catch \(_\)', read(p))) for p in dart_files('lib'))


def big_files():
    return sum(1 for p in dart_files('lib') if read(p).count('\n') > 800)


def functions_metrics():
    src = [p for p in glob.glob(os.path.join(ROOT, 'functions', '*.js'))
           if not p.endswith('.test.js')]
    largest = max((read(p).count('\n') for p in src), default=0)
    # Weighted by lines: one huge untested file must not hide behind several
    # small tested ones.
    lines = {p: read(p).count('\n') for p in src}
    tested = sum(n for p, n in lines.items() if os.path.exists(p[:-3] + '.test.js'))
    total = sum(lines.values())
    pct = 100.0 * tested / total if total else 0.0
    return largest, pct, tested, total


def points(weight, zero, full, value):
    if full == zero:
        return weight
    t = (value - zero) / (full - zero)
    return weight * max(0.0, min(1.0, t))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--dart', default='dart')
    ap.add_argument('--lcov', default=os.path.join(ROOT, 'coverage', 'lcov.info'))
    ap.add_argument('--analyzer-issues', type=int)
    a = ap.parse_args()

    if not os.path.exists(a.lcov):
        sys.exit('No %s: run `flutter test --coverage` first.' % a.lcov)

    scr_pct, scr_n, scr_total = screens_tested()
    fn_largest, fn_pct, fn_n, fn_total = functions_metrics()
    values = {
        'coverage': coverage(a.lcov),
        'screens': scr_pct,
        'firebase': firebase_outside_data(),
        'analyzer': a.analyzer_issues if a.analyzer_issues is not None
                    else analyzer_issues(a.dart),
        'strict': strict_modes(),
        'catches': silent_catches(),
        'bigfiles': big_files(),
        'fnfile': fn_largest,
        'fntests': fn_pct,
    }
    notes = {
        'screens': '%d of %d' % (scr_n, scr_total),
        'fntests': '%d of %d lines' % (fn_n, fn_total),
    }

    total = 0.0
    print('| Metric | Value | Points |')
    print('|---|---|---|')
    for key, title, weight, zero, full in RUBRIC:
        v = values[key]
        p = points(weight, zero, full, v)
        total += p
        shown = ('%.1f' % v) if isinstance(v, float) else str(v)
        if key in notes:
            shown += ' (%s)' % notes[key]
        print('| %s | %s | %.1f / %d |' % (title, shown, p, weight))
    print('| **Total** | | **%.1f / 100** |' % total)
    print()
    print('Score: %.1f / 10' % (total / 10))


if __name__ == '__main__':
    main()
