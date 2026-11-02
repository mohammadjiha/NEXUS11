import 'package:flutter/material.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import 'models/food_model.dart';

/// One main browse section of the food library. [key] matches the
/// `category` field written by tool/categorize_foods.py.
class FoodCategory {
  final String key;
  final String en;
  final String ar;
  final DuoIcon icon;

  const FoodCategory(this.key, this.en, this.ar, this.icon);

  String get label => L.t(en, ar);
}

/// One option inside a filter group, stored on foods as `<group>:<value>`.
class FoodFilterOption {
  final String tag;
  final String en;
  final String ar;

  const FoodFilterOption(this.tag, this.en, this.ar);

  String get label => L.t(en, ar);
}

/// A group of filter options. Inside a group the options are OR-ed (breakfast
/// OR snack); across groups they are AND-ed. An [exclude] group works the
/// other way round: picking "dairy" HIDES every food that contains dairy.
class FoodFilterGroup {
  final String en;
  final String ar;
  final bool exclude;
  final List<FoodFilterOption> options;

  const FoodFilterGroup(this.en, this.ar, this.options, {this.exclude = false});

  String get label => L.t(en, ar);
}

class FoodCategories {
  static const all = <FoodCategory>[
    FoodCategory(
      'grains',
      'Grains & starches',
      'الحبوب والنشويات',
      PhosphorIconsDuotone.bowlFood,
    ),
    FoodCategory(
      'bread',
      'Bread & bakery',
      'الخبز والمخبوزات',
      PhosphorIconsDuotone.bread,
    ),
    FoodCategory(
      'meat',
      'Meat & poultry',
      'اللحوم والدواجن',
      PhosphorIconsDuotone.bowlFood,
    ),
    FoodCategory(
      'seafood',
      'Fish & seafood',
      'السمك والمأكولات البحرية',
      PhosphorIconsDuotone.bowlFood,
    ),
    FoodCategory('eggs', 'Eggs', 'البيض', PhosphorIconsDuotone.egg),
    FoodCategory(
      'legumes',
      'Legumes & plant protein',
      'البقوليات والبروتين النباتي',
      PhosphorIconsDuotone.plant,
    ),
    FoodCategory(
      'dairy',
      'Dairy',
      'الألبان ومشتقاتها',
      PhosphorIconsDuotone.drop,
    ),
    FoodCategory('vegetables', 'Vegetables', 'الخضار', PhosphorIconsDuotone.leaf),
    FoodCategory('fruits', 'Fruits', 'الفواكه', PhosphorIconsDuotone.appleLogo),
    FoodCategory(
      'nuts_fats',
      'Nuts, seeds & fats',
      'المكسرات والبذور والدهون',
      PhosphorIconsDuotone.flowerLotus,
    ),
    FoodCategory(
      'dishes',
      'Dishes & meals',
      'الأطباق والوجبات المركبة',
      PhosphorIconsDuotone.forkKnife,
    ),
    FoodCategory(
      'fastfood',
      'Fast food & restaurants',
      'الوجبات السريعة والمطاعم',
      PhosphorIconsDuotone.hamburger,
    ),
    FoodCategory(
      'sweets',
      'Sweets & snacks',
      'الحلويات والسناكات',
      PhosphorIconsDuotone.cake,
    ),
    FoodCategory('drinks', 'Drinks', 'المشروبات', PhosphorIconsDuotone.coffee),
    FoodCategory(
      'sauces',
      'Sauces & extras',
      'الصلصات والإضافات',
      PhosphorIconsDuotone.cookingPot,
    ),
    FoodCategory(
      'packaged',
      'Packaged & ready',
      'الأطعمة المعلّبة والمغلفة',
      PhosphorIconsDuotone.package,
    ),
  ];

  static FoodCategory? byKey(String? key) {
    for (final c in all) {
      if (c.key == key) return c;
    }
    return null;
  }

