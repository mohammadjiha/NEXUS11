import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/services/reminder_defaults.dart';
import '../../auth/data/auth_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../../nutrition/services/alarm_service.dart';
import '../../profile/providers/body_metrics_provider.dart';
import '../models/injury_catalog.dart' show injuryLabel;
import '../models/routine_model.dart';
import '../services/gemini_workout_service.dart';
import '../services/training_conditions.dart';
import '../services/workout_plan_engine.dart';
import 'coach_plan_provider.dart';
import 'exercise_history_provider.dart';
import 'exercise_meta_provider.dart';
import 'exercise_prefs_provider.dart';
import 'gym_training_provider.dart';
import 'health_screen_provider.dart';
import 'routines_provider.dart';
import 'weekly_review_provider.dart';
import 'workout_history_provider.dart';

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

  /// How long the player has for a session, in minutes (30 / 45 / 60 / 90).
  /// 0 = no limit: the level's usual number of exercises. A shorter session
  /// gets fewer exercises — the big movers keep theirs first.
  final int sessionMinutes;

  /// Up to two muscles the player wants to bring up (catalog MuscleGroup
  /// names, e.g. 'Shoulders'). On days that train them they get an extra
  /// exercise ahead of the other smaller muscles, and an extra set each.
  final List<String> focusMuscles;

  /// When the current 5-week training block run began. Set when the setup
  /// wizard is finished, and — for a player who set up before blocks
  /// existed — the first time the app sees their setup, so nobody lands on
  /// a lighter week out of the blue on the day of the update.
  final DateTime? blockStart;

  // ── Training profile (what the player told us about themselves) ──────────
  //
  // Each answer drives one decision, and only that one:
  //   yearsTraining     how far to trust their "reps left" answers early on
  //                     (functions: onWorkoutFeedback calibration)
  //   sleepBucket       short sleep → one exercise fewer and one more rep in
  //                     reserve (TrainingProfile.lowRecovery)
  //   trainingPlace +   which exercises are possible at all
  //   homeEquipment     (TrainingProfile.fitsPlace)
  //   availableDays     which weekdays the plan may use; the training days
  //                     are spread across them (spreadTrainingDays)
  //   preferredExercises ranked up when they fit (WorkoutPlanEngine._pool)
  // Disliked exercises are not here — they go to the exercise exclusions
  // (exercise_prefs), the list the plan already keeps out.

  /// 0 = under 6 months, 1 = 6–12 months, 2 = 1–3 years, 3 = 3+ years;
  /// -1 = not answered.
  final int yearsTraining;

  /// Usual sleep: 0 = under 6 h, 1 = 6–7 h, 2 = 7–8 h, 3 = 8 h+;
  /// -1 = not answered.
  final int sleepBucket;

  /// 'gym' or 'home'.
  final String trainingPlace;

  /// For home: 'dumbbells', 'bands', 'kettlebell', 'barbell', 'bench',
  /// 'pullup_bar'.
  final List<String> homeEquipment;

  /// Weekdays the player is free (MON..SUN). Empty = not answered: any day.
  final List<String> availableDays;

  /// Library names of exercises the player likes.
  final List<String> preferredExercises;

  /// The training-profile questions have been answered (or skipped) once —
  /// players who set up before they existed see a card asking for them.
  final bool profileDone;

  /// The goal the player picked for training: 'muscle_gain' | 'fat_loss' |
  /// 'recomp' | 'strength' | 'power'. '' = take it from the body profile
  /// (what it always was). Strength and power exist only here.
  final String trainingGoal;

  // ── From the cycle review (cycle_review_provider.dart) ───────────────────
  //
  /// Volume for the coming blocks, from the last cycle review: +1 one more
  /// set on each muscle's main exercise, -1 one set fewer on the assistance
  /// exercises, 0 the level's usual. Absolute, not cumulative — each review
  /// sets it again, so it can never run away.
  final int volumeStep;

  /// Exercises the player asked to swap out at the cycle review, and the
  /// block they are swapped out for (the next one). Back the block after.
  final List<String> cycleSwapOut;
  final int cycleSwapBlock;

  // ── Over the months (training_conditions.dart) ──────────────────────────
  //
  /// The level-up offer was turned down — for [levelUpDismissedFor] — then.
  /// It comes back [kLevelOfferAgainDays] later.
  final DateTime? levelUpDismissedAt;
  final String levelUpDismissedFor;

  /// A suggestion to train a level lower (after a long break, or when the
  /// log says the level is too much) was turned down then.
  final DateTime? levelDownDismissedAt;

  /// Trained a level lower for a while: the level to go back to, and the
  /// block the lower level started in (the offer to go back comes once that
  /// block is over). '' / -1 = not stepped down.
  final String levelBefore;
  final int levelDownBlock;

  /// Temporary situations, each until its day (inclusive):
  ///   sick     — no training; the days after it come back lighter;
  ///   travel   — the plan uses what is at hand ([travelKit], like home);
  ///   ramadan  — shorter, lighter sessions.
  final DateTime? sickUntil;

  /// «راجع بعد انقطاع»: the player's answers about their latest break —
  /// [comebackFrom] is the last session day BEFORE it, which ties the
  /// answers to that one break (a later break asks again). [comebackReason]:
  /// 'busy' | 'sick' | 'injury'; [comebackTired]: "a bit tired" → the way
  /// back starts one notch lighter (comebackOf).
  final DateTime? comebackFrom;
  final String comebackReason;
  final bool comebackTired;
  final bool comebackPain;

  /// Where it hurts, when [comebackPain] (a PainRegion id; '' = elsewhere).
  final String comebackRegion;
  final DateTime? comebackAnsweredAt;

  /// The last readiness check before a session (readiness_check.dart):
  /// {at, sleep, energy, soreness, pain} — kept so the server can tell the
  /// coach about pain reported there.
  final Map<String, dynamic> lastReadiness;

  /// «الجدول الاحتياطي»: the fewest days a week the player can still make in
  /// a busy week (0 = not said) — what the backup week offers first.
  final int busyWeekDays;

  /// The backup week the player took (backup_week.dart), for the week that
  /// starts on its weekStart: {weekStart, keepIds, sessions: [routine json],
  /// days: [iso], left: [names]}. Another week ignores it ({} = none).
  final Map<String, dynamic> backupWeek;
  final DateTime? travelUntil;
  final List<String> travelKit;
  final DateTime? ramadanUntil;

  /// The workout reminder before Ramadan moved it after iftar: 'HH:MM',
  /// 'none' (there was none), or '' (not moved). Put back when it ends.
  final String ramadanPrevReminder;

  /// What the block count runs from.
  DateTime? get blockAnchor => blockStart ?? planStartDate;

  static bool _on(DateTime? until, DateTime now) {
    if (until == null) return false;
    final end = DateTime(until.year, until.month, until.day)
        .add(const Duration(days: 1));
    return now.isBefore(end);
  }

  bool sickOn(DateTime now) => _on(sickUntil, now);
  bool travelOn(DateTime now) => _on(travelUntil, now);
  /// Ramadan mode counts only in Ramadan (training_conditions.dart
  /// ramadanAround) — never outside it, whatever was saved.
  bool ramadanOn(DateTime now) =>
      _on(ramadanUntil, now) && ramadanAround(now) != null;

  /// Where the plan is built for today: travelling counts as home, with the
  /// kit the player has on the trip.
  String placeOn(DateTime now) => travelOn(now) ? 'home' : trainingPlace;
  List<String> kitOn(DateTime now) => travelOn(now) ? travelKit : homeEquipment;

  /// Session length for the plan today: Ramadan caps it at 45 minutes.
  int sessionMinutesOn(DateTime now) {
    if (!ramadanOn(now)) return sessionMinutes;
    return sessionMinutes == 0 ? 45 : min(sessionMinutes, 45);
  }

  /// Short sleep, the input to [TrainingProfile.lowRecovery].
  bool get sleepsShort => sleepBucket == 0;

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
    this.sessionMinutes = 0,
    this.focusMuscles = const [],
    this.blockStart,
    this.yearsTraining = -1,
    this.sleepBucket = -1,
    this.trainingPlace = 'gym',
    this.homeEquipment = const [],
    this.availableDays = const [],
    this.preferredExercises = const [],
    this.profileDone = false,
    this.trainingGoal = '',
    this.volumeStep = 0,
    this.cycleSwapOut = const [],
    this.cycleSwapBlock = -1,
    this.levelUpDismissedAt,
    this.levelUpDismissedFor = '',
    this.levelDownDismissedAt,
    this.levelBefore = '',
    this.levelDownBlock = -1,
    this.sickUntil,
    this.comebackFrom,
    this.comebackReason = '',
    this.comebackTired = false,
    this.comebackPain = false,
    this.comebackRegion = '',
    this.comebackAnsweredAt,
    this.lastReadiness = const {},
    this.busyWeekDays = 0,
    this.backupWeek = const {},
    this.travelUntil,
    this.travelKit = const [],
    this.ramadanUntil,
    this.ramadanPrevReminder = '',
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
    int? sessionMinutes,
    List<String>? focusMuscles,
    DateTime? blockStart,
    int? yearsTraining,
    int? sleepBucket,
    String? trainingPlace,
    List<String>? homeEquipment,
    List<String>? availableDays,
    List<String>? preferredExercises,
    bool? profileDone,
    String? trainingGoal,
    int? volumeStep,
    List<String>? cycleSwapOut,
    int? cycleSwapBlock,
    DateTime? levelUpDismissedAt,
    String? levelUpDismissedFor,
    DateTime? levelDownDismissedAt,
    String? levelBefore,
    int? levelDownBlock,
    DateTime? sickUntil,
    bool clearSick = false,
    DateTime? comebackFrom,
    String? comebackReason,
    bool? comebackTired,
    bool? comebackPain,
    String? comebackRegion,
    DateTime? comebackAnsweredAt,
    Map<String, dynamic>? lastReadiness,
    int? busyWeekDays,
    Map<String, dynamic>? backupWeek,
    DateTime? travelUntil,
    bool clearTravel = false,
    List<String>? travelKit,
    DateTime? ramadanUntil,
    bool clearRamadan = false,
    String? ramadanPrevReminder,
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
      sessionMinutes: sessionMinutes ?? this.sessionMinutes,
      focusMuscles: focusMuscles ?? this.focusMuscles,
      blockStart: blockStart ?? this.blockStart,
      yearsTraining: yearsTraining ?? this.yearsTraining,
      sleepBucket: sleepBucket ?? this.sleepBucket,
      trainingPlace: trainingPlace ?? this.trainingPlace,
      homeEquipment: homeEquipment ?? this.homeEquipment,
      availableDays: availableDays ?? this.availableDays,
      preferredExercises: preferredExercises ?? this.preferredExercises,
      profileDone: profileDone ?? this.profileDone,
      trainingGoal: trainingGoal ?? this.trainingGoal,
      volumeStep: volumeStep ?? this.volumeStep,
      cycleSwapOut: cycleSwapOut ?? this.cycleSwapOut,
      cycleSwapBlock: cycleSwapBlock ?? this.cycleSwapBlock,
      levelUpDismissedAt: levelUpDismissedAt ?? this.levelUpDismissedAt,
      levelUpDismissedFor: levelUpDismissedFor ?? this.levelUpDismissedFor,
      levelDownDismissedAt: levelDownDismissedAt ?? this.levelDownDismissedAt,
      levelBefore: levelBefore ?? this.levelBefore,
      levelDownBlock: levelDownBlock ?? this.levelDownBlock,
      sickUntil: clearSick ? null : (sickUntil ?? this.sickUntil),
      comebackFrom: comebackFrom ?? this.comebackFrom,
      comebackReason: comebackReason ?? this.comebackReason,
      comebackTired: comebackTired ?? this.comebackTired,
      comebackPain: comebackPain ?? this.comebackPain,
      comebackRegion: comebackRegion ?? this.comebackRegion,
      comebackAnsweredAt: comebackAnsweredAt ?? this.comebackAnsweredAt,
      lastReadiness: lastReadiness ?? this.lastReadiness,
      busyWeekDays: busyWeekDays ?? this.busyWeekDays,
      backupWeek: backupWeek ?? this.backupWeek,
      travelUntil: clearTravel ? null : (travelUntil ?? this.travelUntil),
      travelKit: travelKit ?? this.travelKit,
      ramadanUntil: clearRamadan ? null : (ramadanUntil ?? this.ramadanUntil),
      ramadanPrevReminder: ramadanPrevReminder ?? this.ramadanPrevReminder,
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
      'sessionMinutes': sessionMinutes,
      'focusMuscles': focusMuscles,
      'blockStart': blockStart?.toIso8601String(),
      'yearsTraining': yearsTraining,
      'sleepBucket': sleepBucket,
      'trainingPlace': trainingPlace,
      'homeEquipment': homeEquipment,
      'availableDays': availableDays,
      'preferredExercises': preferredExercises,
      'profileDone': profileDone,
      'trainingGoal': trainingGoal,
      'volumeStep': volumeStep,
      'cycleSwapOut': cycleSwapOut,
      'cycleSwapBlock': cycleSwapBlock,
      'levelUpDismissedAt': levelUpDismissedAt?.toIso8601String(),
      'levelUpDismissedFor': levelUpDismissedFor,
      'levelDownDismissedAt': levelDownDismissedAt?.toIso8601String(),
      'levelBefore': levelBefore,
      'levelDownBlock': levelDownBlock,
      'sickUntil': sickUntil?.toIso8601String(),
      'comebackFrom': comebackFrom?.toIso8601String(),
      'comebackReason': comebackReason,
      'comebackTired': comebackTired,
      'comebackPain': comebackPain,
      'comebackRegion': comebackRegion,
      'comebackAnsweredAt': comebackAnsweredAt?.toIso8601String(),
      'lastReadiness': lastReadiness,
      'busyWeekDays': busyWeekDays,
      'backupWeek': backupWeek,
      'travelUntil': travelUntil?.toIso8601String(),
      'travelKit': travelKit,
      'ramadanUntil': ramadanUntil?.toIso8601String(),
      'ramadanPrevReminder': ramadanPrevReminder,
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
      sessionMinutes: (json['sessionMinutes'] as num?)?.toInt() ?? 0,
      focusMuscles: (json['focusMuscles'] as List<dynamic>?)
              ?.whereType<String>()
              .toList() ??
          const [],
      blockStart: json['blockStart'] is String
          ? DateTime.tryParse(json['blockStart'] as String)
          : null,
      yearsTraining: (json['yearsTraining'] as num?)?.toInt() ?? -1,
      sleepBucket: (json['sleepBucket'] as num?)?.toInt() ?? -1,
      trainingPlace: json['trainingPlace'] == 'home' ? 'home' : 'gym',
      homeEquipment: _strings(json['homeEquipment']),
      availableDays: _strings(json['availableDays']),
      preferredExercises: _strings(json['preferredExercises']),
      profileDone: json['profileDone'] == true,
      trainingGoal: const {
        'muscle_gain', 'fat_loss', 'recomp', 'strength', 'power',
      }.contains(json['trainingGoal'])
          ? json['trainingGoal'] as String
          : '',
      volumeStep: ((json['volumeStep'] as num?)?.toInt() ?? 0).clamp(-1, 1),
      cycleSwapOut: _strings(json['cycleSwapOut']),
      cycleSwapBlock: (json['cycleSwapBlock'] as num?)?.toInt() ?? -1,
      levelUpDismissedAt: _date(json['levelUpDismissedAt']),
      levelUpDismissedFor: json['levelUpDismissedFor'] is String
          ? json['levelUpDismissedFor'] as String
          : '',
      levelDownDismissedAt: _date(json['levelDownDismissedAt']),
      levelBefore:
          json['levelBefore'] is String ? json['levelBefore'] as String : '',
      levelDownBlock: (json['levelDownBlock'] as num?)?.toInt() ?? -1,
      sickUntil: _date(json['sickUntil']),
      comebackFrom: _date(json['comebackFrom']),
      comebackReason: json['comebackReason'] is String
          ? json['comebackReason'] as String
          : '',
      comebackTired: json['comebackTired'] == true,
      comebackPain: json['comebackPain'] == true,
      comebackRegion: json['comebackRegion'] is String
          ? json['comebackRegion'] as String
          : '',
      comebackAnsweredAt: _date(json['comebackAnsweredAt']),
      lastReadiness: json['lastReadiness'] is Map
          ? Map<String, dynamic>.from(json['lastReadiness'] as Map)
          : const {},
      busyWeekDays: (json['busyWeekDays'] as num?)?.toInt() ?? 0,
      backupWeek: json['backupWeek'] is Map
          ? Map<String, dynamic>.from(json['backupWeek'] as Map)
          : const {},
      travelUntil: _date(json['travelUntil']),
      travelKit: _strings(json['travelKit']),
      ramadanUntil: _date(json['ramadanUntil']),
      ramadanPrevReminder: json['ramadanPrevReminder'] is String
          ? json['ramadanPrevReminder'] as String
          : '',
    );
  }

  static DateTime? _date(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  static List<String> _strings(Object? v) =>
      v is List ? v.whereType<String>().toList() : const <String>[];
}

