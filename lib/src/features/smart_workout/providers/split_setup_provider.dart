import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../../core/services/reminder_defaults.dart';
import '../../auth/data/auth_repository.dart';
import '../../nutrition/services/alarm_service.dart';
import '../../profile/providers/body_metrics_provider.dart';
import '../models/routine_model.dart';
import '../services/gemini_workout_service.dart';
import '../services/workout_plan_engine.dart';
import 'exercise_history_provider.dart';
import 'routines_provider.dart';

/// Stable notification ids for the weekly workout-reminder alarms — one slot
/// per weekday so re-scheduling a day cancels/replaces only that day's alarm.
/// Kept in a distinct range (9001-9007) to avoid colliding with meal/
/// supplement alarm ids scheduled elsewhere.
const Map<String, int> _kWeekdayAlarmIds = {
  'MON': 9001,
  'TUE': 9002,
  'WED': 9003,
  'THU': 9004,
  'FRI': 9005,
  'SAT': 9006,
  'SUN': 9007,
};

/// Maps weekday codes to [DateTime.weekday] values (1 = Monday … 7 = Sunday).
const Map<String, int> _kWeekdayNumbers = {
  'MON': 1,
  'TUE': 2,
  'WED': 3,
  'THU': 4,
  'FRI': 5,
  'SAT': 6,
  'SUN': 7,
};

class SplitSetupStatusNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    final user = ref.watch(authStateProvider).asData?.value;
    if (user == null) return false;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('appData')
          .doc('split_setup')
          .get()
          .timeout(const Duration(seconds: 5));
      return doc.data()?['isComplete'] as bool? ?? false;
    } catch (e) {
      debugPrint('Error loading split setup status: $e');
      return false; // Fail gracefully
    }
  }

  Future<void> completeSetup() async {
    state = const AsyncValue.loading();

    // Anchor the plan to today so it doesn't shift
    ref.read(splitSetupDataProvider.notifier).setPlanStartDate(DateTime.now());

    final user = ref.read(authStateProvider).asData?.value;
    if (user != null) {
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('appData')
            .doc('split_setup')
            .set({
              'isComplete': true,
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true)).timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint('Error saving split setup: $e');
      }
    }

    state = const AsyncValue.data(true);
  }
  Future<void> resetSetup() async {
    state = const AsyncValue.loading();
    final user = ref.read(authStateProvider).asData?.value;
    if (user != null) {
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .collection('appData')
            .doc('split_setup')
            .set({
              'isComplete': false,
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true)).timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint('Error resetting split setup: $e');
      }
    }
    state = const AsyncValue.data(false);
  }
}

final splitSetupStatusProvider =
    AsyncNotifierProvider<SplitSetupStatusNotifier, bool>(() {
      return SplitSetupStatusNotifier();
    });

class WorkoutDay {
  final String dayName;
  final String date;
  final String? fullDate;
  final String title;
  final List<String> categories;
  final String? assignedRoutineId;
  final String? assignedRoutineName;
  final bool isRest;

  WorkoutDay({
    required this.dayName,
    required this.date,
    this.fullDate,
    required this.title,
    required this.categories,
    this.assignedRoutineId,
    this.assignedRoutineName,
    this.isRest = false,
  });
}

// A simple provider to hold the wizard state in memory
class SplitSetupData {
  final int daysPerWeek;
  final String splitType;
  final List<String> trainingDays;
  final DateTime? planStartDate;
  final Map<String, String> swappedDates;

  /// Player experience level: 'beginner' | 'intermediate' | 'advanced'.
  /// Drives which exercises (by ExperienceLevel) and what training volume the
  /// generated plan uses. Empty string means "not chosen yet".
  final String experienceLevel;

  /// For the "Build My Own" (custom) split only: the muscle groups the player
  /// chose to train on each weekday (e.g. {'MON': ['Chest','Triceps']}).
  /// Keys are weekday codes (MON..SUN); values are Firebase MuscleGroup names.
  final Map<String, List<String>> customDayMuscles;

