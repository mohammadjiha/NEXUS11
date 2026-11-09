# NEXUS quality score

One fixed rubric, so that every evaluation of the app is measured the same
way and two scores can be compared metric by metric. The numbers come from
`tool/quality_score.py`, never from judgement.

## How to score

```sh
flutter test --coverage            # writes coverage/lcov.info
python3 tool/quality_score.py      # runs dart analyze and reads the code
```

## The rubric (100 points)

Each metric scores linearly between the value that earns **0** and the value
that earns **full marks**, and is clamped to that range.

| Metric | Weight | 0 points at | Full marks at | How it is measured |
|---|---|---|---|---|
| Test line coverage | 25 | ≤ 10% | ≥ 60% | `LH / LF` summed over `coverage/lcov.info` |
| Screens with a widget test | 10 | 0% | ≥ 50% | `class …Screen extends` in `lib/` whose name appears in `test/` |
| Firebase calls outside the data layer | 15 | ≥ 100 | 0 | lines with `Firebase*.instance` or `.collection(` in `lib/`, outside `/data/`, `/services/` and `*repository*` |
| Analyzer issues | 10 | ≥ 50 | 0 | `dart analyze lib test` |
| Strict analyzer modes | 5 | 0 of 3 | 3 of 3 | `strict-casts`, `strict-inference`, `strict-raw-types` set to `true` |
| Silent `catch (_)` blocks | 10 | ≥ 200 | 0 | occurrences of `catch (_)` in `lib/` |
| Dart files over 800 lines | 10 | ≥ 40 | 0 | files in `lib/` (generated files excluded) |
| Largest Cloud Functions file | 5 | ≥ 8000 lines | ≤ 1500 lines | `functions/*.js` |
| Cloud Functions lines in a tested file | 10 | 0% | ≥ 80% | lines of `functions/X.js` that have a `functions/X.test.js` |

The score out of 10 is the total divided by 10.

Change a weight or threshold only in this file and in the script together,
and say so in the commit. A change makes earlier scores incomparable, so add
a row to the history noting it.

## History

| Date | Commit | Score | Notes |
|---|---|---|---|
| 2026-11-08 | `cf17d0e` (master after #148) | **3.4 / 10** (34.2 / 100) | First score on this rubric. Coverage 14.5%, 20 of 174 screens tested, 2 Firebase calls outside data, analyzer clean, 0 strict modes, 184 `catch (_)`, 30 files over 800 lines, `functions/index.js` 10,840 lines and untested. |
| 2026-11-08 | phase 1 PR | **5.1 / 10** (50.6 / 100) | Every `catch (_)` now logs its error (184 → 0). 29 of 30 files over 800 lines split into part files; the one left is the generated Phosphor icon table, a single class of constants that cannot span files. |
| 2026-11-08 | phase 2 PR | **6.4 / 10** (64.0 / 100) | `functions/index.js` split into 21 feature files plus `shared.js`; the largest is 912 lines. Every file has a `.test.js` (209 tests), so all 12,898 functions lines are in a tested file. The trigger definitions of all 114 functions are identical before and after. |
| 2026-11-08 | phase 3 PR | **8.7 / 10** (87.2 / 100) | strict-casts, strict-inference and strict-raw-types on; the 400 issues they raised fixed with no change in behaviour. 153 of 174 screens open in a widget test (was 20), 118 standalone widgets build in one, and 25 screens open on a seeded gym. Coverage 14.5% → 35.4%. |
| 2026-11-09 | `c55e8d2` (master after the auth hardening merge) | **8.6 / 10** (85.9 / 100) | The MFA and recovery work added 6 Firebase calls in screens (2 → 8), 2 `catch (_)`, and took `verify_phone_2fa_screen.dart` to 815 lines. |
| 2026-11-09 | auth cleanup PR | **8.7 / 10** (87.5 / 100) | Every Firebase call outside the data layer moved into a repository (8 → 0), both new `catch (_)` log their error, and the 2FA screen's leave dialog moved to a part file (763 lines). Only the generated Phosphor icon table is over 800 lines. |
| 2026-11-09 | coverage PR | **9.0 / 10** (90.4 / 100) | 252 screens and widgets opened on the seeded gym and used: every control pressed, what it opens filled in and pressed, then closed. Fails on anything that cannot be drawn; found and fixed a crash in the coach's player hero when an id is under 4 characters. Coverage 35.4% → 41.3%. |

### What earns the next points

- Coverage from 41.3% to 60%: up to +9.4. Opening and pressing are done; what is left is
  what the controls do: tests that fill a form with real values and assert what it writes,
  and tests for the repositories against the fakes.
- The Phosphor icon table, the one file over 800 lines: +0.2, only if it can be generated
  in parts.
