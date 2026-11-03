// Builds the v4 weekly-plan prompts with the app's OWN code (shortlist +
// buildPrompt), for random players.
// tools/training_data/generate_with_gemini.py copies it into test/, runs it
// and removes it; by hand:
//   PLANS_OUT=/path/plan_prompts.jsonl PLANS_N=1500 PLANS_SEED=404 flutter test test/gen_plan_prompts_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/gym/models/exercise_model.dart';
import 'package:nexus/src/features/gym/models/muscle_group_model.dart';
import 'package:nexus/src/features/smart_workout/models/injury_catalog.dart';
import 'package:nexus/src/features/smart_workout/services/gemini_workout_service.dart';
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

T pick<T>(Random r, List<T> xs) => xs[r.nextInt(xs.length)];

T weighted<T>(Random r, Map<T, int> w) {
  var x = r.nextInt(w.values.reduce((a, b) => a + b));
  for (final e in w.entries) {
    if ((x -= e.value) < 0) return e.key;
  }
  return w.keys.last;
}

void main() {
  test('generate', () async {
    final out = Platform.environment['PLANS_OUT'] ?? 'plan_prompts.jsonl';
    final n = int.parse(Platform.environment['PLANS_N'] ?? '1500');
    final extra = Platform.environment['PLANS_EXTRA'] ?? '';
    final raw = jsonDecode(File('assets/data/all_exercises.json').readAsStringSync()) as List;
    final catalog = <String, List<ExerciseModel>>{};
    for (final g in raw) {
      final mg = MuscleGroupModel.fromJson(g as Map<String, dynamic>);
      catalog[mg.muscleGroup] = [...mg.exercises];
    }
    // What the admin added in Firestore and the asset does not have.
    if (extra.isNotEmpty) {
      final known = {for (final l in catalog.values) for (final e in l) cleanExerciseName(e.name).toLowerCase()};
      for (final d in jsonDecode(File(extra).readAsStringSync()) as List) {
        final m = Map<String, dynamic>.from(d as Map);
        final e = ExerciseModel.fromJson(m);
        if (known.add(cleanExerciseName(e.name).toLowerCase())) {
          catalog.putIfAbsent(m['MuscleGroup'] as String, () => []).add(e);
        }
      }
    }
    final allNames = [for (final l in catalog.values) for (final e in l) e.name];
    // A new seed gives new players (404 made the v4/v5 prompts).
    final r = Random(int.parse(Platform.environment['PLANS_SEED'] ?? '404'));
    final sink = File(out).openWrite();
    var made = 0;
    while (made < n) {
      final level = weighted(r, {'beginner': 4, 'intermediate': 4, 'advanced': 2});
      final female = r.nextInt(100) < 35;
      final age = 16 + r.nextInt(r.nextInt(100) < 80 ? 25 : 45);
      final height = female ? 150 + r.nextInt(28) : 162 + r.nextInt(32);
      final weight = (female ? 48 + r.nextInt(50) : 58 + r.nextInt(65)).toDouble();
      final bmi = double.parse((weight / pow(height / 100, 2)).toStringAsFixed(1));
      final scanned = r.nextInt(100) < 60;
      final bodyFat = scanned
          ? double.parse(((female ? 22 : 12) + (bmi - 22) * 1.2 + r.nextDouble() * 8).clamp(6, 48).toStringAsFixed(1))
          : 0.0;
      final muscle = scanned ? double.parse((weight * (1 - bodyFat / 100) * 0.55).toStringAsFixed(1)) : 0.0;
      final goal = weighted(r, {'muscle_gain': 35, 'fat_loss': 25, 'recomp': 15, 'strength': 15, 'power': 5, 'maintain': 5});
      final place = r.nextInt(100) < 82 ? 'gym' : 'home';
      final kit = place == 'home'
          ? {for (final k in ['dumbbells', 'bands', 'kettlebell', 'barbell', 'bench', 'pullup_bar']) if (r.nextInt(100) < 45) k}
          : <String>{};
      final days = weighted(r, {2: 10, 3: 30, 4: 30, 5: 20, 6: 9, 7: level == 'advanced' ? 3 : 0});
      final splits = <String>[
        if (days <= 3) 'fb',
        if (days >= 2) 'ul',
        if (days >= 3) 'ppl',
        if (days == 5) 'ppl_ul',
        if (days >= 4 && level != 'beginner' && place == 'gym') 'bro_split',
        if (days == 7) 'advanced',
        'ai_decide',
      ];
      final split = r.nextInt(100) < 55 ? WorkoutPlanEngine.recommendedSplit(days, level: level) : pick(r, splits);
      final minutes = weighted(r, {0: 30, 30: 10, 45: 25, 60: 25, 90: 10});
      final years = weighted(r, {-1: 15, 0: level == 'beginner' ? 30 : 3, 1: 20, 2: level == 'beginner' ? 5 : 30, 3: level == 'advanced' ? 30 : 5});
      final sleep = weighted(r, {-1: 15, 0: 15, 1: 30, 2: 30, 3: 10});
      final lowRecovery = sleep == 0 || r.nextInt(100) < 6;
      final groups = catalog.keys.toList();
      final focus = [for (var i = 0; i < weighted(r, {0: 50, 1: 30, 2: 20}); i++) pick(r, groups)].toSet().toList();
      final injuryIds = r.nextInt(100) < 22 ? [pick(r, kInjuryTypes).id] : <String>[];
      final injury = InjuryPlan.of(injuryIds);
      final liked = {for (var i = 0; i < weighted(r, {0: 45, 1: 20, 2: 20, 3: 15}); i++) pick(r, allNames).toLowerCase()};
      final excluded = {for (var i = 0; i < weighted(r, {0: 70, 1: 15, 2: 15}); i++) pick(r, allNames).toLowerCase()};

      final profile = TrainingProfile(
        goal: goal,
        bodyFat: bodyFat,
        bmi: bmi,
        gender: female ? 'female' : 'male',
        age: age,
        muscleMass: muscle,
        weight: weight,
        seed: r.nextInt(1 << 30) + 1,
        excluded: excluded,
        avoidPatterns: injury.patterns,
        avoidTokens: injury.tokens,
      )
          .withTraining(place: place, homeEquipment: kit, preferred: liked, lowRecovery: lowRecovery)
          .withInjury(cautionMuscles: injury.cautionMuscles, rehabNames: injury.rehabNames, returnPatterns: const {}, returnTokens: const {});

      final safe = GeminiWorkoutService.shortlist(
        WorkoutPlanEngine.safeCandidates(catalog, level, profile: profile, perMuscle: 1000),
        profile: profile,
        focusMuscles: focus,
      );
      if (safe.length < 12) continue;
      final cands = [for (final c in safe) c.exercise];
      final maxPerDay = minutes > 0 ? WorkoutPlanEngine.exercisesForMinutes(minutes, level, profile.normalizedGoal) : 0;
      final injuries = [for (final id in injuryIds) injuryLabel(id, ar: false)];
      final prompt = GeminiWorkoutService.buildPrompt(
        level: level,
        days: days,
        splitType: split,
        candidates: cands,
        profile: profile,
        maxPerDay: maxPerDay,
        focusMuscles: focus,
        sessionMinutes: minutes,
        yearsTraining: years,
        sleepBucket: sleep,
        injuries: injuries,
      );
      made++;
      sink.writeln(jsonEncode({
        'id': 'p${made.toString().padLeft(5, '0')}',
        'prompt': prompt,
        'level': level,
        'goal': profile.normalizedGoal,
        'days': days,
        'split': split,
        'week': [for (final d in WorkoutPlanEngine.weekForSplit(days, split)) d.join(' + ')],
        'max_per_day': maxPerDay,
        'focus': focus,
        'caution': profile.cautionMuscles.toList(),
        'low_recovery': lowRecovery,
        'place': place,
        'cands': [
          for (var i = 0; i < safe.length; i++)
            {
              'n': i,
              'name': cleanExerciseName(safe[i].exercise.name),
              'target': safe[i].exercise.targetMuscleGroup,
              'group': safe[i].muscle,
              'compound': safe[i].exercise.mechanics.trim().toLowerCase() == 'compound',
              'equip': safe[i].exercise.equipmentRequired,
              'liked': liked.contains(safe[i].exercise.name.toLowerCase()),
            }
        ],
      }));
    }
    await sink.flush();
    await sink.close();
    print('wrote $made prompts to $out');
  }, timeout: Timeout.none);
}