  /// Daily wall-clock time (device-local) the player wants to be reminded
  /// about their training sessions. Null means no reminder is set. Applies to
  /// every day in [trainingDays] — one weekly-repeating alarm per day.
  final int? reminderHour;
  final int? reminderMinute;

  /// Bumped every time the player asks to REBUILD the plan ("restart"). Mixed
  /// into the generation seed, so each rebuild produces a different — but
  /// still level-safe and score-ranked — set of exercises without redoing
  /// the whole setup wizard.
  final int planVariant;

  SplitSetupData({
    this.daysPerWeek = 4,
    this.splitType = '',
    this.trainingDays = const ['MON', 'WED', 'FRI', 'SAT'],
    this.planStartDate,
    this.swappedDates = const {},
    this.experienceLevel = '',
    this.customDayMuscles = const {},
    this.reminderHour,
    this.reminderMinute,
    this.planVariant = 0,
  });

  SplitSetupData copyWith({
    int? daysPerWeek,
    String? splitType,
    List<String>? trainingDays,
    DateTime? planStartDate,
    Map<String, String>? swappedDates,
    String? experienceLevel,
    Map<String, List<String>>? customDayMuscles,
    int? reminderHour,
    int? reminderMinute,
    bool clearReminder = false,
    int? planVariant,
  }) {
    return SplitSetupData(
      daysPerWeek: daysPerWeek ?? this.daysPerWeek,
      splitType: splitType ?? this.splitType,
      trainingDays: trainingDays ?? this.trainingDays,
      planStartDate: planStartDate ?? this.planStartDate,
      swappedDates: swappedDates ?? this.swappedDates,
      experienceLevel: experienceLevel ?? this.experienceLevel,
      customDayMuscles: customDayMuscles ?? this.customDayMuscles,
      reminderHour: clearReminder ? null : (reminderHour ?? this.reminderHour),
      reminderMinute:
          clearReminder ? null : (reminderMinute ?? this.reminderMinute),
      planVariant: planVariant ?? this.planVariant,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'daysPerWeek': daysPerWeek,
      'splitType': splitType,
      'trainingDays': trainingDays,
      'planStartDate': planStartDate?.toIso8601String(),
      'swappedDates': swappedDates,
      'experienceLevel': experienceLevel,
      'customDayMuscles': customDayMuscles,
      'reminderHour': reminderHour,
      'reminderMinute': reminderMinute,
      'planVariant': planVariant,
    };
  }