const _kWeekOrder = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

/// [count] training days out of [available], spread as evenly as the week
/// allows so a rest day falls between sessions where it can (3 of a free
/// week → MON WED FRI, not MON TUE WED). Fewer available than [count] → all
/// of them. Empty [available] = every day.
List<String> spreadTrainingDays(List<String> available, int count) {
  final pool = (available.isEmpty ? _kWeekOrder : available)
      .where(_kWeekOrder.contains)
      .toSet()
      .toList()
    ..sort((a, b) => _kWeekOrder.indexOf(a).compareTo(_kWeekOrder.indexOf(b)));
  if (count <= 0) return const [];
  if (pool.length <= count) return pool;
  // Every way to pick [count] of the free days (35 at most): keep the one
  // whose two closest sessions are furthest apart — around the week, so
  // SUN → MON counts — then the one with the fewest back-to-back days.
  // (SAT MON WED THU free, 3 sessions → MON WED SAT, not MON WED THU.)
  List<String>? best;
  var bestGap = -1;
  var bestAdjacent = 1 << 30;
  void walk(int from, List<String> picked) {
    if (picked.length == count) {
      final idx = [for (final d in picked) _kWeekOrder.indexOf(d)];
      var minGap = 7;
      var adjacent = 0;
      for (int i = 0; i < idx.length; i++) {
        final next = i + 1 < idx.length ? idx[i + 1] : idx[0] + 7;
        final gap = next - idx[i];
        if (gap < minGap) minGap = gap;
        if (gap == 1) adjacent++;
      }
      if (minGap > bestGap || (minGap == bestGap && adjacent < bestAdjacent)) {
        best = picked;
        bestGap = minGap;
        bestAdjacent = adjacent;
      }
      return;
    }
    for (int i = from; i <= pool.length - (count - picked.length); i++) {
      walk(i + 1, [...picked, pool[i]]);
    }
  }

  walk(0, const []);
  return best ?? pool.take(count).toList();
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
        var setupData = SplitSetupData.fromJson(data);
        // Keep a block start this session already settled on while the
        // write that stores it is still on its way back.
        if (setupData.blockStart == null) {
          setupData =
              setupData.copyWith(blockStart: state.value?.blockStart);
        }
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
      var setupData = SplitSetupData.fromJson(data);
      if (setupData.planStartDate == null) {
        setupData = setupData.copyWith(planStartDate: DateTime.now());
      }
      // Set up before training blocks existed: their first block starts
      // now, not back at the old plan start (which could put them straight
      // into a lighter week).
      if (setupData.blockStart == null) {
        setupData = setupData.copyWith(blockStart: DateTime.now());
        unawaited(_saveData(setupData));
      }
      return setupData;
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
    // Spread over the days the player is free (any day when not answered),
    // instead of the first [days] weekdays in a row.
    final newTrainingDays = spreadTrainingDays(current.availableDays, days);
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
    unawaited(_saveData(data));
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

  // ── Over the months (training_conditions.dart) ──────────────────────────

  void _commit(SplitSetupData data) {
    state = AsyncData(data);
    _saveData(data);
  }

  /// [data] with a new block starting today (week 1). The numbering carries
  /// on — the block after the one today falls in — so cycle reviews and
  /// swaps keep their order. Already week 1: unchanged.
  static SplitSetupData _newBlockToday(SplitSetupData data, DateTime now) {
    final pos = WorkoutPlanEngine.blockOf(data.blockAnchor, now);
    if (pos.week == 0) return data;
    final today = DateTime(now.year, now.month, now.day);
    return data.copyWith(
      blockStart: today.subtract(Duration(
          days: (pos.block + 1) * WorkoutPlanEngine.blockWeeks * 7)),
    );
  }

  /// Back after a break: the way back starts a block of its own, so it
  /// never lands mid-block or on a lighter week.
  void startNewBlockToday() {
    final current = state.value;
    if (current == null || current.experienceLevel.isEmpty) return;
    final data = _newBlockToday(current, DateTime.now());
    if (!identical(data, current)) _commit(data);
  }

  /// Moves up to [next] (the offer on the plan card): a new block starts.
  void levelUp(String next) {
    final current = state.value;
    if (current == null) return;
    _commit(_newBlockToday(
      current.copyWith(
        experienceLevel: next,
        levelUpDismissedFor: '',
        levelBefore: '',
        levelDownBlock: -1,
      ),
      DateTime.now(),
    ));
  }

  /// "Not now" to the level-up: asked again kLevelOfferAgainDays later.
  void dismissLevelUp(String level) {
    final current = state.value;
    if (current == null) return;
    _commit(current.copyWith(
      levelUpDismissedAt: DateTime.now(),
      levelUpDismissedFor: level,
    ));
  }

  /// One level lower for a while (after a long break, or when the plan is
  /// too much): a new block at the lower level; the offer to go back comes
  /// once that block is over.
  void stepDownLevel() {
    final current = state.value;
    if (current == null) return;
    final level = WorkoutPlanEngine.normalizeLevel(current.experienceLevel);
    if (level == 'beginner') return;
    final now = DateTime.now();
    final data = _newBlockToday(
      current.copyWith(
        experienceLevel: level == 'advanced' ? 'intermediate' : 'beginner',
        levelBefore:
            current.levelBefore.isNotEmpty ? current.levelBefore : level,
      ),
      now,
    );
    _commit(data.copyWith(
      levelDownBlock: WorkoutPlanEngine.blockOf(data.blockAnchor, now).block,
    ));
  }

  /// "No, I'll keep my level": asked again kLevelOfferAgainDays later.
  void dismissLevelDown() {
    final current = state.value;
    if (current == null) return;
    _commit(current.copyWith(levelDownDismissedAt: DateTime.now()));
  }

  /// Back to the level before stepping down: a new block starts.
  void restoreLevel() {
    final current = state.value;
    if (current == null || current.levelBefore.isEmpty) return;
    _commit(_newBlockToday(
      current.copyWith(
        experienceLevel: current.levelBefore,
        levelBefore: '',
        levelDownBlock: -1,
      ),
      DateTime.now(),
    ));
  }

  /// "Later" to going back up: asked again after the next block.
  void postponeRestore() {
    final current = state.value;
    if (current == null || current.levelBefore.isEmpty) return;
    _commit(current.copyWith(
      levelDownBlock:
          WorkoutPlanEngine.blockOf(current.blockAnchor, DateTime.now()).block,
    ));
  }

  /// Sick until [until] (inclusive): no training; the week after it comes
  /// back lighter (comebackOf).
  void setSick(DateTime until) {
    final current = state.value;
    if (current == null) return;
    _commit(current.copyWith(sickUntil: until));
  }

  /// «راجع بعد انقطاع» answered for the break that began after [from] (the
  /// last session day before it). Sick → the sick days are marked as ended
  /// yesterday (already over, so the server sends no "sick" notice). The
  /// coach is told by the card when something hurts (training_check_cards).
  void answerComeback({
    required DateTime from,
    required String reason,
    required bool tired,
    required bool pain,
    String region = '',
  }) {
    final current = state.value;
    if (current == null) return;
    final now = DateTime.now();
    final yesterday =
        DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
    _commit(current.copyWith(
      comebackFrom: DateTime(from.year, from.month, from.day),
      comebackReason: reason,
      comebackTired: tired,
      comebackPain: pain,
      comebackRegion: pain ? region : '',
      comebackAnsweredAt: now,
      sickUntil: reason == 'sick' ? yesterday : null,
    ));
  }

  /// The readiness check just answered (readiness_check.dart).
  void saveReadiness(Map<String, dynamic> answers) {
    final current = state.value;
    if (current == null) return;
    _commit(current.copyWith(lastReadiness: {
      ...answers,
      'at': DateTime.now().toIso8601String(),
    }));
  }

  /// «الجدول الاحتياطي»: the fewest days of a busy week.
  void setBusyWeekDays(int days) {
    final current = state.value;
    if (current == null) return;
    _commit(current.copyWith(busyWeekDays: days));
  }

  /// The backup week taken ({} = back to the usual plan).
  void setBackupWeek(Map<String, dynamic> week) {
    final current = state.value;
    if (current == null) return;
    _commit(current.copyWith(backupWeek: week));
  }

  /// "I'm better": the sick days end yesterday, so the lighter week starts
  /// today.
  void endSick() {
    final current = state.value;
    if (current == null || current.sickUntil == null) return;
    final now = DateTime.now();
    _commit(current.copyWith(
      sickUntil: DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 1)),
    ));
  }

  /// Travelling until [until] with [kit] (home equipment keys; none =
  /// bodyweight): the plan uses what is at hand.
  void setTravel(DateTime until, List<String> kit) {
    final current = state.value;
    if (current == null) return;
    _commit(current.copyWith(travelUntil: until, travelKit: kit));
  }

  void endTravel() {
    final current = state.value;
    if (current == null) return;
    _commit(current.copyWith(clearTravel: true, travelKit: const []));
  }

  /// Ramadan until [until]: shorter, lighter sessions
  /// (SplitSetupData.sessionMinutesOn, TrainingProfile.lowRecovery) and,
  /// with [reminder], the workout reminder moved after iftar — the old time
  /// is kept and put back when Ramadan ends.
  Future<void> setRamadan(DateTime until, {TimeOfDay? reminder}) async {
    final current = state.value;
    if (current == null) return;
    final prev = current.ramadanPrevReminder.isNotEmpty
        ? current.ramadanPrevReminder
        : (current.reminderHour == null || current.reminderMinute == null)
            ? 'none'
            : '${current.reminderHour}:${current.reminderMinute}';
    _commit(current.copyWith(
      ramadanUntil: until,
      ramadanPrevReminder: reminder == null ? current.ramadanPrevReminder : prev,
    ));
    if (reminder != null) {
      await setReminderTime(
        reminder,
        title: L.t('Workout time!', 'وقت التمرين!'),
        body: L.t('Your Ramadan session — light and short. Drink water first.',
            'حصة رمضان — خفيفة وقصيرة. اشرب مي قبلها.'),
      );
    }
  }

  /// Ramadan over (by hand, or its day has passed): normal sessions, and
  /// the reminder back where it was.
  Future<void> endRamadan() async {
    final current = state.value;
    if (current == null) return;
    final prev = current.ramadanPrevReminder;
    _commit(current.copyWith(clearRamadan: true, ramadanPrevReminder: ''));
    if (prev.isEmpty) return;
    final parts = prev.split(':');
    final h = parts.length == 2 ? int.tryParse(parts[0]) : null;
    final m = parts.length == 2 ? int.tryParse(parts[1]) : null;
    await setReminderTime(
      h == null || m == null ? null : TimeOfDay(hour: h, minute: m),
      title: L.t('Workout time!', 'وقت التمرين!'),
      body: L.t("It's time for today's training session — let's go!",
          'حان وقت تمرين اليوم — يلا!'),
    );
  }

  /// Puts away what has run out: Ramadan past its day gives the reminder
  /// back. Called when the workout home opens.
  Future<void> settleExpired() async {
    final current = state.value;
    if (current == null) return;
    final until = current.ramadanUntil;
    if (until != null && !current.ramadanOn(DateTime.now())) {
      await endRamadan();
    }
  }

  /// Session length in minutes (0 = no limit).
  void setSessionMinutes(int minutes) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final data = current.copyWith(sessionMinutes: minutes);
    state = AsyncData(data);
    _saveData(data);
  }

  /// Focus muscles: tap to add / remove; at most two (adding a third drops
  /// the oldest).
  void toggleFocusMuscle(String muscle) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final list = [...current.focusMuscles];
    if (!list.remove(muscle)) {
      list.add(muscle);
      if (list.length > 2) list.removeAt(0);
    }
    final data = current.copyWith(focusMuscles: list);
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
      // A day the player said they're not free on can't be a training day.
      if (current.availableDays.isNotEmpty &&
          !current.availableDays.contains(day)) {
        return;
      }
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

  /// Saves the training-profile answers in one go (the profile step or
  /// sheet). Available days narrow the training days: kept where they fit,
  /// re-spread when they no longer do.
  void saveTrainingProfile({
    required int yearsTraining,
    required int sleepBucket,
    required String trainingPlace,
    required List<String> homeEquipment,
    required List<String> availableDays,
    required List<String> preferredExercises,
    String? trainingGoal,
  }) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    var training = current.trainingDays;
    var perWeek = current.daysPerWeek;
    var split = current.splitType;
    if (availableDays.isNotEmpty) {
      if (perWeek > availableDays.length) {
        // Fewer free days than sessions: the count comes down, and the split
        // is picked again for it (as when the count is changed by hand).
        perWeek = availableDays.length;
        split = '';
      }
      final fits = training.every(availableDays.contains) &&
          training.length == perWeek;
      if (!fits) training = spreadTrainingDays(availableDays, perWeek);
    }
    final data = current.copyWith(
      yearsTraining: yearsTraining,
      sleepBucket: sleepBucket,
      trainingPlace: trainingPlace == 'home' ? 'home' : 'gym',
      homeEquipment: homeEquipment,
      availableDays: availableDays,
      preferredExercises: preferredExercises,
      daysPerWeek: perWeek,
      trainingDays: training,
      splitType: split,
      trainingGoal: trainingGoal,
      profileDone:
          yearsTraining >= 0 && sleepBucket >= 0 && availableDays.isNotEmpty,
    );
    state = AsyncData(data);
    _saveData(data);
    _rescheduleWorkoutAlarms(data);
  }

  /// What the cycle review decided for the coming block(s): the volume
  /// step, the exercises to swap out for [swapBlock], and — if the player
  /// changed it — the training goal.
  void applyCycleReview({
    required int volumeStep,
    required List<String> swapOut,
    required int swapBlock,
    String? trainingGoal,
  }) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    final data = current.copyWith(
      volumeStep: volumeStep.clamp(-1, 1),
      cycleSwapOut: swapOut,
      cycleSwapBlock: swapOut.isEmpty ? -1 : swapBlock,
      trainingGoal: trainingGoal,
    );
    state = AsyncData(data);
    _saveData(data);
  }

  void setPlanStartDate(DateTime date) {
    final current =
        state.value ?? SplitSetupData(planStartDate: DateTime.now());
    // A new plan is a new training block.
    final data = current.copyWith(planStartDate: date, blockStart: date);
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
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
  final metrics = ref.watch(bodyMetricsProvider).asData?.value;
  final records = ref.watch(exerciseHistoryProvider).asData?.value ?? const {};
  final history = {
    for (final e in records.entries) e.key: e.value.weight,
  };
  final last = {
    for (final e in records.entries)
      e.key: (
        weight: e.value.lastWeight,
        reached: e.value.lastReachedTarget,
        reps: e.value.lastReps,
      ),
  };
  final variant = ref.watch(splitSetupDataProvider).value?.planVariant ?? 0;
  // Golden-ratio mixing keeps consecutive variants well spread out.
  final seed = uid.hashCode ^ (variant * 0x9E3779B9);
  // What the player took out of their plan, and sore areas being rested.
  final prefs =
      ref.watch(exercisePrefsProvider).asData?.value ?? ExercisePrefs.empty;
  final now = DateTime.now();
  // …plus what enough members said isn't at this gym.
  final excluded = {
    ...prefs.excludedNames,
    ...ref.watch(gymHiddenExerciseNamesProvider),
  };
  // A current injury from the health check: its movements stay out for as
  // long as the answer is "yes" (the pain button rests an area for two
  // weeks; an injury is until the player says it has healed).
  final health = ref.watch(healthScreenProvider).asData?.value;
  final injury = injuryPlanOf(health);
  final returning = returningPlanOf(health);
  final avoidPatterns = {...prefs.avoidPatterns(now), ...injury.patterns};
  final avoidTokens = {...prefs.avoidTokens(now), ...injury.tokens};
  final setup = ref.watch(splitSetupDataProvider).value;
  final base = metrics != null
      ? TrainingProfile.fromMetrics(metrics,
          seed: seed,
          history: history,
          excluded: excluded,
          avoidPatterns: avoidPatterns,
          avoidTokens: avoidTokens,
          last: last)
      : TrainingProfile(
          seed: seed,
          history: history,
          excluded: excluded,
          avoidPatterns: avoidPatterns,
          avoidTokens: avoidTokens,
          last: last);
  final comeback = ref.watch(comebackProvider);
  return base.withTraining(
    // Travelling: what is at hand on the trip, like home.
    place: setup?.placeOn(now) ?? 'gym',
    homeEquipment: {...?setup?.kitOn(now)},
    preferred: {
      for (final n in setup?.preferredExercises ?? const <String>[])
        n.toLowerCase(),
    },
    // Short sleep, a hard week in the latest weekly review, or Ramadan.
    lowRecovery: (setup?.sleepsShort ?? false) ||
        ref.watch(recentFatigueProvider) ||
        (setup?.ramadanOn(now) ?? false),
    goal: (setup?.trainingGoal ?? '').isEmpty ? null : setup!.trainingGoal,
    volumeStep: setup?.volumeStep ?? 0,
    extraExcluded: cycleSwapsNow(setup),
  )
      .withMeta(ref.watch(reviewedExerciseMetaProvider).value ?? const {})
      // «أجهزة النادي»: what the gym said it doesn't have.
      .withGym(ref.watch(gymAbsentEquipmentProvider).asData?.value ?? const {})
      .withInjury(
        cautionMuscles: injury.cautionMuscles,
        rehabNames: injury.rehabNames,
        returnPatterns: returning.patterns,
        returnTokens: returning.tokens,
      )
      .withComeback(comeback == null
          ? null
          : (
              factor: comeback.factor,
              setDrop: comeback.setDrop,
              rirPlus: comeback.rirPlus,
            ));
});

