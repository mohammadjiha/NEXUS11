import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/locale_provider.dart';
import '../domain/models/meal_scan.dart';
import '../services/ai_food_service.dart';

final aiFoodScanStateProvider =
    AsyncNotifierProvider<AIFoodScanNotifier, MealScan?>(() {
  return AIFoodScanNotifier();
});

class AIFoodScanNotifier extends AsyncNotifier<MealScan?> {
  @override
  Future<MealScan?> build() async {
    return null;
  }

  /// [hint] is what the player says is on the plate ("منسف", "2 falafel
  /// sandwiches"), sent on a re-analysis so the model stops guessing the dish.
  Future<void> scanImage(Uint8List imageBytes, {String hint = ''}) async {
    state = const AsyncValue.loading();
    try {
      final service = ref.read(aiFoodServiceProvider);
      final result = await service.analyzeMeal(
        imageBytes,
        languageCode: ref.read(localeProvider).languageCode,
        hint: hint,
      );
      state = AsyncValue.data(result);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  void reset() {
    state = const AsyncValue.data(null);
  }
}
