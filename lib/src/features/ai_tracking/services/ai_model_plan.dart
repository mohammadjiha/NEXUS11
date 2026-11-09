import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../../smart_workout/models/injury_catalog.dart' show injuryLabel;
import '../../smart_workout/models/routine_model.dart';
import '../../smart_workout/providers/health_screen_provider.dart';
import '../../smart_workout/providers/split_setup_provider.dart';
import '../../smart_workout/services/gemini_workout_service.dart';
import '../../smart_workout/services/workout_plan_engine.dart';
import '../data/ai_tracking_repository.dart';
import '../models/ai_tracking_models.dart';

/// «ولّد خطة AI» on the AI tracking page, built by NEXUS's own model.
///
/// It goes through [GeminiWorkoutService.generate] — the same prompt
/// «جهّز خطتك» sends, the one NEXUS's model was trained on (functions/
/// nexus_llm.js routes it there by its first line, and falls back to Gemini
/// if the model fails). So the model sees what it always looks at when it
/// builds a week: level, days, goal, sex, age, weight, body composition,
/// where they train, session length, sleep, injuries, liked exercises — and
/// picks only from the real exercise catalog.
///
/// What the app doesn't know, the page asks for ([missing]); the answers are
/// stored on this page's plan doc and used only here. The result lands in
/// `aiTracking/ai_plan` — never in the player's own plan.

/// Something the model needs that the player has to tell us.
enum AiPlanAsk { level, days, goal, gender, age, weight }

/// The answers, as stored in `ai_plan.inputs`.
class AiPlanAnswers {
  final String level; // beginner | intermediate | advanced
  final int days; // 2..6
  final String goal; // muscle_gain | fat_loss | recomp | strength
  final String gender; // male | female
  final int age;
  final double weight;

  const AiPlanAnswers({
    this.level = '',
    this.days = 0,
    this.goal = '',
    this.gender = '',
    this.age = 0,
    this.weight = 0,
  });

  factory AiPlanAnswers.fromJson(Map<String, dynamic> j) => AiPlanAnswers(
        level: j['level'] as String? ?? '',
        days: (j['days'] as num?)?.toInt() ?? 0,
        goal: j['goal'] as String? ?? '',
        gender: j['gender'] as String? ?? '',
        age: (j['age'] as num?)?.toInt() ?? 0,
        weight: (j['weight'] as num?)?.toDouble() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        if (level.isNotEmpty) 'level': level,
        if (days > 0) 'days': days,
        if (goal.isNotEmpty) 'goal': goal,
        if (gender.isNotEmpty) 'gender': gender,
        if (age > 0) 'age': age,
        if (weight > 0) 'weight': weight,
      };

  /// [other]'s answers where it has them, these otherwise.
  AiPlanAnswers merge(AiPlanAnswers other) => AiPlanAnswers(
        level: other.level.isNotEmpty ? other.level : level,
        days: other.days > 0 ? other.days : days,
        goal: other.goal.isNotEmpty ? other.goal : goal,
        gender: other.gender.isNotEmpty ? other.gender : gender,
        age: other.age > 0 ? other.age : age,
        weight: other.weight > 0 ? other.weight : weight,
      );
}

/// What still has to be asked: the app has no value for it and the player
/// hasn't answered it on this page before. Training days count as known only
/// once «جهّز خطتك» was finished (before that they are the app's default).
@visibleForTesting
List<AiPlanAsk> missingAsks({
  required SplitSetupData setup,
  required bool setupDone,
  required TrainingProfile profile,
  required AiPlanAnswers saved,
}) {
  final sex = profile.gender.toLowerCase();
  return [
    if (setup.experienceLevel.isEmpty && saved.level.isEmpty) AiPlanAsk.level,
    if (!setupDone && saved.days <= 0) AiPlanAsk.days,
    // The raw goal: normalizedGoal guesses one from body fat when there is
    // none, which is not the player telling us.
    if (profile.goal.trim().isEmpty &&
        setup.trainingGoal.isEmpty &&
        saved.goal.isEmpty)
      AiPlanAsk.goal,
    if (!(sex.startsWith('m') || sex.startsWith('f')) && saved.gender.isEmpty)
      AiPlanAsk.gender,
    if (profile.age <= 0 && saved.age <= 0) AiPlanAsk.age,
    if (profile.weight <= 0 && saved.weight <= 0) AiPlanAsk.weight,
  ];
}

/// The training days of a built week, keyed MON..SUN.
@visibleForTesting
Map<String, RoutineModel> aiDaysOf(WorkoutPlanResult result) => {
      for (final d in result.days)
        if (!d.isRest &&
            d.assignedRoutineId != null &&
            result.routines[d.assignedRoutineId] != null)
          d.dayName: result.routines[d.assignedRoutineId]!,
    };

enum AiModelPlanStatus { ok, needsInput, failed }

