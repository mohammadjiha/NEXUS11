import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:nexus/src/core/utils/report_error.dart';

import '../domain/models/food_model.dart';

/// Looks up a scanned product barcode on Open Food Facts (a free, global,
/// crowd-sourced food database that covers most packaged products, including
/// many Middle-East brands) and maps it to the app's [FoodModel] so it renders
/// exactly like any other food (same detail screen, same macros per 100g).
class BarcodeFoodService {
  BarcodeFoodService._();

  /// Returns a [FoodModel] for [barcode]. Looks in the user's OWN saved
  /// products first (so locally-added items like a regional canned food are
  /// instant), then Open Food Facts. Returns null if neither has it — the
  /// caller then offers manual entry.
  static Future<FoodModel?> lookup(String barcode) async {
    final code = barcode.trim();
    if (code.isEmpty) return null;

    // 1. The user's own scanned/added library (covers local products OFF lacks).
    final mine = await _fromMyScanned(code);
    if (mine != null) return mine;

    // 2. Open Food Facts.
    final uri = Uri.parse(
      'https://world.openfoodfacts.org/api/v2/product/$code.json'
      '?fields=product_name,product_name_ar,brands,nutriments,serving_size,image_front_small_url,nutrition_grades',
    );

    try {
      final res = await http.get(
        uri,
        headers: {
          // Open Food Facts asks callers to identify themselves.
          'User-Agent': 'NexusGymApp/1.0 (Flutter)',
        },
      ).timeout(const Duration(seconds: 12));

      if (res.statusCode != 200) return null;
      final data = json.decode(res.body) as Map<String, dynamic>;
      if (data['status'] != 1) return null; // 0 = product not found

      final product = data['product'] as Map<String, dynamic>?;
      if (product == null) return null;
      final food = _toFoodModel(code, product);
      if (food != null) {
        // Fire-and-forget: save into THIS user's own scanned-products library
        // (deduped by the barcode_<code> id), so it shows in their search next
        // time — private to them, not the shared foods collection.
        unawaited(_saveToMyScanned(code, food));
      }
      return food;
    } catch (caught) {
      logIgnoredError(caught, 'nutrition.barcode_food_service');
      return null;
    }
  }