/// The signed-in player coming back after a break or after being sick
/// (training_conditions.dart), or null.
final comebackProvider = Provider<Comeback?>((ref) {
  final setup = ref.watch(splitSetupDataProvider).value;
  return comebackOf(
    sessionTimes(ref.watch(workoutHistoryProvider)),
    DateTime.now(),
    sickUntil: setup?.sickUntil,
    answeredFrom: setup?.comebackFrom,
    tired: setup?.comebackTired ?? false,
  );
});

/// The exercises the cycle review swapped out, while their block runs.
Set<String> cycleSwapsNow(SplitSetupData? setup) {
  if (setup == null || setup.cycleSwapOut.isEmpty) return const {};
  final block =
      WorkoutPlanEngine.blockOf(setup.blockAnchor, DateTime.now()).block;
  if (block != setup.cycleSwapBlock) return const {};
  return {for (final n in setup.cycleSwapOut) n.toLowerCase()};
}

/// The AI-built plan, tied to the exact answers that produced it, and the
/// split it is on (for «الذكاء يختار لك», the one the AI picked).
///
/// Saved in appData/ai_workout_plan, so it is still the player's plan after
/// the app is closed: it used to live in memory only, and the next launch
/// quietly showed the rule engine's plan instead. When the answers change the
/// signature no longer matches; the plan then shows the rule engine's
/// (which already follows the new answers) until [aiPlanKeeperProvider] has
/// the AI rebuild it.
class AiWorkoutPlan {
  final String signature;
  final WorkoutPlanResult result;
  final String split;
  const AiWorkoutPlan(this.signature, this.result, {this.split = ''});

