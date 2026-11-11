import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/services/session_draft.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final at = DateTime(2026, 11, 11, 18);
  SessionDraft draft({
    String routine = 'gen_push',
    String uid = 'p1',
    bool anyDone = true,
    DateTime? savedAt,
    int activeSec = 0,
  }) =>
      SessionDraft(
        uid: uid,
        routineId: routine,
        routineName: routine == 'gen_push' ? 'Push' : 'Pull',
        sessionId: 's_$routine',
        startedAt: at.subtract(const Duration(minutes: 20)),
        savedAt: savedAt ?? at,
        activeSec: activeSec,
        sets: {
          'Bench Press': [
            {'kg': '60', 'reps': '10', 'rir': 2, 'done': anyDone,
              'skipped': false, 'restSec': 110},
            {'kg': '60', 'reps': '9', 'rir': 1, 'done': anyDone,
              'skipped': false, 'pain': true},
          ],
        },
        painCheck: const {'Bench Press': 'mild'},
        warmUp: const {'Bench Press': 'done'},
        readiness: const {'verdict': 'go', 'choice': 'asPlanned'},
      );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a draft survives a round trip through JSON, id and timing included',
      () {
    final back =
        SessionDraft.fromJson(jsonDecode(jsonEncode(draft().toJson())))!;
    expect(back.uid, 'p1');
    expect(back.routineId, 'gen_push');
    expect(back.routineName, 'Push');
    expect(back.sessionId, 's_gen_push');
    expect(back.startedAt, at.subtract(const Duration(minutes: 20)));
    expect(back.savedAt, at);
    expect(back.doneSets, 2);
    final s = back.sets['Bench Press']!;
    expect(s[0]['kg'], '60');
    expect(s[0]['rir'], 2);
    expect(s[0]['restSec'], 110);
    expect(s[1]['pain'], true);
    expect(back.painCheck['Bench Press'], 'mild');
    expect(back.warmUp['Bench Press'], 'done');
    expect(back.readiness?['choice'], 'asPlanned');
  });

  test('put back without asking only for the same routine, within 12 hours',
      () {
    final d = draft();
    expect(d.restorableFor('gen_push', at.add(const Duration(hours: 1))),
        isTrue);
    expect(d.restorableFor('gen_pull', at.add(const Duration(hours: 1))),
        isFalse);
    expect(d.restorableFor('gen_push', at.add(const Duration(hours: 13))),
        isFalse);
    expect(d.staleAt(at.add(const Duration(hours: 13))), isTrue);
    expect(d.expiredAt(at.add(const Duration(days: 6))), isFalse);
    expect(d.expiredAt(at.add(const Duration(days: 8))), isTrue);
    expect(draft(anyDone: false)
        .restorableFor('gen_push', at.add(const Duration(minutes: 5))),
        isFalse);
  });

  test('anything that is not a draft is ignored, not thrown', () {
    expect(SessionDraft.fromJson(null), isNull);
    expect(SessionDraft.fromJson('x'), isNull);
    expect(SessionDraft.fromJson({'routineId': 1}), isNull);
    expect(
        SessionDraft.fromJson(
            {'routineId': 'r', 'savedAt': 'no', 'sets': <String, dynamic>{}}),
        isNull);
  });

  group('A02 · one draft per routine', () {
    test('two sets in A, then B opened and logged: A is still there',
        () async {
      await draft().save();
      await draft(routine: 'gen_pull').save();
      final a = await SessionDraft.load('p1', 'gen_push');
      expect(a?.doneSets, 2);
      expect(a?.sets['Bench Press']?.first['kg'], '60');
      expect((await SessionDraft.load('p1', 'gen_pull'))?.doneSets, 2);
    });

    test('after a restart the right drafts are on the shelf, newest first',
        () async {
      await draft().save();
      await draft(routine: 'gen_pull', savedAt: at.add(const Duration(minutes: 5)))
          .save();
      // Another player on the same phone: not theirs to see.
      await draft(routine: 'gen_legs', uid: 'p2').save();
      final shelf = await SessionDraft.shelf('p1', at.add(const Duration(hours: 1)));
      expect([for (final d in shelf.kept) d.routineId], ['gen_pull', 'gen_push']);
      expect(shelf.removed, isEmpty);
    });

    test('clearing one routine leaves the other alone', () async {
      await draft().save();
      await draft(routine: 'gen_pull').save();
      await SessionDraft.clear('p1', 'gen_pull');
      expect(await SessionDraft.load('p1', 'gen_pull'), isNull);
      expect(await SessionDraft.load('p1', 'gen_push'), isNotNull);
    });

    test('a draft over a week old is removed and reported, never silently',
        () async {
      await draft().save();
      final shelf = await SessionDraft.shelf('p1', at.add(const Duration(days: 8)));
      expect(shelf.kept, isEmpty);
      expect([for (final d in shelf.removed) d.routineName], ['Push']);
      expect(await SessionDraft.load('p1', 'gen_push'), isNull);
    });

    test('a draft from the first version is moved under the player, once',
        () async {
      SharedPreferences.setMockInitialValues({
        'active_session_draft_v1': jsonEncode({
          'routineId': 'gen_push',
          'savedAt': at.toIso8601String(),
          'sets': {
            'Bench Press': [
              {'kg': '60', 'reps': '10', 'done': true, 'skipped': false},
            ],
          },
        }),
      });
      final shelf = await SessionDraft.shelf('p1', at.add(const Duration(hours: 1)));
      expect(shelf.kept.single.routineId, 'gen_push');
      final id = shelf.kept.single.sessionId;
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('active_session_draft_v1'), isNull);
      // Its id is now fixed: read again, it is the same.
      expect((await SessionDraft.load('p1', 'gen_push'))?.sessionId, id);
    });
  });

  group('A06 · timing', () {
    test('20 minutes in, 10 minutes closed, reopened: 20 active, 10 away',
        () {
      final d = draft(activeSec: 20 * 60);
      final back = d.resumedAt(at.add(const Duration(minutes: 10)));
      expect(back.activeSec, 20 * 60);
      expect(back.pausedSec, 10 * 60);
      expect(back.startedAt, d.startedAt);
      expect(back.sessionId, d.sessionId);
    });

    test('a night with the app closed is a pause, not session time', () {
      final d = draft(activeSec: 35 * 60);
      final back = d.resumedAt(at.add(const Duration(hours: 9)));
      expect(back.activeSec, 35 * 60);
      expect(back.pausedSec, 9 * 3600);
    });

    test('reopened within a minute: no pause recorded', () {
      final d = draft(activeSec: 60);
      expect(d.resumedAt(at.add(const Duration(seconds: 30))).pauses, isEmpty);
    });

    test('pauses kept are capped', () {
      var pauses = const <Map<String, String>>[];
      for (var i = 0; i < SessionDraft.kPausesKept + 5; i++) {
        pauses = SessionDraft.withPause(pauses, at.add(Duration(hours: i)),
            at.add(Duration(hours: i, minutes: 1)));
      }
      expect(pauses, hasLength(SessionDraft.kPausesKept));
      expect(SessionDraft.awaySec(pauses), SessionDraft.kPausesKept * 60);
    });
  });
}
