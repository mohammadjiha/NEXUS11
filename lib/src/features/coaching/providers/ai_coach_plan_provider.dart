import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/providers/locale_provider.dart';
import '../../auth/data/auth_repository.dart';
import '../../profile/providers/body_metrics_provider.dart';
import '../domain/models/ai_coach_plan.dart';
import '../services/ai_coach_service.dart';

final aiCoachPlanProvider = AsyncNotifierProvider<AiCoachPlanNotifier, AICoachPlan?>(() {
  return AiCoachPlanNotifier();
});

class AiCoachPlanNotifier extends AsyncNotifier<AICoachPlan?> {
  @override
  Future<AICoachPlan?> build() async {
    return _loadOrGeneratePlan();
  }

  // Cache key includes the language so switching the app's language always
  // triggers a fresh (correctly-worded) plan instead of showing yesterday's
  // plan in the other language.
  String _cacheKey(String languageCode) {
    final dateStr = DateTime.now().toIso8601String().split('T').first;
    return 'ai_coach_plan_${dateStr}_$languageCode';
  }

  Future<AICoachPlan?> _loadOrGeneratePlan() async {
    // 1. Check local cache first
    try {
      final languageCode = ref.read(localeProvider).languageCode;
      final prefs = await SharedPreferences.getInstance();
      final cachedStr = prefs.getString(_cacheKey(languageCode));
      if (cachedStr != null) {
        return AICoachPlan.fromJson(jsonDecode(cachedStr));
      }
    } catch (e) {
      logIgnoredError(e, 'ai_coach_plan_provider.loadOrGeneratePlan');
    }

    // 2. Generate new plan
    return _generatePlan();
  }

  Future<AICoachPlan?> _generatePlan() async {
    final player = await ref.read(currentUserModelProvider.future);
    final metrics = await ref.read(bodyMetricsProvider.future);
    
    if (player == null) {
      throw Exception('User profile not loaded.');
    }

    final service = ref.read(aiCoachServiceProvider);
    final languageCode = ref.read(localeProvider).languageCode;

    final userData = {
      'weight': metrics.weight > 0 ? metrics.weight : player.weight,
      'height': metrics.height > 0 ? metrics.height : player.height,
      'bodyFat': metrics.bodyFat > 0 ? metrics.bodyFat : player.bodyFat,
      'muscleMass': metrics.muscleMass,
      'fatFreeMass': metrics.fatFreeMass,
      'bodyWater': metrics.water,
      'bmr': metrics.bmr,
      'metabolicAge': metrics.metabolicAge,
      'age': metrics.age,
      'gender': metrics.gender.isNotEmpty ? metrics.gender : player.gender,
      'goal': player.goal,
      'fitnessLevel': player.fitnessLevel,
      'trainingMode': player.trainingMode,
    };

    final plan = await service.generateNutritionPlan(
      userData,
      languageCode: languageCode,
    );

    if (plan != null) {
      await _saveToCache(plan, languageCode);
    }
    return plan;
  }

