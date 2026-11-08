import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:intl/intl.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../core/units/weight_unit.dart';
import '../../ai_tracking/data/ai_tracking_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../buddy/data/buddy_repository.dart';
import '../../meal_vendors/domain/models/meal_vendor_models.dart';
import '../../meal_vendors/presentation/screens/my_meal_orders_screen.dart'
    show myMealOrdersProvider;
import '../../nutrition/data/coach_nutrition_repository.dart';
import '../../nutrition/data/water_repository.dart';
import '../../nutrition/providers/supplements_provider.dart';
import '../../player/presentation/screens/player_dashboard_screen.dart'
    show todaysRoutineProvider;
import '../../player/providers/dashboard_providers.dart';
import '../../player/providers/metric_history_provider.dart';
import '../../profile/providers/auto_reminders_provider.dart';
import '../../profile/providers/body_metrics_provider.dart';
import '../../profile/providers/daily_reminder_provider.dart';
import '../../progress_report/progress_report_data.dart';
import '../../smart_workout/providers/coach_plan_provider.dart';
import '../../smart_workout/providers/exercise_history_provider.dart';
import '../../smart_workout/providers/exercise_prefs_provider.dart';
import '../../smart_workout/providers/gym_training_provider.dart';
import '../../smart_workout/providers/health_screen_provider.dart';
import '../../smart_workout/providers/split_setup_provider.dart';
import '../../smart_workout/providers/week_pool_provider.dart';
import '../../smart_workout/providers/weekly_volume_provider.dart';
import '../../smart_workout/providers/workout_history_provider.dart';
import '../../smart_workout/services/week_pool_engine.dart';
import '../../smart_workout/services/workout_plan_engine.dart';
import '../../wearables/providers/wearables_provider.dart';

/// Everything the app knows about the player, as plain lines for the coach
/// chat's context: body and its changes, today's numbers (food, water,
/// steps, sleep, heart rate), this week's training, the plan's setup and
/// limits, history and records, the nutrition plan, supplements, meal
/// orders, buddy and account.
///
/// Each section is read on its own and skipped when it fails or has nothing,
/// so one missing source never costs the rest. Lists are capped: the whole
/// file has to fit the NEXUS model's 4096-token window next to the prompt,
/// the history and the answer.
Future<String> buildPlayerFile(WidgetRef ref) async {
  final now = DateTime.now();
  final sections = await Future.wait([
    _section('BODY', () => _body(ref)),
    _section('TODAY ${_day.format(now)}', () => _today(ref)),
    _section('THIS WEEK', () => _week(ref, now)),
    _section('TRAINING SETUP', () => _setup(ref, now)),
    _section('HEALTH & LIMITS', () => _health(ref, now)),
    _section('HISTORY & RECORDS', () => _history(ref, now)),
    _section('NUTRITION PLAN', () => _nutrition(ref)),
    _section('SUPPLEMENTS', () => _supplements(ref, now)),
    _section('RESTAURANT MEALS', () => _mealOrders(ref)),
    _section('BUDDY', () async => _buddy(ref)),
    _section('LATEST AI ANALYSIS', () => _aiAnalysis(ref)),
    _section('ACCOUNT & SETTINGS', () => _account(ref, now)),
  ]);
  final body = sections.where((s) => s.isNotEmpty).join('\n');
  if (body.isEmpty) return '';
  return '\nFULL PLAYER FILE (from the app; use it to answer precisely, '
      'mention only what the question needs, and say so when something '
      'is not in it):\n$body';
}

const _wait = Duration(seconds: 4);
final _day = DateFormat('EEE yyyy-MM-dd', 'en_US');
final _date = DateFormat('yyyy-MM-dd', 'en_US');

Future<String> _section(
  String title,
  Future<List<String>> Function() lines,
) async {
  try {
    final l = (await lines()).where((x) => x.trim().isNotEmpty).toList();
    return l.isEmpty ? '' : '[$title]\n${l.join('\n')}';
  } catch (caught) {
    logIgnoredError(caught, 'coaching.player_file');
    return '';
  }
}