  factory SplitSetupData.fromJson(Map<String, dynamic> json) {
    return SplitSetupData(
      experienceLevel: json['experienceLevel'] as String? ?? '',
      daysPerWeek: json['daysPerWeek'] as int? ?? 4,
      splitType: json['splitType'] as String? ?? '',
      trainingDays:
          (json['trainingDays'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const ['MON', 'WED', 'FRI', 'SAT'],
      planStartDate: json['planStartDate'] != null
          ? DateTime.parse(json['planStartDate'] as String)
          : null,
      swappedDates:
          (json['swappedDates'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, v as String),
          ) ??
          const {},
      customDayMuscles:
          (json['customDayMuscles'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(
              k,
              (v as List<dynamic>?)?.map((e) => e as String).toList() ??
                  const <String>[],
            ),
          ) ??
          const {},
      reminderHour: json['reminderHour'] as int?,
      reminderMinute: json['reminderMinute'] as int?,
      planVariant: json['planVariant'] as int? ?? 0,
    );
  }
}

class SplitSetupDataNotifier extends AsyncNotifier<SplitSetupData> {
  @override
  Future<SplitSetupData> build() async {
    final user = ref.watch(authStateProvider).asData?.value;
    if (user == null) return SplitSetupData(planStartDate: DateTime.now());

    final docRef = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('appData')
        .doc('split_setup');

    // Stay live: a coach can edit this same doc from their side (Set/Edit
    // Plan), so we listen for remote changes instead of a one-time get() —
    // otherwise the player would need to restart the app to see updates.
    final sub = docRef.snapshots().listen((snap) {
      final data = snap.data()?['setupData'];
      if (data is Map<String, dynamic>) {
        final setupData = SplitSetupData.fromJson(data);
        state = AsyncData(setupData.planStartDate == null
            ? setupData.copyWith(planStartDate: DateTime.now())
            : setupData);
      }
    },
        onError: (Object error) {
              debugPrint('SplitSetup: setup doc stream failed: $error');
          },
      );
    ref.onDispose(sub.cancel);

    final doc = await docRef.get();
    final data = doc.data()?['setupData'];
    if (data is Map<String, dynamic>) {
      final setupData = SplitSetupData.fromJson(data);
      return setupData.planStartDate == null
          ? setupData.copyWith(planStartDate: DateTime.now())
          : setupData;
    }
    return SplitSetupData(planStartDate: DateTime.now());
  }

  Future<void> _saveData(SplitSetupData data) async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null) return;

    // Wrapped in try/catch like completeSetup()/resetSetup() below: a rejected
    // Firestore write (e.g. Security-Rules permission-denied when the plan is
    // coach-locked) must NOT bubble up as an uncaught async error — that was
    // crashing the whole app to the generic error screen when the player
    // saved. The in-memory state is already updated by the caller, so failing
    // the persist silently (logged) is safe; it retries on the next save.
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('appData')
          .doc('split_setup')
          .set({
            'setupData': data.toJson(),
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Error saving split setup data: $e');
    }
  }

  void setDaysPerWeek(int days) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final defaultDays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    final newTrainingDays = defaultDays.take(days).toList();
    final data = current.copyWith(
      daysPerWeek: days,
      trainingDays: newTrainingDays,
      splitType: '',
    );
    state = AsyncData(data);
    _saveData(data);
    _rescheduleWorkoutAlarms(data);
  }

  /// Sets (or clears, when [time] is null) the daily reminder time for
  /// training days, and (re)schedules a weekly ringing alarm + notification
  /// for every day in [trainingDays]. [title]/[body] are supplied by the
  /// caller (the wizard screen) so they can be localized with `.tr(context)`
  /// — this notifier has no BuildContext of its own.
  Future<void> setReminderTime(
    TimeOfDay? time, {
    String title = 'Workout time!',
    String body = "It's time for today's training session — let's go!",
  }) async {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final data = time == null
        ? current.copyWith(clearReminder: true)
        : current.copyWith(
            reminderHour: time.hour,
            reminderMinute: time.minute,
          );
    state = AsyncData(data);
    _saveData(data);
    await _rescheduleWorkoutAlarms(data, title: title, body: body);
  }

  /// Cancels every possible weekday alarm slot, then re-schedules one per
  /// active [SplitSetupData.trainingDays] if a reminder time is set. Safe to
  /// call after any change to trainingDays/reminderHour/reminderMinute.
  Future<void> _rescheduleWorkoutAlarms(
    SplitSetupData data, {
    String title = 'Workout time!',
    String body = "It's time for today's training session — let's go!",
  }) async {
    final alarm = AlarmService();
    for (final id in _kWeekdayAlarmIds.values) {
      await alarm.cancelAlarm(id);
    }

    final hour = data.reminderHour;
    final minute = data.reminderMinute;

    // A player who picked training days but never opened the time picker used
    // to get NOTHING here — this returned early on the null hour, so the whole
    // schedule was silently dropped and no workout reminder ever fired. Days
    // are the deliberate choice; the hour is a detail most people never touch.
    // We now fall back to a sensible evening slot so the reminder exists, and
    // flag it as automatic so the master switch in Profile Settings can turn
    // it off. An hour the player DID choose is never treated as automatic.
    final isDefaulted = hour == null || minute == null;
    final time = isDefaulted
        ? ReminderDefaults.workoutTime
        : TimeOfDay(hour: hour, minute: minute);

    for (final day in data.trainingDays) {
      final weekday = _kWeekdayNumbers[day];
      final id = _kWeekdayAlarmIds[day];
      if (weekday == null || id == null) continue;
      await alarm.scheduleWeeklyAlarm(
        id: id,
        title: title,
        body: body,
        weekday: weekday,
        time: time,
        isAutomatic: isDefaulted,
      );
    }
  }

  void setSplitType(String type) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final data = current.copyWith(splitType: type);
    state = AsyncData(data);
    _saveData(data);
  }

