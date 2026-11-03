import 'food_model.dart';

/// Macros per 100 g.
class Per100 {
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double fiber;

  const Per100({
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.fiber = 0,
  });

  static double _n(Object? v) => v is num ? v.toDouble() : 0.0;

  factory Per100.fromMap(Map<String, dynamic>? m) => Per100(
        calories: _n(m?['calories']),
        protein: _n(m?['protein'] ?? m?['protein_g']),
        carbs: _n(m?['carbs'] ?? m?['carbs_g']),
        fat: _n(m?['fat'] ?? m?['fat_g']),
        fiber: _n(m?['fiber'] ?? m?['fiber_g']),
      );

  /// From a database food, whose macros are per one [FoodModel.servingSize].
  factory Per100.ofFood(FoodModel f) {
    final k = 100 / scanBaseGrams(f.servingSize);
    return Per100(
      calories: f.calories * k,
      protein: f.protein * k,
      carbs: f.carbs * k,
      fat: f.fat * k,
      fiber: f.fiber * k,
    );
  }

  Map<String, dynamic> toMap() => {
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
        'fiber': fiber,
      };
}

/// Grams in one serving label ("1 plate (500g)", "1 cup (240ml)"). Same rule
/// as the server's food_photo.js: ml counts as g, no figure means 100 g.
double scanBaseGrams(String servingSize) {
  final m = RegExp(r'(\d+(?:\.\d+)?)\s*(g|ml)\b', caseSensitive: false)
      .firstMatch(servingSize);
  final g = m == null ? null : double.tryParse(m.group(1)!);
  return g != null && g > 0 ? g : 100.0;
}

/// Where an item's macros came from.
enum ScanSource {
  /// NEXUS's own food database — the accurate case.
  db,

  /// The model's own estimate (the database has no such food).
  ai,

  /// The player picked the food themselves.
  user,
}

/// One food on the photographed plate.
class ScannedFoodItem {
  final String? foodId;
  final ScanSource source;
  final String nameEn;
  final String nameAr;

  /// What the model said it saw, before matching it to the database.
  final String seenAs;
  final String emoji;
  final double grams;
  final double? gramsLow;
  final double? gramsHigh;
  final double confidence;
  final Per100 per100;
  final List<FoodPortion> portions;

  const ScannedFoodItem({
    required this.foodId,
    required this.source,
    required this.nameEn,
    required this.nameAr,
    required this.seenAs,
    required this.emoji,
    required this.grams,
    required this.per100,
    this.gramsLow,
    this.gramsHigh,
    this.confidence = 0.5,
    this.portions = const [],
  });

  factory ScannedFoodItem.fromMap(Map<String, dynamic> m) {
    double? d(Object? v) => v is num ? v.toDouble() : null;
    final src = switch (m['source']) {
      'db' => ScanSource.db,
      'user' => ScanSource.user,
      _ => ScanSource.ai,
    };
    return ScannedFoodItem(
      foodId: m['foodId'] as String?,
      source: src,
      nameEn: (m['nameEn'] as String?) ?? '',
      nameAr: (m['nameAr'] as String?) ?? '',
      seenAs: (m['seenAs'] as String?) ?? '',
      emoji: (m['emoji'] as String?) ?? '🍽️',
      grams: d(m['grams']) ?? 100,
      gramsLow: d(m['gramsLow']),
      gramsHigh: d(m['gramsHigh']),
      confidence: d(m['confidence']) ?? 0.5,
      per100: Per100.fromMap(m['per100'] as Map<String, dynamic>?),
      portions: (m['portions'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(FoodPortion.fromMap)
          .where((p) => p.grams > 0)
          .toList(),
    );
  }

  /// The player swapped this item for a food they picked from the database.
  /// The grams the photo showed are kept.
  factory ScannedFoodItem.fromFood(FoodModel f, {required double grams}) =>
      ScannedFoodItem(
        foodId: f.id,
        source: ScanSource.user,
        nameEn: f.name,
        nameAr: f.nameAr ?? '',
        seenAs: '',
        emoji: f.emoji,
        grams: grams,
        confidence: 1,
        per100: Per100.ofFood(f),
        portions: f.portions,
      );

  String name(String locale) =>
      locale == 'ar' && nameAr.isNotEmpty ? nameAr : (nameEn.isNotEmpty ? nameEn : nameAr);

  double get calories => per100.calories * grams / 100;
  double get protein => per100.protein * grams / 100;
  double get carbs => per100.carbs * grams / 100;
  double get fat => per100.fat * grams / 100;
  double get fiber => per100.fiber * grams / 100;

  ScannedFoodItem withGrams(double g) => ScannedFoodItem(
        foodId: foodId,
        source: source,
        nameEn: nameEn,
        nameAr: nameAr,
        seenAs: seenAs,
        emoji: emoji,
        grams: g.clamp(1, 2500).toDouble(),
        gramsLow: gramsLow,
        gramsHigh: gramsHigh,
        confidence: confidence,
        per100: per100,
        portions: portions,
      );

  Map<String, dynamic> toMap() => {
        'foodId': foodId,
        'source': source.name,
        'nameEn': nameEn,
        'nameAr': nameAr,
        'seenAs': seenAs,
        'grams': grams,
        'confidence': confidence,
        'per100': per100.toMap(),
      };
}

/// The whole plate.
class MealScan {
  final List<ScannedFoodItem> items;

  const MealScan(this.items);

  bool get isEmpty => items.isEmpty;
  double get grams => items.fold(0, (s, i) => s + i.grams);
  double get calories => items.fold(0, (s, i) => s + i.calories);
  double get protein => items.fold(0, (s, i) => s + i.protein);
  double get carbs => items.fold(0, (s, i) => s + i.carbs);
  double get fat => items.fold(0, (s, i) => s + i.fat);
  double get fiber => items.fold(0, (s, i) => s + i.fiber);

  /// The plate as one loggable food: macros per 100 g of the whole plate and
  /// [FoodModel.servings] set to its weight, so the logged totals equal the
  /// plate's totals and changing the grams later still scales correctly.
  FoodModel toFoodModel(String locale, {required String fallbackName}) {
    final g = grams <= 0 ? 100.0 : grams;
    final k = 100 / g;
    final single = items.length == 1 ? items.first : null;
    final en = items.map((i) => i.nameEn.isNotEmpty ? i.nameEn : i.nameAr).join(' + ');
    final ar = items.map((i) => i.nameAr.isNotEmpty ? i.nameAr : i.nameEn).join(' + ');
    return FoodModel(
      id: single?.foodId != null
          ? '${single!.foodId}_scan_${DateTime.now().millisecondsSinceEpoch}'
          : 'ai_${DateTime.now().millisecondsSinceEpoch}',
      name: en.isNotEmpty ? en : fallbackName,
      nameAr: ar.isNotEmpty ? ar : null,
      emoji: single?.emoji ?? '📸',
      servingSize: '100g',
      calories: calories * k,
      protein: protein * k,
      carbs: carbs * k,
      fat: fat * k,
      fiber: fiber * k,
      gymScore: 7.5,
      tags: const ['custom', 'ai_scanned'],
      servings: g / 100,
    );
  }
}
