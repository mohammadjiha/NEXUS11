part of '../coach_set_nutrition_screen.dart';

extension _CoachSetNutritionScreenStateLoadExisting on _CoachSetNutritionScreenState {
  Future<void> _loadExisting() async {
    try {
      final repo = ref.read(coachNutritionRepositoryProvider);
      final plan = await repo.getPlan(widget.player.uid);
      if (!mounted) return;
      if (plan != null) {
        _rebuild(() {
          _noteCtrl.text = plan.coachNote;
          _meals = plan.meals
              .map((m) => _MealDraft(
                    icon: m.icon,
                    name: m.name,
                    time: m.time,
                    foods: m.foods
                        .map((f) => _FoodDraft(
                              emoji: f.emoji,
                              name: f.name,
                              amount: f.amount,
                              calories: f.calories,
                              protein: f.protein,
                              carbs: f.carbs,
                              fat: f.fat,
                            ))
                        .toList(),
                  ))
              .toList();
          _loaded = true;
        });
      } else {
        _rebuild(() => _loaded = true);
      }
    } catch (caught) {
      logIgnoredError(caught, 'coach.coach_set_nutrition_screen');
      if (mounted) _rebuild(() => _loaded = true);
    }
  }

  int get _totalCal =>
      _meals.fold(0, (s, m) => s + m.foods.fold(0, (ss, f) => ss + f.calories));

  double get _totalProtein =>
      _meals.fold(0.0, (s, m) => s + m.foods.fold(0.0, (ss, f) => ss + f.protein));

  double get _totalCarbs =>
      _meals.fold(0.0, (s, m) => s + m.foods.fold(0.0, (ss, f) => ss + f.carbs));

  double get _totalFat =>
      _meals.fold(0.0, (s, m) => s + m.foods.fold(0.0, (ss, f) => ss + f.fat));