  /// Persists a scanned product into the current user's own
  /// `users/{uid}/scannedFoods` collection with generated search-prefix arrays,
  /// so it becomes searchable by name for THAT user only. Keyed by
  /// `barcode_<code>` so re-scans overwrite instead of duplicating.
  /// Reads a product the user previously saved for this barcode (from OFF or
  /// entered manually), so it resolves instantly next time.
  static Future<FoodModel?> _fromMyScanned(String code) async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return null;
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('scannedFoods')
          .doc('barcode_$code')
          .get();
      final data = doc.data();
      if (data == null) return null;
      return FoodModel.fromMap(doc.id, data);
    } catch (caught) {
      logIgnoredError(caught, 'nutrition.barcode_food_service');
      return null;
    }
  }

  /// Builds a FoodModel from manual input (used when a barcode isn't found in
  /// OFF), saves it to the user's library keyed by the barcode, and returns it.
  static Future<FoodModel> saveManual({
    required String code,
    required String name,
    String? nameAr,
    required double calories,
    required double protein,
    required double carbs,
    required double fat,
    double fiber = 0,
    String servingSize = '100g',
  }) async {
    // gymScore proxy from protein share of calories.
    double gymScore = 5.0;
    if (calories > 0) {
      gymScore = (3 + (protein * 4 / calories) * 12).clamp(1.0, 9.5);
    }
    final food = FoodModel(
      id: 'barcode_$code',
      name: name.trim().isEmpty ? 'Product $code' : name.trim(),
      nameAr: (nameAr != null && nameAr.trim().isNotEmpty) ? nameAr.trim() : null,
      emoji: '📦',
      servingSize: servingSize,
      calories: calories,
      protein: protein,
      carbs: carbs,
      fat: fat,
      fiber: fiber,
      gymScore: double.parse(gymScore.toStringAsFixed(1)),
      tags: const ['barcode', 'packaged', 'manual'],
    );
    await _saveToMyScanned(code, food);
    return food;
  }

  static Future<void> _saveToMyScanned(String code, FoodModel food) async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;
      final map = food.toMap();
      map['namePrefixes'] = _enPrefixes(food.name, food.tags);
      map['namePrefixesAr'] = _arPrefixes(food.nameAr ?? '', food.tags);
      map['source'] = 'barcode';
      map['barcode'] = code;
      map['updatedAt'] = FieldValue.serverTimestamp();
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('scannedFoods')
          .doc('barcode_$code')
          .set(map, SetOptions(merge: true));
    } catch (e) {
      debugPrint('barcode saveToMyScanned skipped: $e');
    }
  }

  static final _enWord = RegExp(r'[a-z]+');
  static final _arWord = RegExp(r'[؀-ۿ]+');

  static List<String> _prefixesFrom(Iterable<String> words) {
    final out = <String>{};
    for (final w in words) {
      if (w.length < 2) continue;
      for (var i = 2; i <= w.length; i++) {
        out.add(w.substring(0, i));
      }
    }
    final list = out.toList()..sort();
    return list;
  }

  static List<String> _enPrefixes(String name, List<String> tags) {
    final words = <String>[
      ..._enWord.allMatches(name.toLowerCase()).map((m) => m.group(0)!),
      for (final t in tags) ..._enWord.allMatches(t.toLowerCase()).map((m) => m.group(0)!),
    ];
    return _prefixesFrom(words);
  }

  static List<String> _arPrefixes(String nameAr, List<String> tags) {
    final words = <String>[
      ..._arWord.allMatches(nameAr).map((m) => m.group(0)!),
      for (final t in tags) ..._arWord.allMatches(t).map((m) => m.group(0)!),
    ];
    return _prefixesFrom(words);
  }

  static FoodModel? _toFoodModel(String code, Map<String, dynamic> p) {
    final nutr = (p['nutriments'] as Map<String, dynamic>?) ?? const {};

    double n(String key) {
      final v = nutr[key];
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? 0.0;
      return 0.0;
    }

    // Energy: prefer kcal; fall back to converting kJ.
    double calories = n('energy-kcal_100g');
    if (calories == 0) {
      final kj = n('energy_100g');
      if (kj > 0) calories = kj / 4.184;
    }

    final protein = n('proteins_100g');
    final carbs = n('carbohydrates_100g');
    final fat = n('fat_100g');
    final fiber = n('fiber_100g');

    // No macros at all → not useful as a food entry.
    if (calories == 0 && protein == 0 && carbs == 0 && fat == 0) return null;

    final name = (p['product_name'] as String?)?.trim();
    final nameAr = (p['product_name_ar'] as String?)?.trim();
    final brand =
        (p['brands'] as String?)?.split(',').first.trim();

    final displayName = [
      if (brand != null && brand.isNotEmpty) brand,
      if (name != null && name.isNotEmpty) name,
    ].join(' — ');

    // Rough gym score from the macro profile (higher protein, lower fat/sugar
    // proxy = better). Purely for sorting/UX; not a nutrition claim.
    double gymScore = 5.0;
    if (calories > 0) {
      final proteinRatio = (protein * 4) / calories; // share of cals from protein
      gymScore = (3 + proteinRatio * 12).clamp(1.0, 9.5);
    }

    return FoodModel(
      id: 'barcode_$code',
      name: displayName.isEmpty ? 'Product $code' : displayName,
      nameAr: (nameAr != null && nameAr.isNotEmpty) ? nameAr : null,
      emoji: '📦',
      servingSize: (p['serving_size'] as String?)?.trim().isNotEmpty ?? false
          ? '${p['serving_size']} · per 100g'
          : '100g',
      calories: double.parse(calories.toStringAsFixed(1)),
      protein: double.parse(protein.toStringAsFixed(1)),
      carbs: double.parse(carbs.toStringAsFixed(1)),
      fat: double.parse(fat.toStringAsFixed(1)),
      fiber: double.parse(fiber.toStringAsFixed(1)),
      gymScore: double.parse(gymScore.toStringAsFixed(1)),
      tags: [
        'barcode',
        'packaged',
        if (brand != null && brand.isNotEmpty) brand.toLowerCase(),
      ],
    );
  }
}