final aiModelPlanBuilderProvider =
    Provider<AiModelPlanBuilder>(AiModelPlanBuilder.new);

class AiModelPlanBuilder {
  AiModelPlanBuilder(this._ref);
  final Ref _ref;

  Future<AiPlanAnswers> _saved(String uid) async {
    final plan = await _ref.read(aiTrackingRepositoryProvider).getAiPlan(uid);
    return AiPlanAnswers.fromJson(plan.inputs);
  }

  /// What the page has to ask before [build] can run. Empty = nothing.
  Future<List<AiPlanAsk>> missing() async {
    final uid = _ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return const [];
    // Three independent reads: start them all, then wait once.
    final setupF = _ref.read(splitSetupDataProvider.future);
    final setupDoneF = _ref.read(splitSetupStatusProvider.future);
    final savedF = _saved(uid);
    await Future.wait<Object?>([setupF, setupDoneF, savedF]);
    return missingAsks(
      setup: await setupF,
      setupDone: await setupDoneF,
      profile: _ref.read(trainingProfileProvider),
      saved: await savedF,
    );
  }

  /// Saves [answers] (if any), then has the model build the week.
  /// [AiModelPlanStatus.needsInput] when something is still missing.
  Future<AiModelPlanStatus> build({AiPlanAnswers? answers}) async {
    final uid = _ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return AiModelPlanStatus.failed;
    final repo = _ref.read(aiTrackingRepositoryProvider);
    try {
      var saved = await _saved(uid);
      if (answers != null) {
        saved = saved.merge(answers);
        await repo.saveAiPlanInputs(uid, saved.toJson());
      }

      final setupF = _ref.read(splitSetupDataProvider.future);
      final setupDoneF = _ref.read(splitSetupStatusProvider.future);
      await Future.wait<Object?>([setupF, setupDoneF]);
      final setup = await setupF;
      final setupDone = await setupDoneF;
      var profile = _ref.read(trainingProfileProvider);
      if (missingAsks(
        setup: setup,
        setupDone: setupDone,
        profile: profile,
        saved: saved,
      ).isNotEmpty) {
        return AiModelPlanStatus.needsInput;
      }

      // The app's own data first; this page's answers fill the gaps.
      final level = setup.experienceLevel.isNotEmpty
          ? setup.experienceLevel
          : saved.level;
      final trainingDays = setupDone
          ? setup.trainingDays
          : spreadTrainingDays(setup.availableDays, saved.days);
      final sex = profile.gender.toLowerCase();
      profile = profile.withBody(
        gender: sex.startsWith('m') || sex.startsWith('f')
            ? null
            : saved.gender,
        age: profile.age > 0 ? null : saved.age,
        weight: profile.weight > 0 ? null : saved.weight,
      );
      if (profile.goal.trim().isEmpty && setup.trainingGoal.isEmpty) {
        profile = profile.withTraining(
          place: profile.place,
          homeEquipment: profile.homeEquipment,
          preferred: profile.preferred,
          lowRecovery: profile.lowRecovery,
          volumeStep: profile.volumeStep,
          goal: saved.goal,
        );
      }

      final catalog = await _ref.read(firebaseExerciseCatalogProvider.future);
      final health = _ref.read(healthScreenProvider).asData?.value;
      final now = DateTime.now();
      final result = await GeminiWorkoutService.generate(
        experienceLevel: level,
        daysPerWeek: trainingDays.length,
        // The model picks the split from everything above, unless the
        // player named one in «جهّز خطتك». Never 'custom': that one has no
        // AI in it.
        splitType: setupDone &&
                setup.splitType.isNotEmpty &&
                setup.splitType != 'custom'
            ? setup.splitType
            : 'ai_decide',
        trainingDays: trainingDays,
        exerciseCatalog: catalog,
        // From Monday, so every weekday is in the week the model fills.
        startDate: now.subtract(Duration(days: now.weekday - 1)),
        profile: profile,
        sessionMinutes: setup.sessionMinutesOn(now),
        focusMuscles: setup.focusMuscles,
        yearsTraining: setup.yearsTraining,
        sleepBucket: setup.sleepBucket,
        injuries: [
          for (final id in health?.knownInjuryAreas ?? const <String>[])
            injuryLabel(id, ar: false),
        ],
      );
      // ai false = neither model answered and it fell back to the rule
      // engine. That is not what this button promises.
      if (!result.ai) return AiModelPlanStatus.failed;
      final days = aiDaysOf(result.plan);
      if (days.isEmpty) return AiModelPlanStatus.failed;
      await repo.saveAiPlan(uid, AiPlan(days: days, source: 'model'));
      return AiModelPlanStatus.ok;
    } catch (e) {
      debugPrint('AI tracking model plan failed: $e');
      return AiModelPlanStatus.failed;
    }
  }
}