/// The first value (or null) of an async provider, waiting at most [_wait].
/// Listens instead of reading `.future` so an autoDispose provider stays
/// alive until it has answered.
Future<T?> _first<T>(WidgetRef ref, ProviderListenable<AsyncValue<T>> p) async {
  final done = Completer<T?>();
  final sub = ref.listenManual<AsyncValue<T>>(p, (_, next) {
    if (done.isCompleted) return;
    if (next.hasValue) {
      done.complete(next.value);
    } else if (next.hasError) {
      done.complete(null);
    }
  }, fireImmediately: true);
  try {
    return await done.future.timeout(_wait, onTimeout: () => null);
  } finally {
    sub.close();
  }
}

String _n(num v, [int dp = 1]) {
  final s = v.toStringAsFixed(dp);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

String _signed(num v, [int dp = 1]) => '${v >= 0 ? '+' : ''}${_n(v, dp)}';

String _hm(Duration d) => '${d.inHours}h${(d.inMinutes % 60).toString().padLeft(2, '0')}';

String _list(Iterable<String> xs, [int max = 8]) {
  final l = xs.where((x) => x.trim().isNotEmpty).toList();
  if (l.length <= max) return l.join(', ');
  return '${l.take(max).join(', ')} (+${l.length - max} more)';
}

Future<List<String>> _body(WidgetRef ref) async {
  final m = await _first(ref, bodyMetricsProvider);
  final out = <String>[];
  if (m != null) {
    out.add([
      if (m.gender.isNotEmpty) 'Gender: ${m.gender}',
      if (m.age > 0) 'Age: ${m.age}',
      if (m.height > 0) 'Height: ${_n(m.height)}cm',
      if (m.goal.isNotEmpty) 'Goal: ${m.goal}',
      if (m.experienceLevel.isNotEmpty) 'Level: ${m.experienceLevel}',
    ].join(', '));
    if (m.weight > 0) {
      final change = [
        if (m.previousWeight > 0 && m.previousWeight != m.weight)
          '${_signed(m.weight - m.previousWeight)}kg since last measure',
        if (m.initialWeight > 0 && m.initialWeight != m.weight)
          '${_signed(m.weight - m.initialWeight)}kg since start (${_n(m.initialWeight)}kg)',
      ];
      out.add('Weight: ${_n(m.weight)}kg'
          '${change.isEmpty ? '' : ' (${change.join(', ')})'}');
    }
    String pair(String label, double now, double before, String unit) {
      if (now <= 0) return '';
      final d = before > 0 && before != now ? ' (was ${_n(before)})' : '';
      return '$label ${_n(now)}$unit$d';
    }

    out.add(_list([
      pair('Body fat', m.bodyFat, m.previousBodyFat, '%'),
      pair('Muscle mass', m.muscleMass, m.previousMuscleMass, 'kg'),
      pair('Waist', m.waist, m.previousWaist, 'cm'),
      if (m.fatFreeMass > 0) 'Fat-free mass ${_n(m.fatFreeMass)}kg',
      if (m.water > 0) 'Body water ${_n(m.water)}',
      if (m.visceralFat > 0) 'Visceral fat ${_n(m.visceralFat)}',
      if (m.bmr > 0) 'BMR ${_n(m.bmr, 0)}kcal',
      if (m.metabolicAge > 0) 'Metabolic age ${_n(m.metabolicAge, 0)}',
      if (m.confirmedAt != null) 'measured ${_date.format(m.confirmedAt!)}',
    ], 12));
  }
  final hist = await _first(ref, metricHistoryProvider);
  if (hist != null && hist.length >= 2) {
    final recent = hist.where(
      (d) => d.date.isAfter(DateTime.now().subtract(const Duration(days: 30))),
    ).toList();
    if (recent.length >= 2) {
      final a = recent.first, b = recent.last;
      out.add('Weight last 30 days: ${_n(a.weight)} → ${_n(b.weight)}kg '
          '(${_signed(b.weight - a.weight)}), BMI ${_n(b.bmi)}');
    }
  }
  return out;
}

Future<List<String>> _today(WidgetRef ref) async {
  final out = <String>[];
  final kcal = ref.read(nutritionTodayProvider);
  final macros = ref.read(macroTotalsProvider(KcalRange.day));
  out.add('Food: ${kcal['cKcal']} / ${kcal['tKcal']} kcal'
      '${macros.isEmpty ? '' : ', protein ${macros.protein}g, carbs ${macros.carbs}g, fat ${macros.fat}g'}');
  final planned = ref.read(todaysMealsProvider);
  if (planned.isNotEmpty) {
    out.add('Planned meals today: ${_list([
      for (final m in planned) '${m.name} ${m.time} ${m.kcal}kcal/${m.protein}g P',
    ], 6)}');
  }
  // Started together, awaited one by one: each waits at most [_wait].
  final waterF = _first(ref, waterTodayProvider);
  final stepsF = _first(ref, stepsProvider);
  final linkedF = _first(ref, wearableLinkedProvider);
  final sleepF = _first(ref, sleepSummaryProvider);
  final hrF = _first(ref, heartRateProvider);
  final hrRangeF = _first(ref, heartRateRangeProvider);
  final energyF = _first(ref, activeEnergyProvider);
  final water = await waterF;
  final steps = await stepsF;
  final linked = await linkedF ?? false;
  final sleep = await sleepF;
  final hr = await hrF;
  final hrRange = await hrRangeF;
  final energy = await energyF;
  if (water != null) out.add('Water: $water / ${ref.read(waterGoalProvider)} ml');
  if (steps != null) out.add('Steps: $steps / ${ref.read(stepGoalProvider)}');
  out.add('Watch/health app linked: ${linked ? 'yes' : 'no'}');
  if (sleep != null && sleep.totalAsleep > Duration.zero) {
    out.add('Last night sleep: ${_hm(sleep.totalAsleep)}'
        '${sleep.hasStageBreakdown ? ' (deep ${_hm(sleep.deep)}, REM ${_hm(sleep.rem)})' : ''}'
        '${sleep.quality.isNotEmpty ? ', quality ${sleep.quality}' : ''}');
  }
  if (hr != null && hr > 0) {
    out.add('Heart rate: latest $hr bpm'
        '${hrRange != null ? ', 24h ${hrRange.min}-${hrRange.max} (avg ${hrRange.avg})' : ''}');
  }
  if (linked && energy != null && energy > 0) out.add('Active energy burned: $energy kcal');
  return out;
}

