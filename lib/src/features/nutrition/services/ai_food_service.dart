import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';

import '../../../core/services/gemini_proxy_service.dart';
import '../domain/models/meal_scan.dart';

final aiFoodServiceProvider = Provider<AIFoodService>((ref) {
  return AIFoodService();
});

/// Analyzes food images via the secure server-side Gemini proxy. The API key
/// never reaches the client.
class AIFoodService {
  /// The plate in [imageBytes] as separate items, each matched to NEXUS's
  /// food database with grams (server: `analyzeFoodPhoto`). [hint] is what
  /// the player says is on the plate, for a second, better-informed try.
  ///
  /// Returns an empty [MealScan] when the photo shows no food. Falls back to
  /// the older one-guess path when the server function isn't deployed yet.
  Future<MealScan> analyzeMeal(
    Uint8List imageBytes, {
    String languageCode = 'en',
    String hint = '',
  }) async {
    try {
      final res = await GeminiProxy.callJson('analyzeFoodPhoto', {
        'imageBase64': base64Encode(imageBytes),
        'mimeType': 'image/jpeg',
        'lang': languageCode,
        if (hint.trim().isNotEmpty) 'hint': hint.trim(),
      });
      final items = (res['items'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ScannedFoodItem.fromMap)
          .where((i) => i.grams > 0)
          .toList();
      return MealScan(items);
    } on AiFunctionMissing {
      final old = await analyzeFoodImage(imageBytes, languageCode: languageCode);
      if (old == null || old.containsKey('error')) return const MealScan([]);
      final name = (old['food_name'] ?? '').toString();
      final grams = old['estimated_weight_g'];
      return MealScan([
        ScannedFoodItem(
          foodId: null,
          nameEn: languageCode == 'ar' ? '' : name,
          nameAr: languageCode == 'ar' ? name : '',
          seenAs: name,
          emoji: '🍽️',
          grams: grams is num && grams > 0 ? grams.toDouble() : 100,
          per100: Per100.fromMap(old['per_100g'] as Map<String, dynamic>?),
        ),
      ]);
    }
  }

  Future<Map<String, dynamic>?> analyzeFoodImage(
    Uint8List imageBytes, {
    String languageCode = 'en',
  }) async {
    // When the app is in Arabic, the human-readable "food_name" must come back
    // in Arabic. Numbers/units and JSON keys always stay as specified.
    final bool ar = languageCode == 'ar';
    final String foodNameNote =
        ar ? 'Name of the food in Arabic (العربية)' : 'Name of the food in English';
    final String langDirective = ar
        ? '\n\nLANGUAGE INSTRUCTION: The user\'s app is set to Arabic. Write the '
            '"food_name" VALUE in natural Arabic (العربية). Keep every JSON key '
            'and all numeric values exactly as specified.'
        : '';
    final prompt = '''
You are an expert nutritionist. Analyze this image of food.
Identify the food and estimate its nutritional values.
If there are reference objects in the image, use them to estimate the total weight in grams.
Provide the output strictly in the following JSON format without markdown wrapping:
{
  "food_name": "$foodNameNote",
  "estimated_weight_g": 250,
  "per_100g": {
    "calories": 150,
    "protein_g": 10.5,
    "carbs_g": 20.0,
    "fat_g": 5.0
  },
  "total_estimated": {
    "calories": 375,
    "protein_g": 26.25,
    "carbs_g": 50.0,
    "fat_g": 12.5
  }
}
If it is not food, return an error JSON: {"error": "No food detected"}$langDirective''';

    try {
      final text = await GeminiProxy.generate(
        prompt: prompt,
        fileBytes: imageBytes,
        mimeType: 'image/jpeg',
        jsonOnly: true,
      );
      if (text.isNotEmpty) {
        final cleaned =
            text.replaceAll('```json', '').replaceAll('```', '').trim();
        return jsonDecode(cleaned) as Map<String, dynamic>;
      }
    } on AiServiceException {
      // Already a clean, user-presentable message — don't bury it inside
      // "Exception: Failed to analyze image: ...", which is what put a raw
      // Dart stack trace in front of end users.
      rethrow;
    } catch (e) {
      throw AiServiceException(
        L.t("Couldn't analyze the photo. Please try again.", 'تعذّر تحليل الصورة. حاول مرة أخرى.'),
        retryable: true,
      );
    }
    return null;
  }

  /// Reads the printed Nutrition-Facts label on a packaged product (photo of
  /// the "القيمة الغذائية" table on the box/can) and extracts the values —
  /// used when a scanned barcode isn't found in any database. Returns
  /// {name, calories, protein, carbs, fat} PER 100g, or null / {'error':..}.
  Future<Map<String, dynamic>?> readNutritionLabel(
    Uint8List imageBytes, {
    String languageCode = 'en',
  }) async {
    final bool ar = languageCode == 'ar';
    final langDirective = ar
        ? '\n\nLANGUAGE: write the "name" VALUE in Arabic. Keep JSON keys and '
            'numbers exactly as specified.'
        : '';
    final prompt = '''
You are reading the printed Nutrition Facts / "القيمة الغذائية" label on a packaged food product.
Extract the values PER 100g (or per 100ml). If the label only lists "per serving", convert to per 100g using the serving size shown. Read the numbers exactly from the label — do NOT guess if the label is unreadable.

Return STRICT JSON only, no markdown:
{
  "name": "product name if visible, else best guess of the food",
  "calories": 250,
  "protein": 12.0,
  "carbs": 30.0,
  "fat": 8.0
}
If you cannot read a nutrition label in the image, return: {"error": "No label detected"}$langDirective''';

    try {
      final text = await GeminiProxy.generate(
        prompt: prompt,
        fileBytes: imageBytes,
        mimeType: 'image/jpeg',
        jsonOnly: true,
      );
      if (text.isEmpty) return null;
      final cleaned =
          text.replaceAll('```json', '').replaceAll('```', '').trim();
      return jsonDecode(cleaned) as Map<String, dynamic>;
    } on AiServiceException {
      rethrow; // Already user-presentable.
    } catch (e) {
      throw AiServiceException(
        L.t("Couldn't read the nutrition label. Please try again.", 'تعذّر قراءة الملصق الغذائي. حاول مرة أخرى.'),
        retryable: true,
      );
    }
  }
}
