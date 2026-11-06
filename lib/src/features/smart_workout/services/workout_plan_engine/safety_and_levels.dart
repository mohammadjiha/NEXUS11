part of '../workout_plan_engine.dart';

/// Maps a split "category" (e.g. Push) to the Firebase muscle groups it hits.
const Map<String, List<String>> _categoryMuscles = {
  'Push': ['Chest', 'Shoulders', 'Triceps'],
  'Pull': ['Back', 'Biceps', 'Traps', 'Forearms'],
  'Upper Body': [
    'Chest',
    'Back',
    'Shoulders',
    'Biceps',
    'Triceps',
    'Traps',
    'Forearms',
  ],
  'Lower Body': ['Legs', 'Abs'],
  'Full Body': [
    'Legs',
    'Chest',
    'Back',
    'Shoulders',
    'Biceps',
    'Triceps',
    'Abs',
    'Traps',
    'Forearms',
  ],
  'Arms': ['Biceps', 'Triceps', 'Forearms'],
  'Shoulders & Arms': ['Shoulders', 'Biceps', 'Triceps'],
  'Chest': ['Chest'],
  'Back': ['Back', 'Traps'],
  'Shoulders': ['Shoulders'],
  'Legs': ['Legs', 'Abs'],
};

const List<String> _weekdays = [
  'MON',
  'TUE',
  'WED',
  'THU',
  'FRI',
  'SAT',
  'SUN',
];

/// Cumulative ceiling: which ExperienceLevel buckets a level may draw from.
List<String> _allowedExperienceLevels(String level) {
  switch (WorkoutPlanEngine.normalizeLevel(level)) {
    case 'advanced':
      return const ['Beginner', 'Intermediate', 'Advanced'];
    case 'intermediate':
      return const ['Beginner', 'Intermediate'];
    default:
      return const ['Beginner'];
  }
}

/// Exercise types that require advanced coordination/technique or carry
/// meaningfully higher injury risk (Olympic lifts, plyometric jumps,
/// max-effort powerlifting/strongman work) — reserved for Advanced players
/// ONLY, regardless of what the source data's ExperienceLevel field says.
///
/// This exists because the catalog's ExperienceLevel tagging is unreliable
/// for these types: e.g. several Kettlebell Clean & Press / Box Jump /
/// Suitcase Deadlift entries are mislabeled "Beginner" in the raw data even
/// though they're not appropriate first exercises for a new player.
const Set<String> _advancedOnlyTypes = {
  'olympic weightlifting',
  'plyometrics',
  'powerlifting',
  'strongman',
};

bool _isAdvancedOnlyType(ExerciseModel e) =>
    _advancedOnlyTypes.contains(e.exerciseType.trim().toLowerCase());

/// True when [e] is safe to surface for [level] once the advanced-only
/// exercise-type gate is applied on top of the normal ExperienceLevel check.
bool _passesSafetyGate(ExerciseModel e, String level) =>
    WorkoutPlanEngine.normalizeLevel(level) == 'advanced' || !_isAdvancedOnlyType(e);

/// Age (years) at/above which Olympic lifts and plyometric/jump work are
/// excluded for EVERY level — these need high technical coaching load
/// (Olympic lifts) or high joint impact (plyometrics) that general
/// older-adult exercise guidelines advise against regardless of how long
/// someone has trained.
const int _highRiskAgeCeiling = 60;

/// Physical-safety gate: unlike [_passesSafetyGate] (which only relaxes as
/// the player's *experience level* rises), this gate is driven by the
/// player's *body* and cannot be unlocked by leveling up — a player with
/// high fat mass (see [TrainingProfile.isHighAdiposity], which uses body
/// fat % + muscle mass rather than raw BMI so a muscular heavy player isn't
/// mistaken for an overweight one) or an older player stays excluded from
/// these exercise types even at Advanced.
bool _passesPhysicalSafetyGate(
  ExerciseModel e, {
  required bool highAdiposity,
  required int age,
}) {
  final type = e.exerciseType.trim().toLowerCase();
  if (highAdiposity && type == 'plyometrics') return false;
  if (age >= _highRiskAgeCeiling &&
      (type == 'plyometrics' || type == 'olympic weightlifting')) {
    return false;
  }
  return true;
}

// Per-level training volume. Evidence-based session budgets: ~15-25 hard
// sets/session ceiling; 2-3 exercises per muscle per session is the
// productive range (10-20 weekly sets/muscle spread over the split).
int _dayTarget(String level) {
  switch (WorkoutPlanEngine.normalizeLevel(level)) {
    case 'advanced':
      return 10;
    case 'intermediate':
      return 8;
    default:
      return 7;
  }
}