  Map<String, dynamic> toFirestore() => {
        'signature': signature,
        'split': split,
        'days': [
          for (final d in result.days)
            {
              'dayName': d.dayName,
              'date': d.date,
              'fullDate': d.fullDate,
              'title': d.title,
              'categories': d.categories,
              'assignedRoutineId': d.assignedRoutineId,
              'assignedRoutineName': d.assignedRoutineName,
              'isRest': d.isRest,
            },
        ],
        'routines': {
          for (final e in result.routines.entries) e.key: e.value.toJson(),
        },
        'updatedAt': FieldValue.serverTimestamp(),
      };

  /// Null for a missing or unreadable document: the rule engine's plan
  /// shows, as it would without an AI plan.
  static AiWorkoutPlan? fromFirestore(Map<String, dynamic>? d) {
    if (d == null || d['signature'] is! String) return null;
    try {
      return AiWorkoutPlan(
        d['signature'] as String,
        WorkoutPlanResult(
          days: [
            for (final x in d['days'] as List)
              _dayOf(Map<String, dynamic>.from(x as Map)),
          ],
          routines: {
            for (final e in (d['routines'] as Map).entries)
              '${e.key}': RoutineModel.fromJson(
                  Map<String, dynamic>.from(e.value as Map)),
          },
        ),
        split: d['split'] as String? ?? '',
      );
    } catch (e) {
      debugPrint('Unreadable AI workout plan: $e');
      return null;
    }
  }