  Future<void> _save() async {
    if (_meals.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('add_at_least_one_meal'.tr(context))),
      );
      return;
    }

    _rebuild(() => _saving = true);

    final coachModel = ref.read(currentUserModelProvider).value;
    final coachName =
        '${coachModel?.firstName ?? ''} ${coachModel?.lastName ?? ''}'.trim();
    final coachDesc = 'certified_nutrition_coach'.tr(context);

    final plan = CoachNutritionPlan(
      coachUid: coachModel?.uid ?? '',
      coachName: coachName.isEmpty ? 'coach_label'.tr(context) : coachName,
      coachDesc: coachDesc,
      coachNote: _noteCtrl.text.trim(),
      totalCalories: _totalCal,
      protein: _totalProtein,
      carbs: _totalCarbs,
      fat: _totalFat,
      meals: _meals
          .map((m) => CoachMeal(
                icon: m.icon,
                name: m.name,
                time: m.time,
                foods: m.foods
                    .map((f) => CoachFoodItem(
                          emoji: f.emoji,
                          name: f.name,
                          amount: f.amount,
                          calories: f.calories,
                          protein: f.protein,
                          carbs: f.carbs,
                          fat: f.fat,
                        ))
                    .toList(),
              ))
          .toList(),
      updatedAt: DateTime.now(),
    );

    try {
      await ref
          .read(coachNutritionRepositoryProvider)
          .setPlan(widget.player.uid, plan);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('nutrition_plan_saved'.tr(context)),
            backgroundColor: Hp.good,
          ),
        );
        // Replace current route with nutrition detail screen
        unawaited(Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                CoachPlayerNutritionDetailScreen(player: widget.player),
          ),
        ));
      }
    } catch (e) {
      if (mounted) {
        _rebuild(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('error_with_detail'.trP(context, {'e': e}))),
        );
      }
    }
  }

  // ─── Macro summary ──────────────────────────────────────────────────────────
  Widget _buildMacroSummary() {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w),
      padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.5.h),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Hp.hero, Hp.heroRaised],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: NxRadius.lgAll,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _macroTile('$_totalCal', 'kcal_upper'.tr(context), Colors.white),
          _macroDivider(),
          _macroTile('${_totalProtein.toStringAsFixed(0)}g', 'protein_upper'.tr(context),
              const Color(0xFF4DA6FF)),
          _macroDivider(),
          _macroTile('${_totalCarbs.toStringAsFixed(0)}g', 'carbs_upper'.tr(context),
              const Color(0xFFFFAA44)),
          _macroDivider(),
          _macroTile('${_totalFat.toStringAsFixed(0)}g', 'fat_upper'.tr(context),
              const Color(0xFFFF6B6B)),
        ],
      ),
    );
  }

  Widget _macroDivider() => Container(
        width: 1,
        height: 4.h,
        color: Colors.white.withValues(alpha: 0.1),
      );

  Widget _macroTile(String val, String lbl, Color color) {
    return Column(
      children: [
        Text(val,
            style: TextStyle(
                fontSize: 24.sp,
                fontWeight: FontWeight.w900,
                color: color,
                letterSpacing: -0.5)),
        SizedBox(height: 0.4.h),
        Text(lbl,
            style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
                color: Colors.white.withValues(alpha: 0.45),
                letterSpacing: 0.5)),
      ],
    );
  }

  // ─── Coach Note ─────────────────────────────────────────────────────────────
  Widget _buildNoteSection() {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.5.w),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
            child: Row(
              children: [
                Container(
                  width: 7.w,
                  height: 7.w,
                  decoration: BoxDecoration(
                    color: Hp.orangeBg,
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  alignment: Alignment.center,
                  child: AppGlyph.emoji('📝', size: 13.sp),
                ),
                SizedBox(width: 2.5.w),
                Text(
                  'coach_notes'.tr(context),
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
            child: TextField(
              controller: _noteCtrl,
              maxLines: 3,
              style: TextStyle(
                fontSize: 15.sp,
                color: Hp.inkSoft,
                height: 1.6,
              ),
              decoration: InputDecoration(
                hintText: 'coach_note_hint'.tr(context),
                hintStyle: TextStyle(
                    fontSize: 15.sp,
                    color: Hp.faint,
                    height: 1.6),
                filled: true,
                fillColor: Hp.fill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2.5.w),
                  borderSide: BorderSide.none,
                ),
                contentPadding: EdgeInsets.all(3.w),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Meal card ──────────────────────────────────────────────────────────────
  Widget _buildMealCard(int mealIdx, _MealDraft meal) {
    final mealCal = meal.foods.fold(0, (s, f) => s + f.calories);

    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.5.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.5.w),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          // Meal header
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 3.w, 1.5.h),
            child: Row(
              children: [
                // Icon picker
                GestureDetector(
                  onTap: () => _pickMealIcon(mealIdx),
                  child: Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: BoxDecoration(
                      color: Hp.fill,
                      borderRadius: BorderRadius.circular(3.w),
                    ),
                    alignment: Alignment.center,
                    child: Text(meal.icon,
                        style: TextStyle(fontSize: 22.sp)),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _stableField(
                        controller: meal.nameCtrl,
                        hint: 'meal_name'.tr(context),
                        style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w800,
                            color: Hp.ink),
                      ),
                      GestureDetector(
                        onTap: () => _pickTime(mealIdx),
                        child: Row(
                          children: [
                            AppGlyph(PhosphorIconsDuotone.clock,
                                size: 13.sp, color: Hp.muted),
                            SizedBox(width: 1.w),
                            Text(
                              meal.time.isNotEmpty ? meal.time : 'Set time...',
                              style: TextStyle(
                                fontSize: 12.sp,
                                color: meal.time.isNotEmpty
                                    ? Hp.blueText
                                    : Hp.faint,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Total kcal
                Text(
                  '$mealCal kcal',
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.muted,
                  ),
                ),
                SizedBox(width: 2.w),
                // Delete meal
                GestureDetector(
                  onTap: () => _rebuild(() => _meals.removeAt(mealIdx)),
                  child: AppGlyph(PhosphorIconsDuotone.minusCircle,
                      color: Hp.danger, size: 18.sp),
                ),
              ],
            ),
          ),

          // Foods
          ...meal.foods.asMap().entries.map((e) =>
              _buildFoodRow(mealIdx, e.key, e.value)),

          // Add food
          GestureDetector(
            onTap: () => _addFood(mealIdx),
            child: Container(
              padding: EdgeInsets.symmetric(vertical: 1.6.h),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(3.5.w),
                  bottomRight: Radius.circular(3.5.w),
                ),
                border: const Border(
                    top: BorderSide(color: Color(0xFFEEEEF0), width: 0.5)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppGlyph(PhosphorIconsDuotone.plusCircle,
                      color: Hp.blueText, size: 15.sp),
                  SizedBox(width: 1.5.w),
                  Text(
                    'add_food'.tr(context),
                    style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                        color: Hp.blueText),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Food row ────────────────────────────────────────────────────────────────
  Widget _buildFoodRow(int mealIdx, int foodIdx, _FoodDraft food) {
    return Container(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.5.h),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Hp.fill, width: 0.5)),
      ),
      child: Row(
        children: [
          // Emoji picker
          GestureDetector(
            onTap: () => _pickFoodEmoji(mealIdx, foodIdx),
            child: Text(food.emoji, style: TextStyle(fontSize: 22.sp)),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _stableField(
                  controller: food.nameCtrl,
                  hint: 'food_name'.tr(context),
                  style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.ink),
                ),
                _stableField(
                  controller: food.amountCtrl,
                  hint: 'amount_hint'.tr(context),
                  style: TextStyle(
                      fontSize: 13.sp, color: Hp.muted),
                ),
                SizedBox(height: 0.6.h),
                // P / C / F mini row
                Row(
                  children: [
                    Flexible(child: _macroMiniField('P', food.proteinCtrl, Hp.blueText)),
                    SizedBox(width: 1.5.w),
                    Flexible(child: _macroMiniField('C', food.carbsCtrl, Hp.orange)),
                    SizedBox(width: 1.5.w),
                    Flexible(child: _macroMiniField('F', food.fatCtrl, Hp.danger)),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(width: 2.w),
          // Calories field
          SizedBox(
            width: 14.w,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _stableField(
                  controller: food.caloriesCtrl,
                  hint: '0',
                  style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink),
                  textAlign: TextAlign.end,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => _rebuild(() {}),
                ),
                Text('coach_kcal'.tr(context),
                    style: TextStyle(
                        fontSize: 12.sp, color: Hp.muted)),
              ],
            ),
          ),
          SizedBox(width: 2.w),
          // Delete food
          GestureDetector(
            onTap: () =>
                _rebuild(() => _meals[mealIdx].foods.removeAt(foodIdx)),
            child: AppGlyph(PhosphorIconsDuotone.x,
                color: Hp.faint, size: 16.sp),
          ),
        ],
      ),
    );
  }
}
