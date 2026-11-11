part of '../split_setup_provider.dart';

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
      final doc = await ref.read(trainingRepositoryProvider).getAppData(user.uid, 'split_setup')
          .timeout(const Duration(seconds: 5));
      return doc?['isComplete'] as bool? ?? false;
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
        await ref.read(trainingRepositoryProvider).mergeAppData(user.uid, 'split_setup', {
              'isComplete': true,
              'updatedAt': FieldValue.serverTimestamp(),
            }).timeout(const Duration(seconds: 5));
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
        await ref.read(trainingRepositoryProvider).mergeAppData(user.uid, 'split_setup', {
              'isComplete': false,
              'updatedAt': FieldValue.serverTimestamp(),
            }).timeout(const Duration(seconds: 5));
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
/// How many plan changes [SplitSetupData.planChanges] keeps.
const kPlanChangesKept = 20;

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

  /// The block whose lighter week the player chose to train through as
  /// usual («بكمّل عادي»); -1 = none.
  final int keepGoingBlock;

  /// The block extended for weeks that didn't count (block_progress.dart):
  /// which block, how many weeks so far, and the calendar week last looked
  /// at (never looked at twice). -1 / 0 / null = none.
  final int blockExtendedBlock;
  final int blockExtensions;
  final DateTime? blockCheckedWeek;

  /// The plan's change log, newest last (at most [kPlanChangesKept]):
  /// {v, at, notes} — each profile edit that changed the plan, what it
  /// changed (plan_explainer planChangeNotes) and when. [planVersion] is the
  /// newest v; every logged session carries the version it was trained on.
  /// The history itself is never touched by a change.
  final List<Map<String, dynamic>> planChanges;

  /// The plan's current version: 0 before any recorded change.
  int get planVersion => planChanges.isEmpty
      ? 0
      : ((planChanges.last['v'] as num?)?.toInt() ?? planChanges.length);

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
    this.keepGoingBlock = -1,
    this.blockExtendedBlock = -1,
    this.blockExtensions = 0,
    this.blockCheckedWeek,
    this.planChanges = const [],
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
    int? keepGoingBlock,
    int? blockExtendedBlock,
    int? blockExtensions,
    DateTime? blockCheckedWeek,
    List<Map<String, dynamic>>? planChanges,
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
      keepGoingBlock: keepGoingBlock ?? this.keepGoingBlock,
      blockExtendedBlock: blockExtendedBlock ?? this.blockExtendedBlock,
      blockExtensions: blockExtensions ?? this.blockExtensions,
      blockCheckedWeek: blockCheckedWeek ?? this.blockCheckedWeek,
      planChanges: planChanges ?? this.planChanges,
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
      'keepGoingBlock': keepGoingBlock,
      'blockExtendedBlock': blockExtendedBlock,
      'blockExtensions': blockExtensions,
      'blockCheckedWeek': ?blockCheckedWeek?.toIso8601String(),
      if (planChanges.isNotEmpty) 'planChanges': planChanges,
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
      keepGoingBlock: (json['keepGoingBlock'] as num?)?.toInt() ?? -1,
      blockExtendedBlock:
          (json['blockExtendedBlock'] as num?)?.toInt() ?? -1,
      blockExtensions: (json['blockExtensions'] as num?)?.toInt() ?? 0,
      blockCheckedWeek: json['blockCheckedWeek'] is String
          ? DateTime.tryParse(json['blockCheckedWeek'] as String)
          : null,
      planChanges: [
        if (json['planChanges'] is List)
          for (final c in json['planChanges'] as List)
            if (c is Map) Map<String, dynamic>.from(c),
      ],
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