  static WorkoutDay _dayOf(Map<String, dynamic> x) => WorkoutDay(
        dayName: x['dayName'] as String,
        date: x['date'] as String,
        fullDate: x['fullDate'] as String?,
        title: x['title'] as String,
        categories: [for (final c in x['categories'] as List) '$c'],
        assignedRoutineId: x['assignedRoutineId'] as String?,
        assignedRoutineName: x['assignedRoutineName'] as String?,
        isRest: x['isRest'] as bool? ?? false,
      );
}

/// Everything the AI plan was built from that the player chose: the setup
/// answers, the goal, where they train and with what, the exercises they
/// like, their injury, and the 5-week block (the rule engine rotates
/// exercises every block; the AI rebuilds instead). Not their weight or
/// their logged sets — those change every week and the plan's loads already
/// follow them.
String _planSignature(
  SplitSetupData d,
  TrainingProfile profile,
  List<String> injuries,
) {
  final now = DateTime.now();
  List<String> sorted(Iterable<String> x) => x.toList()..sort();
  return [
    d.experienceLevel,
    d.daysPerWeek,
    d.splitType,
    sorted(d.trainingDays).join(','),
    d.planVariant,
    d.sessionMinutesOn(now),
    d.focusMuscles.join(','),
    profile.normalizedGoal,
    d.placeOn(now),
    sorted(d.kitOn(now)).join(','),
    sorted(d.preferredExercises.map((n) => n.toLowerCase())).join(','),
    sorted(injuries).join(','),
    d.sleepBucket,
    d.yearsTraining,
    WorkoutPlanEngine.blockOf(d.blockAnchor, now).block,
    sorted(cycleSwapsNow(d)).join(','),
  ].join('|');
}

