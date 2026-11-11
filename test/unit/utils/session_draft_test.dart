import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/services/session_draft.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final at = DateTime(2026, 11, 11, 18);
  SessionDraft draft({String routine = 'gen_push', bool anyDone = true}) =>
      SessionDraft(
        routineId: routine,
        savedAt: at,
        sets: {
          'Bench Press': [
            {'kg': '60', 'reps': '10', 'rir': 2, 'done': anyDone,
              'skipped': false, 'restSec': 110},
            {'kg': '60', 'reps': '9', 'rir': 1, 'done': false,
              'skipped': false, 'pain': true},
          ],
        },
        painCheck: const {'Bench Press': 'mild'},
        warmUp: const {'Bench Press': 'done'},
        readiness: const {'verdict': 'go', 'choice': 'asPlanned'},
      );

  test('a draft survives a round trip through JSON, pain and effort included',
      () {
    final back = SessionDraft.fromJson(jsonDecode(jsonEncode(draft().toJson())))!;
    expect(back.routineId, 'gen_push');
    expect(back.savedAt, at);
    expect(back.doneSets, 1);
    final s = back.sets['Bench Press']!;
    expect(s[0]['kg'], '60');
    expect(s[0]['rir'], 2);
    expect(s[0]['restSec'], 110);
    expect(s[1]['pain'], true);
    expect(back.painCheck['Bench Press'], 'mild');
    expect(back.warmUp['Bench Press'], 'done');
    expect(back.readiness?['choice'], 'asPlanned');
  });

  test('restored only for the same routine, within 12 hours, with a set done',
      () {
    final d = draft();
    expect(d.restorableFor('gen_push', at.add(const Duration(hours: 1))), isTrue);
    expect(d.restorableFor('gen_pull', at.add(const Duration(hours: 1))), isFalse);
    expect(d.restorableFor('gen_push', at.add(const Duration(hours: 13))), isFalse);
    expect(draft(anyDone: false)
        .restorableFor('gen_push', at.add(const Duration(minutes: 5))), isFalse);
  });

  test('anything that is not a draft is ignored, not thrown', () {
    expect(SessionDraft.fromJson(null), isNull);
    expect(SessionDraft.fromJson('x'), isNull);
    expect(SessionDraft.fromJson({'routineId': 1}), isNull);
    expect(SessionDraft.fromJson({'routineId': 'r', 'savedAt': 'no', 'sets': <String, dynamic>{}}),
        isNull);
  });

  test('saved, loaded and cleared on the device: one draft at a time', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await SessionDraft.load(), isNull);
    await draft().save();
    expect((await SessionDraft.load())?.doneSets, 1);
    // A second save replaces the first; it never adds a second session.
    await draft(routine: 'gen_pull').save();
    expect((await SessionDraft.load())?.routineId, 'gen_pull');
    await SessionDraft.clear();
    expect(await SessionDraft.load(), isNull);
  });
}