Future<List<String>> _week(WidgetRef ref, DateTime now) async {
  final out = <String>[];
  final pool = ref.read(weekPoolProvider);
  final names = {
    DayOutcome.done: 'trained',
    DayOutcome.rest: 'no session',
    DayOutcome.today: 'today, open',
    DayOutcome.upcoming: 'upcoming',
  };
  out.add('Days: ${_list([
    for (final d in pool.days)
      '${DateFormat('EEE', 'en_US').format(d.date)} ${names[d.outcome]}'
          '${d.workoutName != null ? ' (${d.workoutName})' : ''}',
  ], 7)}');
  if (pool.done.isNotEmpty) out.add('Workouts done this week: ${_list(pool.done)}');
  final left = ref.read(remainingRoutinesProvider);
  if (left.isNotEmpty) {
    out.add('Workouts left this week: ${_list([for (final r in left) r.routineName])}');
  }
  final backup = ref.read(backupWeekProvider);
  if (backup != null) {
    out.add('Backup week ON (busy week): ${backup.sessions.length} sessions'
        '${backup.left.isNotEmpty ? ', dropped: ${_list(backup.left)}' : ''}');
  }
  final volume = ref.read(weeklyVolumeProvider);
  if (volume.isNotEmpty) {
    out.add('Sets per muscle (done/planned): ${_list([
      for (final v in volume) '${v.muscle} ${v.done}/${v.planned}',
    ], 10)}');
  }
  final setup = await _first(ref, splitSetupDataProvider);
  if (setup != null && setup.blockAnchor != null) {
    final pos = WorkoutPlanEngine.blockOf(setup.blockAnchor, now);
    out.add('Plan cycle: block ${pos.block + 1}, week ${pos.week + 1} of '
        '${WorkoutPlanEngine.blockWeeks}${pos.deload ? ' (deload week)' : ''}');
  }
  final today = ref.read(todaysRoutineProvider);
  if (today != null && today.exercises.isNotEmpty) {
    out.add("Today's workout: ${today.category} - ${today.routineName}: ${_list([
      for (final x in today.exercises)
        '${x.shownName} ${x.sets}x${x.reps}${x.weight > 0 ? ' @${_n(x.weight)}kg' : ''}',
    ], 10)}");
  }
  return out;
}