/// The player's injury, as the plan prompt names it.
List<String> _injuries(AsyncValue<HealthScreen> health) => [
      for (final id in health.asData?.value.knownInjuryAreas ?? const <String>[])
        injuryLabel(id, ar: false),
    ];

/// The signature of the player's answers right now ([_planSignature]).
final aiPlanSignatureProvider = Provider<String>((ref) {
  final setup = ref.watch(splitSetupDataProvider).value ??
      SplitSetupData(planStartDate: DateTime.now());
  return _planSignature(setup, ref.watch(trainingProfileProvider),
      _injuries(ref.watch(healthScreenProvider)));
});

/// The saved AI plan (null = none: the rule engine's plan).
final aiWorkoutPlanProvider = StreamProvider<AiWorkoutPlan?>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(null);
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('appData')
      .doc('ai_workout_plan')
      .snapshots()
      .map((doc) => AiWorkoutPlan.fromFirestore(doc.data()));
});

/// True while the AI is building a plan (drives the button's loader).
final aiPlanGeneratingProvider = StateProvider<bool>((ref) => false);

/// Builds the plan with the AI for the CURRENT answers and saves it.
///
/// A provider rather than a function on the screen's ref: a build takes up to
/// a minute, and the setup screen is gone as soon as the player taps finish —
/// the build must still land.
final aiPlanBuilderProvider = Provider<AiPlanBuilder>(AiPlanBuilder.new);

