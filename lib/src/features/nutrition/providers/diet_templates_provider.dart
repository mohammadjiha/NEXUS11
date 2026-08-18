import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/diet_template_model.dart';

final dietTemplatesProvider = FutureProvider<List<DietTemplateModel>>((
  ref,
) async {
  // Parsed once per app session instead of on every rebuild of any screen that
  // watches it — the file is static, so re-reading it is pure waste.
  ref.keepAlive();

  try {
    final String content = await rootBundle.loadString(
      'assets/90_detailed_diet_plans.json',
    );
    if (content.isEmpty) return [];

    // ~294 KB. Small next to all_exercises.json, but still enough to drop
    // frames when decoded on the UI isolate — and it lands while the nutrition
    // screen is animating in, which is exactly when a stutter is noticed.
    return await compute(_parseDietTemplates, content);
  } catch (e) {
    debugPrint('Error fetching local diet templates: $e');
    return [];
  }
});

/// Runs on a background isolate — must stay top-level and self-contained.
List<DietTemplateModel> _parseDietTemplates(String rawJson) {
  final List<dynamic> jsonList = jsonDecode(rawJson) as List<dynamic>;
  return jsonList
      .map((e) => DietTemplateModel.fromJson(e as Map<String, dynamic>))
      .toList();
}