Future<List<String>> _setup(WidgetRef ref, DateTime now) async {
  final s = await _first(ref, splitSetupDataProvider);
  final out = <String>[];
  final source = await _first(ref, planSourceProvider);
  if (source != null) {
    out.add('Workout plan from: ${source.isCoach ? 'coach' : source.source}'
        '${source.templateName != null ? ' (${source.templateName})' : ''}'
        '${source.lockedByCoach ? ', locked by coach' : ''}');
  }
  if (s == null) return out;
  const years = ['under 6 months', '6-12 months', '1-3 years', '3+ years'];
  const sleep = ['under 6h', '6-7h', '7-8h', '8h+'];
  out.add(_list([
    if (s.splitType.isNotEmpty) 'Split: ${s.splitType}',
    if (s.daysPerWeek > 0) '${s.daysPerWeek} days/week',
    if (s.trainingDays.isNotEmpty) 'training days ${s.trainingDays.join('/')}',
    if (s.experienceLevel.isNotEmpty) 'level ${s.experienceLevel}',
    if (s.trainingGoal.isNotEmpty) 'training goal ${s.trainingGoal}',
    if (s.yearsTraining >= 0 && s.yearsTraining < years.length)
      'training for ${years[s.yearsTraining]}',
  ], 10));
  out.add(_list([
    if (s.sessionMinutes > 0) 'Session ${s.sessionMinutes} min',
    if (s.reminderHour != null)
      'usual time ${s.reminderHour.toString().padLeft(2, '0')}:${(s.reminderMinute ?? 0).toString().padLeft(2, '0')}',
    if (s.trainingPlace.isNotEmpty) 'trains at ${s.trainingPlace}',
    if (s.trainingPlace == 'home' && s.homeEquipment.isNotEmpty)
      'home equipment ${s.homeEquipment.join('/')}',
    if (s.availableDays.isNotEmpty) 'free days ${s.availableDays.join('/')}',
    if (s.busyWeekDays > 0) 'busy week minimum ${s.busyWeekDays} days',
    if (s.sleepBucket >= 0 && s.sleepBucket < sleep.length)
      'usually sleeps ${sleep[s.sleepBucket]}',
  ], 10));
  if (s.focusMuscles.isNotEmpty) out.add('Focus muscles: ${_list(s.focusMuscles)}');
  if (s.preferredExercises.isNotEmpty) {
    out.add('Favourite exercises: ${_list(s.preferredExercises)}');
  }
  final temp = [
    if (s.sickUntil != null && !s.sickUntil!.isBefore(now))
      'sick until ${_date.format(s.sickUntil!)}',
    if (s.travelUntil != null && !s.travelUntil!.isBefore(now))
      'travelling until ${_date.format(s.travelUntil!)}'
          '${s.travelKit.isNotEmpty ? ' (has ${s.travelKit.join('/')})' : ''}',
    if (s.ramadanUntil != null && !s.ramadanUntil!.isBefore(now))
      'Ramadan mode until ${_date.format(s.ramadanUntil!)}',
    if (s.comebackFrom != null && s.comebackReason.isNotEmpty)
      'coming back after a break (${s.comebackReason}'
          '${s.comebackTired ? ', tired' : ''}${s.comebackPain ? ', pain ${s.comebackRegion}' : ''})',
  ];
  if (temp.isNotEmpty) out.add('Temporary: ${temp.join('; ')}');
  final r = s.lastReadiness;
  if (r.isNotEmpty) {
    out.add('Last pre-workout check: ${_list([
      for (final k in const ['sleep', 'energy', 'soreness', 'pain'])
        if (r[k] != null) '$k ${r[k]}',
    ])}');
  }
  final absent = ref.read(gymAbsentEquipmentProvider).value;
  if (absent != null && absent.isNotEmpty) {
    out.add('Missing at their gym: ${_list(absent)}');
  }
  return out;
}

