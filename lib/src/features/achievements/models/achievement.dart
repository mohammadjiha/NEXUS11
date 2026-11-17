/// A NEXUS achievement the player can turn into a share card («بطاقة
/// إنجاز»). Nothing new is awarded here: these are read from what the app
/// already counts — sessions, the streak, the trophy level, personal records,
/// the buddy goal.
///
/// Pure Dart; see test/unit/utils/achievement_card_test.dart.
library;

enum AchievementKind { workouts, streak, pr, level, buddyGoal }

/// Workout counts worth a card.
const kWorkoutMilestones = [10, 25, 50, 100, 200, 300, 500];

/// Streak lengths (days in a row) worth a card.
const kStreakMilestones = [7, 14, 30, 60, 100];

const _levelAr = {
  'bronze': 'البرونز',
  'silver': 'الفضة',
  'gold': 'الذهب',
  'diamond': 'الألماس',
};
const _levelEn = {
  'bronze': 'Bronze',
  'silver': 'Silver',
  'gold': 'Gold',
  'diamond': 'Diamond',
};

class Achievement {
  const Achievement({
    required this.kind,
    this.count = 0,
    this.exercise = '',
    this.kg = 0,
    this.level = '',
  });

  final AchievementKind kind;

  /// Workouts, streak days, or the buddy goal's workouts.
  final int count;

  /// For a PR: the exercise's name as the player reads it, and the weight.
  final String exercise;
  final double kg;

  /// For a level: 'bronze' | 'silver' | 'gold' | 'diamond'.
  final String level;

  String get id => switch (kind) {
        AchievementKind.workouts => 'workouts_$count',
        AchievementKind.streak => 'streak_$count',
        AchievementKind.pr => 'pr_${exercise.toLowerCase()}_$kg',
        AchievementKind.level => 'level_$level',
        AchievementKind.buddyGoal => 'buddy_$count',
      };

  /// Whether there is a number the player may choose to show (a PR's
  /// weight). Off by default on the card.
  bool get hasPrivateNumber => kind == AchievementKind.pr && kg > 0;

  String get emoji => switch (kind) {
        AchievementKind.workouts => '🏋️',
        AchievementKind.streak => '🔥',
        AchievementKind.pr => '🏆',
        AchievementKind.level => switch (level) {
            'bronze' => '🥉',
            'silver' => '🥈',
            'gold' => '🥇',
            'diamond' => '💎',
            _ => '🎖️',
          },
        AchievementKind.buddyGoal => '🤝',
      };

  /// A one- or two-word label for the kind, shown as a tag.
  String tag({required bool ar}) => switch (kind) {
        AchievementKind.workouts => ar ? 'تمارين' : 'Workouts',
        AchievementKind.streak => ar ? 'التزام' : 'Streak',
        AchievementKind.pr => ar ? 'رقم شخصي' : 'Personal record',
        AchievementKind.level => ar ? 'مستوى جديد' : 'New level',
        AchievementKind.buddyGoal => ar ? 'مع رفيقك' : 'With a buddy',
      };

  /// A short title for a small tile, next to [tag] (so it does not repeat
  /// it): the exercise for a PR, the count otherwise.
  String title({required bool ar}) => switch (kind) {
        AchievementKind.workouts =>
          ar ? '$count تمرين خلصتهم' : '$count workouts done',
        AchievementKind.streak =>
          ar ? '$count يوم ورا بعض' : '$count days in a row',
        AchievementKind.pr => exercise,
        AchievementKind.level => ar
            ? 'مستوى ${_levelAr[level] ?? level}'
            : '${_levelEn[level] ?? level} level',
        AchievementKind.buddyGoal =>
          ar ? 'تمرّنا سوا $count مرات' : 'Trained together $count times',
      };

  /// The big line on the card, in [ar] or English.
  String headline({required bool ar}) => switch (kind) {
        AchievementKind.workouts => ar
            ? 'أنهيت أول $count تمرين إلي في NEXUS'
            : 'I finished my first $count workouts on NEXUS',
        AchievementKind.streak => ar
            ? 'التزمت $count يوم ورا بعض'
            : '$count days in a row',
        AchievementKind.pr => ar
            ? 'رقم شخصي جديد في تمرين $exercise'
            : 'New personal record: $exercise',
        AchievementKind.level => ar
            ? 'وصلت لمستوى ${_levelAr[level] ?? level}'
            : 'I reached ${_levelEn[level] ?? level}',
        AchievementKind.buddyGoal => ar
            ? 'حققنا هدف الأسبوع: تمرّنا سوا $count مرات'
            : 'Weekly goal done: trained together $count times',
      };

