import 'dart:convert';

/// A ready-made amount the player can pick instead of typing grams
/// (small / medium / large plate, 1 roll, 3 rolls...).
class FoodPortion {
  final String label;
  final String labelAr;
  final double grams;

  const FoodPortion({
    required this.label,
    required this.labelAr,
    required this.grams,
  });

  String localizedLabel(String locale) =>
      locale == 'ar' && labelAr.isNotEmpty ? labelAr : label;

  factory FoodPortion.fromMap(Map<String, dynamic> map) => FoodPortion(
    label: map['label'] as String? ?? '',
    labelAr: map['labelAr'] as String? ?? '',
    grams: (map['grams'] as num?)?.toDouble() ?? 0.0,
  );

  Map<String, dynamic> toMap() => {
    'label': label,
    'labelAr': labelAr,
    'grams': grams,
  };
}

/// One ingredient of a home dish. Macros are PER 100 g of the ingredient;
/// [grams] is how much of it goes into one serving of the dish.
class RecipeIngredient {
  final String name;
  final String nameAr;
  final double grams;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final double fiber;

  const RecipeIngredient({
    required this.name,
    required this.nameAr,
    required this.grams,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.fiber,
  });

  String localizedName(String locale) =>
      locale == 'ar' && nameAr.isNotEmpty ? nameAr : name;

  double get totalCalories => calories * grams / 100;
  double get totalProtein => protein * grams / 100;
  double get totalCarbs => carbs * grams / 100;
  double get totalFat => fat * grams / 100;
  double get totalFiber => fiber * grams / 100;

  RecipeIngredient withGrams(double value) => RecipeIngredient(
    name: name,
    nameAr: nameAr,
    grams: value,
    calories: calories,
    protein: protein,
    carbs: carbs,
    fat: fat,
    fiber: fiber,
  );

  factory RecipeIngredient.fromMap(Map<String, dynamic> map) =>
      RecipeIngredient(
        name: map['name'] as String? ?? '',
        nameAr: map['nameAr'] as String? ?? '',
        grams: (map['grams'] as num?)?.toDouble() ?? 0.0,
        calories: (map['calories'] as num?)?.toDouble() ?? 0.0,
        protein: (map['protein'] as num?)?.toDouble() ?? 0.0,
        carbs: (map['carbs'] as num?)?.toDouble() ?? 0.0,
        fat: (map['fat'] as num?)?.toDouble() ?? 0.0,
        fiber: (map['fiber'] as num?)?.toDouble() ?? 0.0,
      );

  Map<String, dynamic> toMap() => {
    'name': name,
    'nameAr': nameAr,
    'grams': grams,
    'calories': calories,
    'protein': protein,
    'carbs': carbs,
    'fat': fat,
    'fiber': fiber,
  };
}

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

  /// Foods that look alike but differ in macros (raw vs cooked rice, grilled
  /// vs fried chicken...) share a group, so the picker can offer the others.
  final String? variantGroup;

  /// Ready-made amounts (plate sizes, rolls). Empty for most foods.
  final List<FoodPortion> portions;

  /// Ingredients of a home dish, summing to one serving. When present the
  /// player can log the dish by changing each ingredient's grams.
  final List<RecipeIngredient> recipe;

  /// Main browse section (a key of `FoodCategories.all`, e.g. 'grains').
  final String? category;

  /// Finer shelf inside [category] ("Rice" / "رز").
  final String? subcategory;
  final String? subcategoryAr;

  /// Many-per-food filters, each `<kind>:<value>` — meal:breakfast,
  /// prep:fried, trait:high_protein, allergen:dairy, source:home...
  final List<String> filterTags;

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
    this.variantGroup,
    this.portions = const [],
    this.recipe = const [],
    this.category,
    this.subcategory,
    this.subcategoryAr,
    this.filterTags = const [],
  }) : isHighGymScore = gymScore >= 8.0;

  /// True when tapping the food should open the "which one / how much" sheet
  /// rather than adding it straight away.
  bool get needsSetup =>
      variantGroup != null || portions.isNotEmpty || recipe.isNotEmpty;

  /// A copy of this dish made from the player's own ingredient amounts: one
  /// serving is exactly the edited plate, and its macros are the sum of the
  /// ingredients. Ingredients set to 0 g are dropped.
  FoodModel fromIngredients(List<RecipeIngredient> ingredients, {String? id}) {
    final used = ingredients.where((i) => i.grams > 0).toList();
    double sum(double Function(RecipeIngredient) pick) =>
        used.fold(0.0, (a, i) => a + pick(i));
    final grams = sum((i) => i.grams);
    return FoodModel(
      id: id ?? '${this.id}__mine_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      nameAr: nameAr,
      emoji: emoji,
      servingSize: '${grams.round()}g',
      calories: sum((i) => i.totalCalories),
      protein: sum((i) => i.totalProtein),
      carbs: sum((i) => i.totalCarbs),
      fat: sum((i) => i.totalFat),
      fiber: sum((i) => i.totalFiber),
      gymScore: gymScore,
      tags: tags,
      variantGroup: variantGroup,
      recipe: used,
      category: category,
      subcategory: subcategory,
      subcategoryAr: subcategoryAr,
      filterTags: filterTags,
    );
  }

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
    final m = RegExp(
      r'(\d+(?:\.\d+)?)\s*g',
      caseSensitive: false,
    ).firstMatch(servingSize);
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
    variantGroup: variantGroup,
    portions: portions,
    recipe: recipe,
    category: category,
    subcategory: subcategory,
    subcategoryAr: subcategoryAr,
    filterTags: filterTags,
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
      variantGroup: map['variantGroup'] as String?,
      portions: _list(map['portions'], FoodPortion.fromMap),
      recipe: _list(map['recipe'], RecipeIngredient.fromMap),
      category: map['category'] as String?,
      subcategory: map['subcategory'] as String?,
      subcategoryAr: map['subcategoryAr'] as String?,
      filterTags:
          (map['filterTags'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }

  static List<T> _list<T>(dynamic raw, T Function(Map<String, dynamic>) parse) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map((m) => parse(Map<String, dynamic>.from(m)))
        .toList();
  }

  factory FoodModel.fromJson(String source) {
    final map = json.decode(source) as Map<String, dynamic>;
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
    if (variantGroup != null) 'variantGroup': variantGroup,
    if (portions.isNotEmpty)
      'portions': portions.map((p) => p.toMap()).toList(),
    if (recipe.isNotEmpty) 'recipe': recipe.map((i) => i.toMap()).toList(),
    if (category != null) 'category': category,
    if (subcategory != null) 'subcategory': subcategory,
    if (subcategoryAr != null) 'subcategoryAr': subcategoryAr,
    if (filterTags.isNotEmpty) 'filterTags': filterTags,
  };

  /// The shelf name in the given locale ('ar' or 'en'), or null.
  String? localizedSubcategory(String locale) =>
      locale == 'ar' && (subcategoryAr ?? '').isNotEmpty
      ? subcategoryAr
      : subcategory;
}
