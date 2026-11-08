part of '../coach_set_nutrition_screen.dart';

extension _CoachSetNutritionScreenStateMacroMiniField on _CoachSetNutritionScreenState {
  // ─── Macro mini input (P / C / F) ────────────────────────────────────────────
  Widget _macroMiniField(String label, TextEditingController ctrl, Color color) {
    return Row(
        children: [
          Text('$label:',
              style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: color)),
          SizedBox(width: 1.w),
          Expanded(
            child: TextField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
              ],
              onChanged: (_) => _rebuild(() {}),
              style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.ink),
              cursorColor: color,
              decoration: InputDecoration(
                hintText: '0',
                hintStyle: TextStyle(
                    fontSize: 13.sp, color: Hp.faint),
                suffix: Text('g',
                    style: TextStyle(
                        fontSize: 12.sp, color: Hp.muted)),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: color),
                ),
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
    );
  }

  // ─── Time picker ─────────────────────────────────────────────────────────────
  Future<void> _pickTime(int mealIdx) async {
    final current = _meals[mealIdx].pickedTime ?? TimeOfDay.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: current,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: false),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      _rebuild(() => _meals[mealIdx].pickedTime = picked);
    }
  }

  // ─── Stable text field (controller never recreated on rebuild) ───────────────
  Widget _stableField({
    required TextEditingController controller,
    required String hint,
    required TextStyle style,
    TextAlign textAlign = TextAlign.start,
    TextInputType keyboardType = TextInputType.text,
    List<TextInputFormatter>? inputFormatters,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      controller: controller,
      textAlign: textAlign,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      style: style.copyWith(color: Hp.ink),
      cursorColor: Hp.blueText,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: style.copyWith(
            color: Hp.faint, fontWeight: FontWeight.w400),
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        isDense: true,
        contentPadding: EdgeInsets.zero,
      ),
    );
  }

  void _addMeal() {
    _rebuild(() {
      _meals.add(_MealDraft(
        icon: '🍽️',
        name: '',
        time: '',
        foods: [],
      ));
    });
  }

  void _addFood(int mealIdx) {
    _rebuild(() {
      _meals[mealIdx].foods.add(_FoodDraft(
        emoji: '🥗',
        name: '',
        amount: '',
        calories: 0,
        protein: 0,
        carbs: 0,
        fat: 0,
      ));
    });
  }

  void _pickMealIcon(int mealIdx) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(5.w))),
      builder: (_) => Padding(
        padding: EdgeInsets.all(4.w),
        child: Wrap(
          spacing: 3.w,
          runSpacing: 2.h,
          children: _mealIcons
              .map((e) => GestureDetector(
                    onTap: () {
                      _rebuild(() => _meals[mealIdx].icon = e);
                      Navigator.pop(context);
                    },
                    child: Text(e, style: TextStyle(fontSize: 30.sp)),
                  ))
              .toList(),
        ),
      ),
    );
  }

  void _pickFoodEmoji(int mealIdx, int foodIdx) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(5.w))),
      builder: (_) => Padding(
        padding: EdgeInsets.all(4.w),
        child: Wrap(
          spacing: 3.w,
          runSpacing: 2.h,
          children: _foodEmojis
              .map((e) => GestureDetector(
                    onTap: () {
                      _rebuild(() => _meals[mealIdx].foods[foodIdx].emoji = e);
                      Navigator.pop(context);
                    },
                    child: Text(e, style: TextStyle(fontSize: 30.sp)),
                  ))
              .toList(),
        ),
      ),
    );
  }
}
