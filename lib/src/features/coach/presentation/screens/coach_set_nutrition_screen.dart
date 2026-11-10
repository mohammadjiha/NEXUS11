import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../nutrition/data/coach_nutrition_repository.dart';
import '../../../nutrition/domain/models/coach_nutrition_plan.dart';
import '../../../user/models/user_model.dart';
import 'coach_player_nutrition_detail_screen.dart';

part 'coach_set_nutrition_screen/load_existing.dart';
part 'coach_set_nutrition_screen/macro_mini_field.dart';
part 'coach_set_nutrition_screen/food_draft.dart';

class CoachSetNutritionScreen extends ConsumerStatefulWidget {
  final UserModel player;

  const CoachSetNutritionScreen({super.key, required this.player});

  @override
  ConsumerState<CoachSetNutritionScreen> createState() =>
      _CoachSetNutritionScreenState();
}

class _CoachSetNutritionScreenState
    extends ConsumerState<CoachSetNutritionScreen> {
  final _noteCtrl = TextEditingController();

  bool _saving = false;

  bool _loaded = true; // show form immediately

  // Meals list — mutable
  List<_MealDraft> _meals = [];

  @override
  void initState() {
    super.initState();
    _loadExisting();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    for (final m in _meals) {
      m.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playerName =
        '${widget.player.firstName ?? ''} ${widget.player.lastName ?? ''}'.trim();

    return Theme(
      data: ThemeData.light().copyWith(
        scaffoldBackgroundColor: Hp.fill,
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
        ),
      ),
      child: Scaffold(
        backgroundColor: Hp.ground,
        appBar: AppBar(
          backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0.5,
          shadowColor: const Color(0x1A000000),
          leading: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Padding(
              padding: EdgeInsets.only(left: 2.w),
              child: AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true,
                  size: 20.sp, color: Hp.ink),
            ),
          ),
          title: Column(
            children: [
              Text(
                'set_meal_plan'.tr(context),
                style: Hp.title,
              ),
              Text(
                playerName,
                style: TextStyle(
                  fontSize: 13.sp,
                  color: Hp.muted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          centerTitle: true,
        ),
        // Save — was a small pill in the corner of the app bar. It is the
        // one thing this screen is for, so it is the big button at the
        // bottom, always in reach. Same _save.
        bottomNavigationBar: !_loaded
            ? null
            : SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(NxSpace.gutter, NxSpace.xs, NxSpace.gutter, NxSpace.sm),
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Hp.orange,
                      disabledBackgroundColor: Hp.fill,
                      elevation: 0,
                      padding: EdgeInsets.symmetric(vertical: 1.9.h),
                      shape: RoundedRectangleBorder(borderRadius: NxRadius.mdAll),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Hp.ink))
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AppGlyph(PhosphorIconsDuotone.check, color: Hp.onOrange, size: NxIconSize.md),
                              SizedBox(width: NxSpace.xxs),
                              Flexible(
                                child: Text(
                                  '${'save'.tr(context)} · ${_meals.length} ${L.t('meals', 'وجبات')} · $_totalCal ${L.t('kcal', 'سعرة')}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NxType.body.copyWith(fontWeight: NxType.strong, color: Hp.onOrange),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator(color: Hp.blueText))
            : SingleChildScrollView(
                padding: EdgeInsets.only(bottom: 6.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: 2.h),

                    // ── Macro Summary ───────────────────────────────────
                    _buildMacroSummary(),

                    SizedBox(height: 1.5.h),

                    // ── Coach Note ──────────────────────────────────────
                    _buildNoteSection(),

                    SizedBox(height: 2.5.h),

                    // ── Meals label ─────────────────────────────────────
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4.w),
                      child: Text(
                        'meals'.tr(context),
                        style: Hp.heading,
                      ),
                    ),

                    SizedBox(height: 1.h),

                    ..._meals.asMap().entries.map((e) =>
                        _buildMealCard(e.key, e.value)),

                    // ── Add Meal ────────────────────────────────────────
                    GestureDetector(
                      onTap: _addMeal,
                      child: Container(
                        margin: EdgeInsets.symmetric(
                            horizontal: 4.w, vertical: 0.5.h),
                        padding: EdgeInsets.symmetric(vertical: 1.8.h),
                        decoration: BoxDecoration(
                          color: Hp.orangeBg,
                          borderRadius: NxRadius.mdAll,
                          border: Border.all(
                            color: Hp.orange.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AppGlyph(PhosphorIconsDuotone.plus,
                                color: Hp.orangeText, size: 18.sp),
                            SizedBox(width: 1.5.w),
                            Text(
                              'add_meal'.tr(context),
                              style: NxType.body.copyWith(fontWeight: NxType.strong, color: Hp.orangeText),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  final List<String> _mealIcons = [
    '🌅', '☀️', '🌙', '🏆', '🍽️', '🥗', '💪', '⚡', '🌿', '🔥'
  ];

  final List<String> _foodEmojis = [
    '🥣', '🍳', '🥚', '🍗', '🥩', '🐟', '🍠', '🥗', '🥦',
    '🍌', '🍎', '🥛', '🧃', '🥜', '🍚', '🥙', '🍞', '🧈',
  ];

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
