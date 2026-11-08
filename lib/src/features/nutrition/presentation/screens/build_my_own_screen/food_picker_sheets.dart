part of '../build_my_own_screen.dart';

extension _FoodPickerSheets on _FoodPickerOverlayState {
  /// Manual food entry — the user types a name and its macros for anything
  /// the database doesn't carry (home cooking, a local dish, a restaurant
  /// meal). Produces a normal [FoodModel] so it flows into the meal exactly
  /// like a searched food; the id is prefixed `custom_` so it never collides
  /// with a database food.
  void _showManualFoodSheet({String initialName = ''}) {
    final nameCtrl = TextEditingController(text: initialName);
    final gramsCtrl = TextEditingController(text: '100');
    final kcalCtrl = TextEditingController();
    final proteinCtrl = TextEditingController();
    final carbsCtrl = TextEditingController();
    final fatCtrl = TextEditingController();
    String error = '';

    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      // Root navigator: the tab bar used to float over this form and its
      // submit button.
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.only(
            // On the root navigator now, so only the keyboard and the
            // system inset need clearing — no tab bar floats over it.
            bottom: MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).viewPadding.bottom +
                2.h,
            left: 5.w,
            right: 5.w,
            top: 2.5.h,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.t('Add food manually', 'إضافة طعام يدويًا'),
                  style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  L.t('Enter the food name and its values.',
                      'اكتب اسم الطعام وقيمه الغذائية.'),
                  style: TextStyle(
                      fontSize: 12.5.sp, color: Hp.muted),
                ),
                SizedBox(height: 2.h),
                _manualField(
                  controller: nameCtrl,
                  label: L.t('Food name', 'اسم الطعام'),
                  hint: L.t('e.g. Mansaf', 'مثال: منسف'),
                ),
                SizedBox(height: 1.4.h),
                _manualField(
                  controller: gramsCtrl,
                  label: L.t('Serving weight (g)', 'وزن الحصة (غرام)'),
                  hint: '100',
                  numeric: true,
                ),
                SizedBox(height: 1.4.h),
                _manualField(
                  controller: kcalCtrl,
                  label: L.t('Calories (kcal)', 'السعرات (kcal)'),
                  hint: '0',
                  numeric: true,
                ),
                SizedBox(height: 1.4.h),
                Row(
                  children: [
                    Expanded(
                      child: _manualField(
                        controller: proteinCtrl,
                        label: L.t('Protein (g)', 'بروتين (غ)'),
                        hint: '0',
                        numeric: true,
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: _manualField(
                        controller: carbsCtrl,
                        label: L.t('Carbs (g)', 'كارب (غ)'),
                        hint: '0',
                        numeric: true,
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: _manualField(
                        controller: fatCtrl,
                        label: L.t('Fat (g)', 'دهون (غ)'),
                        hint: '0',
                        numeric: true,
                      ),
                    ),
                  ],
                ),
                if (error.isNotEmpty) ...[
                  SizedBox(height: 1.2.h),
                  Text(
                    error,
                    style: TextStyle(
                        fontSize: 12.5.sp, color: Hp.orangeText),
                  ),
                ],
                SizedBox(height: 2.5.h),
                GestureDetector(
                  onTap: () {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) {
                      setSheet(() => error =
                          L.t('Enter a food name.', 'اكتب اسم الطعام.'));
                      return;
                    }
                    final kcal = double.tryParse(kcalCtrl.text.trim()) ?? 0;
                    if (kcal <= 0) {
                      setSheet(() => error = L.t(
                          'Enter the calories.', 'اكتب عدد السعرات.'));
                      return;
                    }
                    final grams =
                        double.tryParse(gramsCtrl.text.trim()) ?? 100;
                    final food = FoodModel(
                      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                      name: name,
                      nameAr: name,
                      emoji: '🍽️',
                      servingSize: '${grams.toInt()}g',
                      calories: kcal,
                      protein: double.tryParse(proteinCtrl.text.trim()) ?? 0,
                      carbs: double.tryParse(carbsCtrl.text.trim()) ?? 0,
                      fat: double.tryParse(fatCtrl.text.trim()) ?? 0,
                      fiber: 0,
                      gymScore: 0,
                      tags: const ['custom'],
                    );
                    Navigator.pop(ctx);
                    widget.onAdd(food);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content:
                            Text("$name${'added_exclamation'.tr(context)}"),
                        duration: AppDurations.shortDelay,
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                    widget.onClose();
                  },
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(vertical: 1.8.h),
                    decoration: BoxDecoration(
                      color: Hp.orange,
                      borderRadius: BorderRadius.circular(3.5.w),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      L.t('Add to meal', 'أضِف للوجبة'),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.onOrange,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _manualField({
    required TextEditingController controller,
    required String label,
    required String hint,
    bool numeric = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w700,
            color: Hp.muted,
          ),
        ),
        SizedBox(height: 0.5.h),
        TextField(
          controller: controller,
          keyboardType:
              numeric ? const TextInputType.numberWithOptions(decimal: true) : null,
          style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle:
                TextStyle(fontSize: 12.5.sp, color: Hp.faint),
            filled: true,
            fillColor: Hp.fill,
            isDense: true,
            contentPadding:
                EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.4.h),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide:
                  const BorderSide(color: Hp.orange, width: 1.4),
            ),
          ),
        ),
      ],
    );
  }

  /// Sort sheet — same three options as the main food-search screen.
  void _showSortSheet() {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 1.h),
              child: Text(
                L.t('Sort by', 'ترتيب حسب'),
                style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
              ),
            ),
            _sortTile(ctx, L.t('Default', 'الافتراضي'), _PickerSort.none),
            _sortTile(ctx, L.t('Calories: low to high', 'السعرات: من الأقل'),
                _PickerSort.caloriesLowToHigh),
            _sortTile(ctx, L.t('Calories: high to low', 'السعرات: من الأعلى'),
                _PickerSort.caloriesHighToLow),
            SizedBox(height: 1.h),
          ],
        ),
      ),
    );
  }

  Widget _sortTile(BuildContext ctx, String title, _PickerSort option) {
    final selected = _sortOption == option;
    return ListTile(
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14.sp,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
          color: selected ? Hp.orangeText : _kInk,
        ),
      ),
      trailing: selected
          ? AppGlyph(PhosphorIconsDuotone.check,
              color: Hp.orangeText, size: 18.sp)
          : null,
      onTap: () {
        _rebuild(() => _sortOption = option);
        Navigator.pop(ctx);
      },
    );
  }

  /// A new category or include-filter changes what the server should send;
  /// a shelf or an allergen only narrows what's already loaded.
  void _setFilter(FoodFilter next) {
    final reload =
        next.category != _filter.category ||
        (next.category == null &&
            next.includeTags.firstOrNull != _filter.includeTags.firstOrNull) ||
        (next.isEmpty != _filter.isEmpty);
    _rebuild(() {
      _filter = next;
      if (reload && _currentQuery.isEmpty) {
        _lastDoc = null;
        _hasMore = true;
        _searchResults.clear();
      }
    });
    if (reload && _currentQuery.isEmpty) _fetchFoods();
  }
}
