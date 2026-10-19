import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/achievements/models/achievement.dart';

void main() {
  test('what the player holds: milestones, streaks, level, top records', () {
    final list = earnedAchievements(
      sessions: 27,
      longestStreak: 15,
      trophyLevel: 'silver',
      records: const {'Bench': 80, 'Squat': 120, 'Curl': 20, 'Row': 70},
      topRecords: 2,
    );
    final ids = list.map((a) => a.id).toList();
    expect(ids, containsAll(['workouts_10', 'workouts_25', 'streak_7', 'streak_14', 'level_silver']));
    expect(ids, isNot(contains('workouts_50')));
    expect(ids, isNot(contains('streak_30')));
    // Only the two heaviest records.
    expect(list.where((a) => a.kind == AchievementKind.pr).map((a) => a.exercise),
        ['Squat', 'Bench']);
  });

  test('a new player has nothing yet', () {
    expect(
      earnedAchievements(sessions: 3, longestStreak: 2, trophyLevel: 'none', records: const {}),
      isEmpty,
    );
  });

  test('a session: a heavier lift is a record, a first lift is not', () {
    final a = sessionAchievements(
      sessionsAfter: 10,
      lifted: const {'Bench': 85, 'Squat': 100, 'NewOne': 40},
      bestBefore: const {'Bench': 80, 'Squat': 110},
    );
    expect(a.first.kind, AchievementKind.pr);
    expect(a.first.exercise, 'Bench');
    expect(a.where((x) => x.kind == AchievementKind.pr), hasLength(1));
    expect(a.last.id, 'workouts_10');
    expect(
      sessionAchievements(sessionsAfter: 11, lifted: const {}, bestBefore: const {}),
      isEmpty,
    );
  });

  test('the weight is never on the card unless asked', () {
    const pr = Achievement(kind: AchievementKind.pr, exercise: 'Bench', kg: 100);
    expect(pr.hasPrivateNumber, isTrue);
    expect(pr.bigNumber(showWeight: false, unitWeight: '100 kg'), isEmpty);
    expect(pr.bigNumber(showWeight: true, unitWeight: '100 kg'), '100 kg');
    expect(pr.headline(ar: true), isNot(contains('100')));
    const w = Achievement(kind: AchievementKind.workouts, count: 10);
    expect(w.headline(ar: true), 'أنهيت أول 10 تمرين إلي في NEXUS');
    expect(w.headline(ar: false), contains('first 10 workouts'));
  });

  test('the name: typed, else the first name, never too long', () {
    expect(cardName('', 'Salim'), 'Salim');
    expect(cardName('  The Beast ', 'Salim'), 'The Beast');
    expect(cardName('x' * 40, 'Salim').length, 24);
  });
}