  /// The smaller line under it.
  String subline({required bool ar}) => switch (kind) {
        AchievementKind.workouts =>
          ar ? 'خطوة جديدة نحو هدفي' : 'One more step toward my goal',
        AchievementKind.streak =>
          ar ? 'ما وقّفت — وكمّلت' : "Didn't stop — kept going",
        AchievementKind.pr => ar ? 'إنجاز جديد' : 'A new best',
        AchievementKind.level =>
          ar ? 'كل تمرين بيفرق' : 'Every workout counts',
        AchievementKind.buddyGoal =>
          ar ? 'مع رفيق الالتزام' : 'With my workout buddy',
      };

  /// The big number on the "with the number" design: the count, or — only
  /// when the player turns it on — a PR's weight.
  String bigNumber({required bool showWeight, required String unitWeight}) =>
      switch (kind) {
        AchievementKind.pr => showWeight ? unitWeight : '',
        AchievementKind.level => '',
        _ => '$count',
      };
}

/// Every achievement the player holds, newest kinds first: workout
/// milestones reached, streak milestones reached (the longest streak), the
/// trophy level, and their top personal records ([records]: exercise name →
/// kg, shown by [exerciseLabel]).
List<Achievement> earnedAchievements({
  required int sessions,
  required int longestStreak,
  required String trophyLevel,
  required Map<String, double> records,
  String Function(String name)? exerciseLabel,
  int buddyGoal = 0,
  int topRecords = 3,
}) {
  final out = <Achievement>[
    if (buddyGoal > 0)
      Achievement(kind: AchievementKind.buddyGoal, count: buddyGoal),
    if (_levelAr.containsKey(trophyLevel))
      Achievement(kind: AchievementKind.level, level: trophyLevel),
  ];
  final bestRecords = records.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final e in bestRecords.take(topRecords)) {
    out.add(Achievement(
      kind: AchievementKind.pr,
      exercise: exerciseLabel?.call(e.key) ?? e.key,
      kg: e.value,
    ));
  }
  for (final s in kStreakMilestones.reversed) {
    if (longestStreak >= s) {
      out.add(Achievement(kind: AchievementKind.streak, count: s));
    }
  }
  for (final w in kWorkoutMilestones.reversed) {
    if (sessions >= w) out.add(Achievement(kind: AchievementKind.workouts, count: w));
  }
  return out;
}

/// What a session that just ended achieved: a workout milestone reached
/// exactly now ([sessionsAfter]), and personal records — an exercise lifted
/// heavier than its best before ([bestBefore], name → kg; a first-ever lift
/// is no record). [lifted]: name → the heaviest weight done today.
List<Achievement> sessionAchievements({
  required int sessionsAfter,
  required Map<String, double> lifted,
  required Map<String, double> bestBefore,
  String Function(String name)? exerciseLabel,
}) {
  final out = <Achievement>[];
  final prs = [
    for (final e in lifted.entries)
      if ((bestBefore[e.key] ?? 0) > 0 && e.value > bestBefore[e.key]!) e,
  ]..sort((a, b) => b.value.compareTo(a.value));
  for (final e in prs) {
    out.add(Achievement(
      kind: AchievementKind.pr,
      exercise: exerciseLabel?.call(e.key) ?? e.key,
      kg: e.value,
    ));
  }
  if (kWorkoutMilestones.contains(sessionsAfter)) {
    out.add(Achievement(kind: AchievementKind.workouts, count: sessionsAfter));
  }
  return out;
}

/// The name on the card: what the player typed, else their first name;
/// trimmed to fit.
String cardName(String typed, String firstName) {
  final t = typed.trim().isNotEmpty ? typed.trim() : firstName.trim();
  return t.length > 24 ? t.substring(0, 24) : t;
}