  static const groups = <FoodFilterGroup>[
    FoodFilterGroup('Meal time', 'وقت الوجبة', [
      FoodFilterOption('meal:breakfast', 'Breakfast', 'فطور'),
      FoodFilterOption('meal:lunch', 'Lunch', 'غداء'),
      FoodFilterOption('meal:dinner', 'Dinner', 'عشاء'),
      FoodFilterOption('meal:snack', 'Snack', 'سناك'),
    ]),
    FoodFilterGroup('Preparation', 'طريقة التحضير', [
      FoodFilterOption('prep:raw', 'Raw', 'نيّ'),
      FoodFilterOption('prep:boiled', 'Boiled', 'مسلوق'),
      FoodFilterOption('prep:grilled', 'Grilled', 'مشوي'),
      FoodFilterOption('prep:fried', 'Fried', 'مقلي'),
      FoodFilterOption('prep:baked', 'Baked', 'مخبوز'),
    ]),
    FoodFilterGroup('Properties', 'الخصائص', [
      FoodFilterOption('trait:high_protein', 'High protein', 'عالي البروتين'),
      FoodFilterOption('trait:high_fiber', 'High fiber', 'غني بالألياف'),
      FoodFilterOption('trait:vegetarian', 'Vegetarian', 'نباتي'),
      FoodFilterOption('trait:vegan', 'Vegan', 'نباتي صرف'),
    ]),
    FoodFilterGroup(
      'Allergies — hide foods with',
      'حساسية — أخفِ الأكل اللي فيه',
      [
        FoodFilterOption('allergen:dairy', 'Milk', 'حليب'),
        FoodFilterOption('allergen:gluten', 'Gluten', 'جلوتين'),
        FoodFilterOption('allergen:nuts', 'Nuts', 'مكسرات'),
        FoodFilterOption('allergen:egg', 'Egg', 'بيض'),
        FoodFilterOption('allergen:fish', 'Fish', 'سمك'),
        FoodFilterOption('allergen:shellfish', 'Shellfish', 'قشريات'),
        FoodFilterOption('allergen:sesame', 'Sesame', 'سمسم'),
        FoodFilterOption('allergen:soy', 'Soy', 'صويا'),
      ],
      exclude: true,
    ),
    FoodFilterGroup('Source', 'المصدر', [
      FoodFilterOption('source:home', 'Home-made', 'منزلي'),
      FoodFilterOption('source:restaurant', 'Restaurant', 'مطعم'),
      FoodFilterOption('source:brand', 'Branded product', 'منتج بعلامة تجارية'),
    ]),
  ];
}

/// What the player has narrowed the food list to.
@immutable
class FoodFilter {
  final String? category;

  /// Shelf inside [category], matched against [FoodModel.subcategory].
  final String? subcategory;
  final Set<String> tags;

  const FoodFilter({this.category, this.subcategory, this.tags = const {}});

  static const none = FoodFilter();

  bool get isEmpty => category == null && tags.isEmpty;

  /// Include-type tags (everything but allergens). The first one is what the
  /// server can query on when no category is picked.
  List<String> get includeTags =>
      tags.where((t) => !t.startsWith('allergen:')).toList()..sort();

  FoodFilter withCategory(String? key) => FoodFilter(category: key, tags: tags);

  FoodFilter withSubcategory(String? sub) =>
      FoodFilter(category: category, subcategory: sub, tags: tags);

  FoodFilter withTags(Set<String> next) =>
      FoodFilter(category: category, subcategory: subcategory, tags: next);

  bool matches(FoodModel f) {
    if (category != null && f.category != category) return false;
    if (subcategory != null && f.subcategory != subcategory) return false;
    for (final g in FoodCategories.groups) {
      final picked = g.options.map((o) => o.tag).where(tags.contains);
      if (picked.isEmpty) continue;
      final hit = picked.any(f.filterTags.contains);
      if (g.exclude ? hit : !hit) return false;
    }
    return true;
  }

  List<FoodModel> apply(List<FoodModel> foods) =>
      isEmpty && subcategory == null ? foods : foods.where(matches).toList();

  @override
  bool operator ==(Object other) =>
      other is FoodFilter &&
      other.category == category &&
      other.subcategory == subcategory &&
      other.tags.length == tags.length &&
      other.tags.containsAll(tags);

  @override
  int get hashCode =>
      Object.hash(category, subcategory, Object.hashAllUnordered(tags));
}