  Future<void> refreshPlan() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final newPlan = await _generatePlan();
      return newPlan;
    });
  }

  Future<void> updateMealTime(int mealIndex, String newTime) async {
    if (state.value == null) return;
    final currentPlan = state.value!;
    
    // Create a new copy of the meals list with the updated time
    final updatedMeals = List<AIPlanMeal>.from(currentPlan.meals);
    final oldMeal = updatedMeals[mealIndex];
    updatedMeals[mealIndex] = AIPlanMeal(
      icon: oldMeal.icon,
      name: oldMeal.name,
      time: newTime,
      totalCalories: oldMeal.totalCalories,
      protein: oldMeal.protein,
      carbs: oldMeal.carbs,
      fat: oldMeal.fat,
      foods: oldMeal.foods,
      isEaten: oldMeal.isEaten,
    );

    // Create a new copy of the plan
    final updatedPlan = AICoachPlan(
      summary: currentPlan.summary,
      totalCalories: currentPlan.totalCalories,
      caloriesBurned: currentPlan.caloriesBurned,
      calorieDeficit: currentPlan.calorieDeficit,
      waterLiters: currentPlan.waterLiters,
      workoutFocus: currentPlan.workoutFocus,
      protein: currentPlan.protein,
      carbs: currentPlan.carbs,
      fat: currentPlan.fat,
      meals: updatedMeals,
    );

    // Update state
    state = AsyncValue.data(updatedPlan);

    // Save to cache
    await _saveToCache(updatedPlan);
  }

  /// Ticks a meal as one — only used for a meal that came without a food
  /// list. Meals with foods are ticked food by food ([toggleFoodEaten]).
  Future<void> toggleMealEaten(int mealIndex) async {
    final currentPlan = state.value;
    if (currentPlan == null) return;
    final updatedMeals = List<AIPlanMeal>.from(currentPlan.meals);
    final old = updatedMeals[mealIndex];
    final eaten = !old.isEaten;
    updatedMeals[mealIndex] = _copyMeal(
      old,
      foods: old.foods.map((f) => f.copyWith(isEaten: eaten)).toList(),
      isEaten: eaten,
    );
    await _commitMeals(currentPlan, updatedMeals);
  }

  /// Ticks one food in a meal. The meal counts as eaten once all of its foods
  /// are, which keeps older readers of `isEaten` meaningful.
  Future<void> toggleFoodEaten(int mealIndex, int foodIndex) async {
    final currentPlan = state.value;
    if (currentPlan == null) return;
    final updatedMeals = List<AIPlanMeal>.from(currentPlan.meals);
    final old = updatedMeals[mealIndex];
    if (foodIndex < 0 || foodIndex >= old.foods.length) return;
    final foods = List<AIPlanFood>.from(old.foods);
    foods[foodIndex] = foods[foodIndex].copyWith(isEaten: !foods[foodIndex].isEaten);
    updatedMeals[mealIndex] = _copyMeal(
      old,
      foods: foods,
      isEaten: foods.every((f) => f.isEaten),
    );
    await _commitMeals(currentPlan, updatedMeals);
  }

  AIPlanMeal _copyMeal(AIPlanMeal m, {required List<AIPlanFood> foods, required bool isEaten}) {
    return AIPlanMeal(
      icon: m.icon,
      name: m.name,
      time: m.time,
      totalCalories: m.totalCalories,
      protein: m.protein,
      carbs: m.carbs,
      fat: m.fat,
      foods: foods,
      isEaten: isEaten,
    );
  }

  /// Recomputes the day's eaten macros from the ticked foods and saves.
  Future<void> _commitMeals(AICoachPlan currentPlan, List<AIPlanMeal> updatedMeals) async {
    int currentProtein = 0;
    int currentCarbs = 0;
    int currentFat = 0;
    for (final m in updatedMeals) {
      currentProtein += m.eatenProtein;
      currentCarbs += m.eatenCarbs;
      currentFat += m.eatenFat;
    }

    final updatedPlan = AICoachPlan(
      summary: currentPlan.summary,
      totalCalories: currentPlan.totalCalories,
      caloriesBurned: currentPlan.caloriesBurned,
      calorieDeficit: currentPlan.calorieDeficit,
      waterLiters: currentPlan.waterLiters,
      workoutFocus: currentPlan.workoutFocus,
      protein: AIMacroTarget(target: currentPlan.protein.target, current: currentProtein),
      carbs: AIMacroTarget(target: currentPlan.carbs.target, current: currentCarbs),
      fat: AIMacroTarget(target: currentPlan.fat.target, current: currentFat),
      meals: updatedMeals,
    );

    state = AsyncValue.data(updatedPlan);
    await _saveToCache(updatedPlan);
  }

  Future<void> syncProgressToCloud() async {
    final player = await ref.read(currentUserModelProvider.future);
    if (player == null || state.value == null) return;
    
    final plan = state.value!;
    final dateStr = DateTime.now().toIso8601String().split('T').first;
    
    try {
      // Batched with a lastActivityLogAt bump so firestore.rules'
      // activityLogCooldownPassed() can rate-limit daily_nutrition creates
      // (see firestore.rules daily_nutrition create rule).
      final firestore = FirebaseFirestore.instance;
      final batch = firestore.batch();
      batch.set(
        firestore
            .collection('users')
            .doc(player.uid)
            .collection('daily_nutrition')
            .doc(dateStr),
        {
          'date': dateStr,
          'proteinTarget': plan.protein.target,
          'proteinCurrent': plan.protein.current,
          'carbsTarget': plan.carbs.target,
          'carbsCurrent': plan.carbs.current,
          'fatTarget': plan.fat.target,
          'fatCurrent': plan.fat.current,
          'totalCaloriesTarget': plan.totalCalories,
          'workoutFocus': plan.workoutFocus,
          'syncedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      batch.set(
        firestore.collection('users').doc(player.uid),
        {'lastActivityLogAt': FieldValue.serverTimestamp()},
        SetOptions(merge: true),
      );
      await batch.commit();
    } catch (e) {
      // Handle error
    }
  }

  Future<void> _saveToCache(AICoachPlan plan, [String? languageCode]) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lang = languageCode ?? ref.read(localeProvider).languageCode;
      final jsonPlan = {
        'summary': plan.summary,
        'totalCalories': plan.totalCalories,
        'caloriesBurned': plan.caloriesBurned,
        'calorieDeficit': plan.calorieDeficit,
        'waterLiters': plan.waterLiters,
        'workoutFocus': plan.workoutFocus,
        'macros': {
          'protein': {'target': plan.protein.target, 'current': plan.protein.current},
          'carbs': {'target': plan.carbs.target, 'current': plan.carbs.current},
          'fat': {'target': plan.fat.target, 'current': plan.fat.current},
        },
        'meals': plan.meals.map((m) => m.toJson()).toList(),
      };
      await prefs.setString(_cacheKey(lang), jsonEncode(jsonPlan));
    } catch (e) {
      logIgnoredError(e, 'ai_coach_plan_provider.saveToCache');
    }
  }
}