Future<List<String>> _health(WidgetRef ref, DateTime now) async {
  final out = <String>[];
  final h = await _first(ref, healthScreenProvider);
  if (h != null && h.answered) {
    if (h.knownInjuryAreas.isNotEmpty || h.injuryAreas.isNotEmpty) {
      out.add('Injuries: ${_list(h.knownInjuryAreas.isNotEmpty ? h.knownInjuryAreas : h.injuryAreas)}');
    }
    if (h.painMovementsNow.isNotEmpty) {
      out.add('Painful movements: ${_list(h.painMovementsNow)}');
    }
    if (h.healedInjuries.isNotEmpty) out.add('Healed: ${_list(h.healedInjuries)}');
    if (h.medicalYes.isNotEmpty) out.add('Medical answers "yes": ${_list(h.medicalYes)}');
  }
  final prefs = await _first(ref, exercisePrefsProvider);
  if (prefs != null && !prefs.isEmpty) {
    if (prefs.excluded.isNotEmpty) {
      out.add('Removed from plan: ${_list([
        for (final e in prefs.excluded.values)
          '${e.name}${e.reason.isNotEmpty ? ' (${e.reason}${e.region.isNotEmpty ? ' ${e.region}' : ''})' : ''}',
      ], 10)}');
    }
    final avoid = prefs.avoidUntil.entries.where((e) => e.value.isAfter(now));
    if (avoid.isNotEmpty) {
      out.add('Avoiding for now: ${_list([
        for (final e in avoid) '${e.key} until ${_date.format(e.value)}',
      ])}');
    }
  }
  final user = await _first(ref, currentUserModelProvider);
  if (user != null && user.allergies.trim().isNotEmpty) {
    out.add('Food allergies: ${user.allergies.trim()}');
  }
  return out;
}

Future<List<String>> _history(WidgetRef ref, DateTime now) async {
  final out = <String>[];
  final sessions = ref.read(workoutHistoryProvider);
  if (sessions.isNotEmpty) {
    final last = [...sessions]
      ..sort((a, b) => (b.timestamp ?? DateTime(0)).compareTo(a.timestamp ?? DateTime(0)));
    out.add('Last sessions: ${_list([
      for (final s in last.take(5))
        '${s.date} ${s.routineName} ${s.completedSets}/${s.totalSets} sets ${s.durationMinutes}min',
    ], 5)}');
    final month = sessions.where(
      (s) => s.timestamp != null && s.timestamp!.isAfter(now.subtract(const Duration(days: 30))),
    );
    out.add('Last 30 days: ${month.length} sessions, '
        '${month.fold<int>(0, (a, s) => a + s.completedSets)} sets, '
        '${_n(month.fold<int>(0, (a, s) => a + s.durationMinutes) / 60)}h');
  }
  final user = await _first(ref, currentUserModelProvider);
  if (user != null) {
    out.add(_list([
      'Streak ${user.currentStreak} (best ${user.longestStreak})',
      if (user.totalSessionsCompleted > 0) 'total sessions ${user.totalSessionsCompleted}',
      if (user.adherenceScore > 0) 'adherence ${_n(user.adherenceScore)}%',
      if (user.lastWorkoutDate != null) 'last workout ${user.lastWorkoutDate}',
      if (user.trophies > 0) 'trophies ${user.trophies} (${user.trophyLevel})',
    ], 6));
  }
  final prs = await _first(ref, exerciseHistoryProvider);
  if (prs != null && prs.isNotEmpty) {
    final top = prs.entries.toList()..sort((a, b) => b.value.weight.compareTo(a.value.weight));
    out.add('Best lifts: ${_list([
      for (final e in top.take(8)) '${e.key} ${_n(e.value.weight)}kg',
    ])}');
  }
  final uid = ref.read(authStateProvider).value?.uid;
  if (uid != null) {
    final report = await _first(ref, progressReportProvider((uid, monthKey(now))));
    if (report != null && report.hasTraining) {
      out.add('This month: ${report.sessions} sessions (last month ${report.prevSessions}), '
          'volume ${_n(report.volumeKg, 0)}kg (last month ${_n(report.prevVolumeKg, 0)}kg)'
          '${report.setCompletion != null ? ', ${_n(report.setCompletion! * 100, 0)}% of sets done' : ''}');
      if (report.lifts.isNotEmpty) {
        out.add('Lift progress this month: ${_list([
          for (final l in report.lifts.take(5))
            '${l.name} ${_n(l.best)}kg${l.gain != null ? ' (${_signed(l.gain!)})' : ''}',
        ], 5)}');
      }
    }
  }
  return out;
}