class AiPlanBuilder {
  AiPlanBuilder(this._ref);
  final Ref _ref;

  /// Signatures the AI already failed on this session: not retried on their
  /// own (the player can still press rebuild).
  final Set<String> failed = {};

  /// Safe: never throws. Returns whether the AI actually built the plan; when
  /// it fell back to the rule engine nothing is saved — the screen already
  /// shows the rule engine's plan — so nothing claims "AI-built" for a plan
  /// the AI never touched.
  Future<bool> build() async {
    final ref = _ref;
    if (ref.read(aiPlanGeneratingProvider)) return false;
    final setup = ref.read(splitSetupDataProvider).value ??
        SplitSetupData(planStartDate: DateTime.now());
    final catalog = ref.read(firebaseExerciseCatalogProvider).value ?? {};
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (catalog.isEmpty || uid == null) return false;
    final profile = ref.read(trainingProfileProvider);
    final injuries = _injuries(ref.read(healthScreenProvider));
    final signature = _planSignature(setup, profile, injuries);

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
        sessionMinutes: setup.sessionMinutesOn(DateTime.now()),
        focusMuscles: setup.focusMuscles,
        yearsTraining: setup.yearsTraining,
        sleepBucket: setup.sleepBucket,
        injuries: injuries,
      );
      if (!result.ai) {
        failed.add(signature);
        return false;
      }
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('appData')
          .doc('ai_workout_plan')
          .set(AiWorkoutPlan(signature, result.plan, split: result.split)
              .toFirestore());
      return true;
    } catch (e) {
      debugPrint('AI plan build failed: $e');
      failed.add(signature);
      return false;
    } finally {
      ref.read(aiPlanGeneratingProvider.notifier).state = false;
    }
  }
}