  /// Sets the player's experience level: 'beginner' | 'intermediate' | 'advanced'.
  void setExperienceLevel(String level) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final data = current.copyWith(experienceLevel: level);
    state = AsyncData(data);
    _saveData(data);
  }

  /// Custom split only: toggle a muscle group on/off for a given weekday.
  void toggleCustomMuscle(String day, String muscle) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final map = {
      for (final e in current.customDayMuscles.entries)
        e.key: List<String>.from(e.value),
    };
    final list = map[day] ?? <String>[];
    if (list.contains(muscle)) {
      list.remove(muscle);
    } else {
      list.add(muscle);
    }
    map[day] = list;
    final data = current.copyWith(customDayMuscles: map);
    state = AsyncData(data);
    _saveData(data);
  }

  void toggleTrainingDay(String day) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final days = List<String>.from(current.trainingDays);
    if (days.contains(day)) {
      days.remove(day);
    } else {
      if (days.length < current.daysPerWeek) {
        days.add(day);
        final week = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
        days.sort((a, b) => week.indexOf(a).compareTo(week.indexOf(b)));
      }
    }
    final data = current.copyWith(trainingDays: days);
    state = AsyncData(data);
    _saveData(data);
    _rescheduleWorkoutAlarms(data);
  }

  void setPlanStartDate(DateTime date) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final data = current.copyWith(planStartDate: date);
    state = AsyncData(data);
    _saveData(data);
  }

  /// REBUILD ("restart") the plan: bumps [SplitSetupData.planVariant], which
  /// reshuffles the score-ranked exercise picks into a fresh — but equally
  /// safe and personalized — weekly plan. Keeps split/days/level untouched,
  /// and clears day swaps so the new week starts clean.
  Future<void> regeneratePlan() async {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final data = current.copyWith(
      planVariant: current.planVariant + 1,
      swappedDates: const {},
    );
    state = AsyncData(data);
    await _saveData(data);
  }

  /// Undoes whatever swap [date] takes part in, from either end.
  ///
  /// addSwap() had no counterpart, so a swap was permanent. Once today became a
  /// rest day there was no card to tap and no way back — the player had to wait
  /// for the calendar to move past it. Removing both keys is what makes the
  /// map symmetric again; deleting only one would leave a dangling half that
  /// PlanGenerator would still act on from the other side.
  void removeSwap(String date) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final partner = current.swappedDates[date];
    if (partner == null) return;

    final newSwaps = Map<String, String>.from(current.swappedDates)
      ..remove(date)
      ..remove(partner);

    final data = current.copyWith(swappedDates: newSwaps);
    state = AsyncData(data);
    _saveData(data);
  }

  void addSwap(String date1, String date2) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final newSwaps = Map<String, String>.from(current.swappedDates);
    newSwaps[date1] = date2;
    newSwaps[date2] = date1;
    final data = current.copyWith(swappedDates: newSwaps);
    state = AsyncData(data);
    _saveData(data);
  }
}

