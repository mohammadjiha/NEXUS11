import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/constants/feature_flags.dart';
import '../../../core/services/reminder_defaults.dart';
import '../../auth/data/auth_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../../nutrition/services/alarm_service.dart';
import '../../profile/providers/body_metrics_provider.dart';
import '../data/training_repository.dart';
import '../models/injury_catalog.dart' show injuryLabel;
import '../models/routine_model.dart';
import '../services/block_progress.dart';
import '../services/gemini_workout_service.dart';
import '../services/progression_engine.dart';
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

part 'split_setup_provider/split_setup_status_notifier.dart';
part 'split_setup_provider/ai_workout_plan.dart';

class SplitSetupDataNotifier extends AsyncNotifier<SplitSetupData> {
  @override
  Future<SplitSetupData> build() async {
    final user = ref.watch(authStateProvider).asData?.value;
    if (user == null) return SplitSetupData(planStartDate: DateTime.now());

    final training = ref.read(trainingRepositoryProvider);

    // Stay live: a coach can edit this same doc from their side (Set/Edit
    // Plan), so we listen for remote changes instead of a one-time get() —
    // otherwise the player would need to restart the app to see updates.
    final sub = training.watchAppData(user.uid, 'split_setup').listen((snap) {
      final data = snap?['setupData'];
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

    final doc = await training.getAppData(user.uid, 'split_setup');
    final data = doc?['setupData'];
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
      await ref.read(trainingRepositoryProvider).mergeAppData(user.uid, 'split_setup', {
            'setupData': data.toJson(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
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

  /// «بكمّل عادي»: this block's lighter week is trained as a normal week
  /// (one more rep in reserve), or back to the lighter week with [on] false.
  /// Records a profile edit that changed the plan: a new plan version with
  /// what changed ([notes]) and when. Sessions logged from now on carry it.
  void recordPlanChange(List<String> notes) {
    final current = state.value;
    if (current == null || notes.isEmpty) return;
    final log = [
      ...current.planChanges,
      {
        'v': current.planVersion + 1,
        'at': DateTime.now().toIso8601String(),
        'notes': notes,
      },
    ];
    _commit(current.copyWith(
      planChanges: log.length > kPlanChangesKept
          ? log.sublist(log.length - kPlanChangesKept)
          : log,
    ));
  }

  /// Extensions so far of the block [data] is in.
  static int extensionsNow(SplitSetupData data, DateTime now) =>
      data.blockExtendedBlock ==
              WorkoutPlanEngine.blockOf(data.blockAnchor, now).block
          ? data.blockExtensions
          : 0;

  /// Applies the block policy (block_progress.dart) to the week just ended:
  /// a week that didn't count extends the block by a week, written to the
  /// plan log with its reason. Looks at each week once.
  void settleBlock(Iterable<DateTime> sessions, {DateTime? now}) {
    final current = state.value;
    if (current == null || current.experienceLevel.isEmpty) return;
    final t = now ?? DateTime.now();
    final step = blockStepOf(
      anchor: current.blockAnchor,
      now: t,
      perWeek: current.daysPerWeek,
      sessions: sessions,
      extensions: extensionsNow(current, t),
      checkedWeek: current.blockCheckedWeek,
    );
    final checked = current.blockCheckedWeek;
    if (step.action == BlockAction.none) {
      if (checked == null || checked.isBefore(step.weekStart)) {
        _commit(current.copyWith(blockCheckedWeek: step.weekStart));
      }
      return;
    }
    final a = current.blockAnchor!;
    _commit(current.copyWith(
      blockStart: DateTime(a.year, a.month, a.day + 7),
      blockExtendedBlock: step.block,
      blockExtensions: extensionsNow(current, t) + 1,
      blockCheckedWeek: step.weekStart,
    ));
    recordPlanChange([step.reason(ar: L.isAr)]);
  }

  void keepGoingThisBlock({bool on = true}) {
    final current = state.value;
    if (current == null) return;
    _commit(current.copyWith(
      keepGoingBlock: on
          ? WorkoutPlanEngine.blockOf(current.blockAnchor, DateTime.now()).block
          : -1,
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