Future<List<String>> _nutrition(WidgetRef ref) async {
  final out = <String>[];
  final uid = ref.read(authStateProvider).value?.uid;
  final coach = uid == null ? null : await _first(ref, coachNutritionPlanProvider(uid));
  if (coach != null && coach.meals.isNotEmpty) {
    out.add('From coach ${coach.coachName}: ${coach.computedCalories}kcal, '
        'protein ${_n(coach.computedProtein, 0)}g, carbs ${_n(coach.computedCarbs, 0)}g, '
        'fat ${_n(coach.computedFat, 0)}g'
        '${coach.coachNote.isNotEmpty ? '. Note: ${coach.coachNote}' : ''}');
    out.add('Meals: ${_list([for (final m in coach.meals) '${m.name} ${m.time}'])}');
    return out;
  }
  final ai = await _first(ref, aiMealPlanProvider);
  if (ai != null && !ai.isEmpty) {
    out.add('From the AI: ${ai.totalCalories}kcal, protein ${ai.totalProtein}g'
        '${ai.note.isNotEmpty ? '. Note: ${ai.note}' : ''}');
    out.add('Meals: ${_list([
      for (final m in ai.meals) '${m.name} ${m.time} (${m.calories}kcal)',
    ])}');
    return out;
  }
  final planned = ref.read(todaysMealsProvider);
  if (planned.isNotEmpty) out.add('Own plan / diet template (see today\'s planned meals)');
  return out;
}

Future<List<String>> _supplements(WidgetRef ref, DateTime now) async {
  final items = await _first(ref, supplementsRoutineProvider);
  if (items == null || items.isEmpty) return const [];
  final log = await _first(ref, supplementDailyLogProvider(_date.format(now)));
  final taken = log?.takenIds.toSet() ?? const <String>{};
  return [
    _list([
      for (final s in items)
        '${s.name} (${s.timing.name}${taken.contains(s.id) ? ', taken today' : ''})',
    ], 10),
  ];
}

Future<List<String>> _mealOrders(WidgetRef ref) async {
  final orders = await _first(ref, myMealOrdersProvider);
  if (orders == null) return const [];
  final live = orders.where(
    (o) => o.status != MealOrderStatus.cancelled &&
        (o.status != MealOrderStatus.delivered ||
            (o.endDate != null && o.endDate!.isAfter(DateTime.now()))),
  );
  return [
    for (final o in live.take(3))
      '${_list([for (final l in o.lines) l.productName], 3)}: ${o.status.name}'
          '${o.isBundle && o.endDate != null ? ', subscription until ${_date.format(o.endDate!)}' : ''}'
          '${o.daysDone.isNotEmpty ? ', ${o.daysDone.length} days delivered' : ''}',
  ];
}

Future<List<String>> _buddy(WidgetRef ref) async {
  final b = ref.read(myBuddyProvider);
  final me = ref.read(authStateProvider).value?.uid;
  if (b == null || me == null || !b.active) return const [];
  final other = b.members.firstWhere((m) => m != me, orElse: () => '');
  return [
    'Accountability buddy: ${b.names[other] ?? 'buddy'}, weekly target ${b.target} sessions, '
        'this week: me ${b.progress[me] ?? 0}, buddy ${b.progress[other] ?? 0}',
  ];
}

Future<List<String>> _aiAnalysis(WidgetRef ref) async {
  final a = await _first(ref, latestAiAnalysisProvider);
  if (a == null || a.summary.isEmpty) return const [];
  return [
    '${a.dateStr}: score ${a.score}. ${a.summary}',
    if (a.alerts.isNotEmpty) 'Alerts: ${_list([for (final x in a.alerts) x.title], 4)}',
  ];
}

Future<List<String>> _account(WidgetRef ref, DateTime now) async {
  final out = <String>[];
  final u = await _first(ref, currentUserModelProvider);
  if (u != null) {
    final end = u.subscriptionEnd;
    out.add(_list([
      if (u.subscriptionPlan != null) 'Subscription ${u.subscriptionPlan}',
      if (end != null)
        'ends ${_date.format(end)} (${end.difference(DateTime(now.year, now.month, now.day)).inDays} days left)',
      if (u.isFreezeActive) 'frozen',
      if ((u.amountRemaining ?? 0) > 0) 'still owes ${_n(u.amountRemaining!)} JOD',
      if (u.assignedCoachName != null && u.assignedCoachName!.isNotEmpty)
        'gym coach ${u.assignedCoachName}',
    ], 6));
  }
  final reminder = ref.read(dailyReminderProvider);
  out.add(_list([
    'Weights in ${ref.read(weightUnitProvider) == WeightUnit.lb ? 'lb' : 'kg'}',
    reminder == null
        ? 'daily reminder off'
        : 'daily reminder ${reminder.hour.toString().padLeft(2, '0')}:${reminder.minute.toString().padLeft(2, '0')}',
    'automatic alerts ${ref.read(autoRemindersEnabledProvider) ? 'on' : 'off'}',
  ]));
  return out;
}