/// The date whose workout should actually be shown ON [date].
///
/// WHY THIS EXISTS
/// ───────────────
/// `swappedDates` used to be consumed in exactly one place — PlanGenerator —
/// which builds the player's OWN generated plan. The coach-plan branch of the
/// home screen read `DateTime.now().weekday` directly and never looked at the
/// map at all, so a player following their coach could reschedule a day, see
/// "Swapped!", and watch the card not move. The swap was saved correctly the
/// whole time; nothing on screen was reading it.
///
/// Both plans go through this now.
///
/// Returns [date] unchanged when it is not part of any swap. The map is
/// symmetric (addSwap writes a→b AND b→a), so this resolves in one hop from
/// either end and cannot loop.
DateTime effectiveWorkoutDate(Map<String, String> swaps, DateTime date) {
  if (swaps.isEmpty) return date;
  final key = '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
  final target = swaps[key];
  if (target == null) return date;
  return DateTime.tryParse(target) ?? date;
}

final splitSetupDataProvider =
    AsyncNotifierProvider<SplitSetupDataNotifier, SplitSetupData>(() {
      return SplitSetupDataNotifier();
    });

/// The player's personalization profile: InBody/body-composition metrics, a
/// stable per-player seed (mixed with [SplitSetupData.planVariant] so a plan
/// REBUILD produces different picks), and lifting history for progressive
/// overload. Shared by plan generation AND single-exercise replacement so
/// both use the exact same personalization.
final trainingProfileProvider = Provider<TrainingProfile>((ref) {
  final uid = ref.watch(authStateProvider).asData?.value?.uid ?? '';
  final metrics = ref.watch(bodyMetricsProvider).asData?.value;
  final records = ref.watch(exerciseHistoryProvider).asData?.value ?? const {};
  final history = {
    for (final e in records.entries) e.key: e.value.weight,
  };
  final variant = ref.watch(splitSetupDataProvider).value?.planVariant ?? 0;
  // Golden-ratio mixing keeps consecutive variants well spread out.
  final seed = uid.hashCode ^ (variant * 0x9E3779B9);
  return metrics != null
      ? TrainingProfile.fromMetrics(metrics, seed: seed, history: history)
      : TrainingProfile(seed: seed, history: history);
});

/// A cached AI-generated plan tied to the exact setup that produced it. When
/// the setup (level/days/split/days-of-week) changes, the signature no longer
/// matches and the plan silently reverts to the rule engine — so the AI plan
/// can never go stale.
class AiWorkoutPlan {
  final String signature;
  final WorkoutPlanResult result;
  const AiWorkoutPlan(this.signature, this.result);
}

String _planSignature(SplitSetupData d) =>
    '${d.experienceLevel}|${d.daysPerWeek}|${d.splitType}|'
    '${(d.trainingDays.toList()..sort()).join(',')}|${d.planVariant}';

/// Holds the current AI plan (null = use the rule engine).
final aiWorkoutPlanProvider = StateProvider<AiWorkoutPlan?>((ref) => null);

/// True while Gemini is generating a plan (drives the button's loader).
final aiPlanGeneratingProvider = StateProvider<bool>((ref) => false);

/// Kicks off Gemini generation for the CURRENT setup and caches the result.
/// Safe: on any failure the service itself returns the rule-engine plan, so
/// this always ends with a valid plan and never throws.
Future<void> generateAiWorkoutPlan(WidgetRef ref) async {
  final setup = ref.read(splitSetupDataProvider).value ??
      SplitSetupData(planStartDate: DateTime.now());
  final catalog = ref.read(firebaseExerciseCatalogProvider).value ?? {};
  if (catalog.isEmpty) return;
  final profile = ref.read(trainingProfileProvider);

  ref.read(aiPlanGeneratingProvider.notifier).state = true;
  try {
    final result = await GeminiWorkoutService.generate(
      experienceLevel: setup.experienceLevel,
      daysPerWeek: setup.daysPerWeek,
      splitType: setup.splitType,
      trainingDays: setup.trainingDays,
      exerciseCatalog: catalog,
      startDate: setup.planStartDate ?? DateTime.now(),
      customDayMuscles: setup.customDayMuscles,
      profile: profile,
    );
    ref.read(aiWorkoutPlanProvider.notifier).state =
        AiWorkoutPlan(_planSignature(setup), result);
  } finally {
    ref.read(aiPlanGeneratingProvider.notifier).state = false;
  }
}

