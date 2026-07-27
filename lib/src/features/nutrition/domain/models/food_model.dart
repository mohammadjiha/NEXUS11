import 'dart:convert';

class FoodModel {
  final String id;
  final String name;
  final String?
  nameAr; // Arabic name (optional — populated via admin upload script)
  final String emoji;
  final String servingSize;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double fiber;
  final double gymScore;
  final List<String> tags;
  final bool isHighGymScore; // To quickly identify top picks

  /// How many servings of this food the user logged. The stored
  /// calories/protein/carbs/fat/fiber are PER ONE serving; multiply by
  /// [servings] for the actual logged amount (see total* getters below).
  final double servings;

  const FoodModel({
    required this.id,
    required this.name,
    this.nameAr,
    required this.emoji,
    required this.servingSize,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.fiber,
    required this.gymScore,
    required this.tags,
    this.servings = 1.0,
  }) : isHighGymScore = gymScore >= 8.0;

  // Actual logged macros = per-serving value × servings.
  double get totalCalories => calories * servings;
  double get totalProtein => protein * servings;
  double get totalCarbs => carbs * servings;
  double get totalFat => fat * servings;
  double get totalFiber => fiber * servings;

  /// Grams in ONE base serving, parsed from [servingSize] strings like
  /// "100g", "1 cup (75g)", "1 scoop (30 g)". Falls back to 100g when the
  /// label carries no gram figure. Used to convert a user-entered weight
  /// into a [servings] multiplier so macros scale by grams.
  double get baseGrams {
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*g', caseSensitive: false)
        .firstMatch(servingSize);
    if (m != null) return double.tryParse(m.group(1)!) ?? 100.0;
    return 100.0;
  }

  /// The logged weight in grams (servings × the base serving's grams).
  double get grams => servings * baseGrams;

  FoodModel copyWith({double? servings}) => FoodModel(
    id: id,
    name: name,
    nameAr: nameAr,
    emoji: emoji,
    servingSize: servingSize,
    calories: calories,
    protein: protein,
    carbs: carbs,
    fat: fat,
    fiber: fiber,
    gymScore: gymScore,
    tags: tags,
    servings: servings ?? this.servings,
  );

  factory FoodModel.fromMap(String id, Map<String, dynamic> map) {
    return FoodModel(
      id: id,
      name: map['name'] as String? ?? '',
      nameAr: map['nameAr'] as String?,
      emoji: map['emoji'] as String? ?? '🍽️',
      servingSize: map['servingSize'] as String? ?? '100g', // Default serving
      servings: (map['servings'] as num?)?.toDouble() ?? 1.0,
      calories: (map['calories'] as num?)?.toDouble() ?? 0.0,
      protein: (map['protein'] as num?)?.toDouble() ?? 0.0,
      carbs: (map['carbs'] as num?)?.toDouble() ?? 0.0,
      fat: (map['fat'] as num?)?.toDouble() ?? 0.0,
      fiber: (map['fiber'] as num?)?.toDouble() ?? 0.0,
      gymScore: (map['gymScore'] as num?)?.toDouble() ?? 0.0,
      tags:
          (map['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
          (map['namePrefixes'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }

  factory FoodModel.fromJson(String source) {
    final map = json.decode(source);
    return FoodModel.fromMap(map['id'] as String? ?? '', map);
  }

  String toJson() => json.encode(toMap());

  /// Returns the display name for the given locale code ('ar' or 'en').
  String localizedName(String locale) {
    if (locale == 'ar' && nameAr != null && nameAr!.trim().isNotEmpty) {
      return nameAr!;
    }
    return name;
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    if (nameAr != null) 'nameAr': nameAr,
    'emoji': emoji,
    'servingSize': servingSize,
    'servings': servings,
    'calories': calories,
    'protein': protein,
    'carbs': carbs,
    'fat': fat,
    'fiber': fiber,
    'gymScore': gymScore,
    'tags': tags,
  };
}