/// [AiPlanBuilder.build] from a screen.
Future<bool> generateAiWorkoutPlan(WidgetRef ref) =>
    ref.read(aiPlanBuilderProvider).build();

/// Keeps an AI-built plan in step with the player's answers: when they
/// change anything the plan was built from (goal, days, liked exercises, an
/// injury…), the AI builds it again. Only for a player whose plan the AI
/// built and who is on their own plan, set up; a player on the rule engine's
/// plan keeps it until they redo «جهّز خطتك». Kept alive by the player's
/// dashboard.
final aiPlanKeeperProvider = Provider<void>((ref) {
  void check() {
    final saved = ref.read(aiWorkoutPlanProvider).asData?.value;
    final signature = ref.read(aiPlanSignatureProvider);
    final builder = ref.read(aiPlanBuilderProvider);
    final setup = ref.read(splitSetupDataProvider).value;
    final ownPlan = (ref.read(splitSetupStatusProvider).value ?? false) &&
        !(ref.read(planSourceProvider).asData?.value.isCoach ?? false);
    if (saved == null ||
        saved.signature == signature ||
        !ownPlan ||
        setup == null ||
        setup.splitType == 'custom' ||
        builder.failed.contains(signature)) {
      return;
    }
    // After this frame: a build changes providers, which mustn't happen
    // while they are being read.
    unawaited(Future.microtask(builder.build));
  }

  ref.listen(aiPlanSignatureProvider, (_, _) => check());
  ref.listen(aiWorkoutPlanProvider, (_, _) => check());
  ref.listen(splitSetupStatusProvider, (_, _) => check());
  check();
});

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
  final profile = ref.watch(trainingProfileProvider);
  final ai = ref.watch(aiWorkoutPlanProvider).asData?.value;
  if (ai != null && ai.signature == ref.watch(aiPlanSignatureProvider)) {
    return ai.result;
  }

  return WorkoutPlanEngine.generate(
    experienceLevel: setupData.experienceLevel,
    daysPerWeek: setupData.daysPerWeek,
    splitType: setupData.splitType,
    trainingDays: setupData.trainingDays,
    exerciseCatalog: catalog,
    startDate: setupData.planStartDate ?? DateTime.now(),
    customDayMuscles: setupData.customDayMuscles,
    profile: profile,
    // Ramadan: shorter sessions.
    sessionMinutes: setupData.sessionMinutesOn(DateTime.now()),
    focusMuscles: setupData.focusMuscles,
    block: WorkoutPlanEngine.blockOf(setupData.blockAnchor, DateTime.now())
        .block,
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
  final profile = ref.watch(trainingProfileProvider);
  final out = overlayPlanRoutines(
    base: base,
    mods: mods,
    profile: profile,
    catalog: ref.watch(firebaseExerciseCatalogProvider).value ?? const {},
    level:
        ref.watch(splitSetupDataProvider).value?.experienceLevel ?? 'beginner',
  );
  // Every 5th week of a block is the lighter week: fewer sets everywhere,
  // the player's own edits included.
  final start = ref.watch(splitSetupDataProvider).value?.blockAnchor;
  return deloadIfLighterWeek(out, start);
});

/// [routines] as they are on a building week, or with fewer sets on every
/// exercise when [blockAnchor] puts today in the lighter week of a block.
Map<String, RoutineModel> deloadIfLighterWeek(
  Map<String, RoutineModel> routines,
  DateTime? blockAnchor,
) {
  if (!WorkoutPlanEngine.blockOf(blockAnchor, DateTime.now()).deload) {
    return routines;
  }
  return {
    for (final e in routines.entries)
      e.key: WorkoutPlanEngine.deloadRoutine(e.value),
  };
}

/// The generated routines with the player's saved edits on top, and any
/// exercise they took out of their plan swapped for the next-best one.
/// Shared by the player's app and the coach's view of that player, so both
/// show the same plan.
Map<String, RoutineModel> overlayPlanRoutines({
  required Map<String, RoutineModel> base,
  required Map<String, RoutineModel> mods,
  required TrainingProfile profile,
  required Map<String, List<ExerciseModel>> catalog,
  required String level,
}) {
  // A current injury: sessions near it open with a rehab exercise.
  Map<String, RoutineModel> rehab(Map<String, RoutineModel> r) =>
      WorkoutPlanEngine.withRehab(r, catalog: catalog, profile: profile);
  if (mods.isEmpty && !profile.hasExclusions) return rehab(base);
  final out = <String, RoutineModel>{...base};
  for (final id in base.keys) {
    final modified = mods[id];
    if (modified != null) out[id] = modified;
  }
  if (!profile.hasExclusions) return rehab(out);

  // The engine already leaves excluded exercises out of what it builds, but
  // not out of the player's own saved edits or a cached AI plan. Swap each
  // one there for the next-best exercise of the same muscle (or drop it when
  // there is none) — read-time only, nothing saved is rewritten.
  final used = <String>{
    for (final r in out.values)
      for (final e in r.exercises) e.name,
  };
  for (final id in out.keys.toList()) {
    var r = out[id]!;
    for (final name in [for (final e in r.exercises) e.name]) {
      if (profile.allowsName(name)) continue;
      final next = catalog.isEmpty
          ? null
          : WorkoutPlanEngine.replaceExercise(
              routine: r,
              exerciseName: name,
              catalog: catalog,
              experienceLevel: level,
              profile: profile,
              usedNames: used,
            );
      r = next ??
          r.copyWith(exercises: [
            for (final x in r.exercises)
              if (x.name != name) x,
          ]);
      for (final x in r.exercises) {
        used.add(x.name);
      }
    }
    out[id] = r;
  }
  return rehab(out);
}

/// Every routine a generated plan day might reference: the static asset catalog
/// plus the dynamically generated, level-aware routines. Resolve
/// `WorkoutDay.assignedRoutineId` against THIS (not `msRoutinesProvider`).
final resolvedRoutinesProvider = Provider<List<RoutineModel>>((ref) {
  final base = ref.watch(msRoutinesProvider).value ?? const <RoutineModel>[];
  final generated = ref.watch(generatedRoutinesProvider).values.toList();
  return [...base, ...generated];
});