/// Full generated plan: the 7-day schedule plus the level-aware routines it
/// references, built from the real Firebase exercise database.
final workoutPlanResultProvider = Provider<WorkoutPlanResult>((ref) {
  final setupData =
      ref.watch(splitSetupDataProvider).value ??
      SplitSetupData(planStartDate: DateTime.now());
  final catalog = ref.watch(firebaseExerciseCatalogProvider).value ?? {};
  if (catalog.isEmpty) return WorkoutPlanResult.empty;

  // Prefer a cached AI plan when it matches the CURRENT setup exactly.
  //
  // …but run it through the day swaps first.
  //
  // THIS LINE WAS THE BUG. The cached result is the plan as it was GENERATED,
  // before the player moved anything. Returning it as-is meant swappedDates
  // was silently ignored for every player on an AI plan: rescheduling saved
  // to Firestore, showed "Swapped!", and the card did not move — because the
  // card was being served from a cache the swap never reached.
  //
  // The swaps are NOT part of _planSignature on purpose. A swap is not a
  // different plan, it is the same plan on rearranged days; putting it in the
  // signature would invalidate the cache and silently drop the player's
  // AI-generated plan back to the rule engine — losing the very thing they
  // waited for Gemini to build.
  final ai = ref.watch(aiWorkoutPlanProvider);
  if (ai != null && ai.signature == _planSignature(setupData)) {
    if (setupData.swappedDates.isEmpty) return ai.result;
    return WorkoutPlanResult(
      days: WorkoutPlanEngine.applyDaySwaps(
        ai.result.days,
        setupData.planStartDate ?? DateTime.now(),
        setupData.swappedDates,
      ),
      routines: ai.result.routines,
    );
  }

  final profile = ref.watch(trainingProfileProvider);

  return WorkoutPlanEngine.generate(
    experienceLevel: setupData.experienceLevel,
    daysPerWeek: setupData.daysPerWeek,
    splitType: setupData.splitType,
    trainingDays: setupData.trainingDays,
    exerciseCatalog: catalog,
    startDate: setupData.planStartDate ?? DateTime.now(),
    swaps: setupData.swappedDates,
    customDayMuscles: setupData.customDayMuscles,
    profile: profile,
  );
});

final generatedPlanProvider = Provider<List<WorkoutDay>>((ref) {
  return ref.watch(workoutPlanResultProvider).days;
});

/// Generated routines (id -> RoutineModel) for the current plan, with the
/// player's saved modifications overlaid on top (edits, intensity, quick-30…).
final generatedRoutinesProvider = Provider<Map<String, RoutineModel>>((ref) {
  final base = ref.watch(workoutPlanResultProvider).routines;
  final mods = ref.watch(routineModificationsProvider).value ?? const {};
  if (mods.isEmpty) return base;
  final out = <String, RoutineModel>{...base};
  for (final id in base.keys) {
    final modified = mods[id];
    if (modified != null) out[id] = modified;
  }
  return out;
});

/// Every routine a generated plan day might reference: the static asset catalog
/// plus the dynamically generated, level-aware routines. Resolve
/// `WorkoutDay.assignedRoutineId` against THIS (not `msRoutinesProvider`).
final resolvedRoutinesProvider = Provider<List<RoutineModel>>((ref) {
  final base = ref.watch(msRoutinesProvider).value ?? const <RoutineModel>[];
  final generated = ref.watch(generatedRoutinesProvider).values.toList();
  return [...base, ...generated];
});
