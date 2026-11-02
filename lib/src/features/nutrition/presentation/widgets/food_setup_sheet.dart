import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../data/food_repository.dart';
import '../../domain/models/food_model.dart';
import '../../providers/food_image_provider.dart';

/// "Which one, and how much?" — shown before a food joins a meal when the
/// food has look-alikes (raw vs cooked rice, grilled vs fried chicken), ready
/// portions (small / medium / large plate) or a recipe (mansaf, maqluba...).
///
/// Returns the food exactly as it should be logged, or null if dismissed.
Future<FoodModel?> showFoodSetupSheet(BuildContext context, FoodModel food) {
  return showModalBottomSheet<FoodModel>(
    context: context,
    useSafeArea: true,
    // Root navigator, like the manual-entry sheet: the tab bar would float
    // over the add button otherwise.
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
    ),
    builder: (_) => _FoodSetupSheet(food: food),
  );
}

class _FoodSetupSheet extends ConsumerStatefulWidget {
  final FoodModel food;
  const _FoodSetupSheet({required this.food});

  @override
  ConsumerState<_FoodSetupSheet> createState() => _FoodSetupSheetState();
}

class _FoodSetupSheetState extends ConsumerState<_FoodSetupSheet> {
  late FoodModel _selected;
  List<FoodModel> _variants = const [];
  late double _grams;
  bool _byIngredients = false;
  List<RecipeIngredient> _ingredients = const [];
  final _gramsCtrl = TextEditingController();
  List<TextEditingController> _ingredientCtrls = const [];

  @override
  void initState() {
    super.initState();
    _select(widget.food);
    final group = widget.food.variantGroup;
    if (group != null) _loadVariants(group);
  }

  @override
  void dispose() {
    _gramsCtrl.dispose();
    for (final c in _ingredientCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadVariants(String group) async {
    final list = await ref.read(foodRepositoryProvider).variantsOf(group);
    if (!mounted) return;
    // Keep the tapped food first so the row opens on what the player chose.
    final others = list.where((f) => f.id != widget.food.id).toList()
      ..sort((a, b) => a.calories.compareTo(b.calories));
    setState(() => _variants = [widget.food, ...others]);
  }

  void _select(FoodModel food) {
    _selected = food;
    _byIngredients = false;
    _ingredients = List.of(food.recipe);
    // The old fields are still mounted until this rebuild finishes, so their
    // controllers go after the frame, not now.
    final old = _ingredientCtrls;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in old) {
        c.dispose();
      }
    });
    _ingredientCtrls = [
      for (final i in _ingredients)
        TextEditingController(text: i.grams.round().toString()),
    ];
    _setGrams(food.baseGrams);
  }

  void _setGrams(double grams) {
    _grams = grams.clamp(1.0, 5000.0);
    _gramsCtrl.text = _grams.round().toString();
  }

  /// The food as it will be logged with the current choices.
  FoodModel get _result {
    if (_byIngredients && _ingredients.isNotEmpty) {
      return _selected.fromIngredients(_ingredients);
    }
    final base = _selected.baseGrams;
    return _selected.copyWith(servings: base > 0 ? _grams / base : 1.0);
  }

  String get _locale => Localizations.localeOf(context).languageCode;

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Padding(
      padding: EdgeInsets.only(
        bottom:
            MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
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
            _header(),
            if (_variants.length > 1) ...[
              SizedBox(height: 2.2.h),
              _sectionTitle(L.t('Which one did you eat?', 'أي نوع أكلت؟')),
              SizedBox(height: 1.h),
              _variantChips(),
            ],
            if (_selected.recipe.isNotEmpty) ...[
              SizedBox(height: 2.2.h),
              _modeToggle(),
            ],
            SizedBox(height: 2.2.h),
            if (_byIngredients) ..._ingredientRows() else ..._amountRows(),
            SizedBox(height: 2.2.h),
            _macroPreview(result),
            SizedBox(height: 2.2.h),
            _addButton(result),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        Container(
          width: 13.w,
          height: 13.w,
          decoration: BoxDecoration(
            color: Hp.fill,
            borderRadius: BorderRadius.circular(3.5.w),
          ),
          alignment: Alignment.center,
          child: FoodImage(emoji: _selected.emoji, size: 13.w, inset: 0.06),
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: Text(
            _selected.localizedName(_locale),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
              height: 1.25,
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 14.sp,
      fontWeight: FontWeight.w800,
      color: Hp.ink,
    ),
  );

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: selected ? Hp.orangeBg : Hp.fill,
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(
            color: selected ? Hp.orange : Colors.transparent,
            width: 1.4,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w700,
            color: selected ? Hp.orangeText : Hp.inkSoft,
          ),
        ),
      ),
    );
  }

  Widget _variantChips() {
    return Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        for (final v in _variants)
          _chip(
            v.localizedName(_locale),
            v.id == _selected.id,
            () => setState(() => _select(v)),
          ),
      ],
    );
  }

  Widget _modeToggle() {
    return Row(
      children: [
        Expanded(
          child: _chip(
            L.t('By plate size', 'حسب حجم الصحن'),
            !_byIngredients,
            () => setState(() => _byIngredients = false),
          ),
        ),
        SizedBox(width: 2.w),
        Expanded(
          child: _chip(
            L.t('By ingredients', 'حسب المكونات'),
            _byIngredients,
            () => setState(() => _byIngredients = true),
          ),
        ),
      ],
    );
  }

  List<Widget> _amountRows() {
    return [
      if (_selected.portions.isNotEmpty) ...[
        _sectionTitle(L.t('How much?', 'قديش أكلت؟')),
        SizedBox(height: 1.h),
        Wrap(
          spacing: 2.w,
          runSpacing: 1.h,
          children: [
            for (final p in _selected.portions)
              _chip(
                '${p.localizedLabel(_locale)} · ${p.grams.round()}${L.t('g', 'غ')}',
                (p.grams - _grams).abs() < 0.5,
                () => setState(() => _setGrams(p.grams)),
              ),
          ],
        ),
        SizedBox(height: 1.6.h),
      ],
      Row(
        children: [
          Expanded(
            child: Text(
              L.t('Weight (g)', 'الوزن (غرام)'),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: Hp.muted,
              ),
            ),
          ),
          _stepper(
            controller: _gramsCtrl,
            onMinus: () => setState(() => _setGrams(_grams - _step(_grams))),
            onPlus: () => setState(() => _setGrams(_grams + _step(_grams))),
            onTyped: (g) => setState(() => _grams = g.clamp(1.0, 5000.0)),
          ),
        ],
      ),
    ];
  }

  List<Widget> _ingredientRows() {
    return [
      _sectionTitle(L.t('What was on your plate?', 'شو كان بصحنك؟')),
      SizedBox(height: 0.4.h),
      Text(
        L.t(
          'Change the grams to match your plate. Set 0 to remove.',
          'عدّل الغرامات حسب صحنك. حط 0 لتشيل المكوّن.',
        ),
        style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
      ),
      SizedBox(height: 1.2.h),
      for (var i = 0; i < _ingredients.length; i++) _ingredientRow(i),
    ];
  }

  Widget _ingredientRow(int i) {
    final item = _ingredients[i];
    // Typing only updates the amount; the buttons also rewrite the field.
    void set(double g, {bool fromButton = false}) => setState(() {
      final grams = g.clamp(0.0, 3000.0);
      _ingredients = List.of(_ingredients)..[i] = item.withGrams(grams);
      if (fromButton) _ingredientCtrls[i].text = grams.round().toString();
    });
    final step = _step(item.grams);
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.localizedName(_locale),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.ink,
                  ),
                ),
                Text(
                  '${item.totalCalories.round()} ${L.t('kcal', 'سعرة')}',
                  style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                ),
              ],
            ),
          ),
          _stepper(
            controller: _ingredientCtrls[i],
            onMinus: () => set(item.grams - step, fromButton: true),
            onPlus: () => set(item.grams + step, fromButton: true),
            onTyped: set,
          ),
        ],
      ),
    );
  }

  /// 5 g steps for small amounts (oil, nuts), 10 g for the rest.
  double _step(double grams) => grams < 50 ? 5 : 10;

  Widget _stepper({
    required TextEditingController controller,
    required VoidCallback onMinus,
    required VoidCallback onPlus,
    required ValueChanged<double> onTyped,
  }) {
    Widget btn(DuoIcon icon, VoidCallback onTap) => GestureDetector(
      onTap: onTap,
      child: Container(
        width: 8.w,
        height: 8.w,
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.w),
        ),
        child: AppGlyph(icon, size: 16.sp, color: Hp.ink),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        btn(PhosphorIconsDuotone.minus, onMinus),
        SizedBox(
          width: 16.w,
          child: TextField(
            controller: controller,
            textAlign: TextAlign.center,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
            ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              suffixText: L.t('g', 'غ'),
            ),
            onChanged: (v) {
              final g = double.tryParse(v.trim());
              if (g != null) onTyped(g);
            },
          ),
        ),
        btn(PhosphorIconsDuotone.plus, onPlus),
      ],
    );
  }

  Widget _macroPreview(FoodModel f) {
    Widget cell(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.3.h),
          Text(
            label,
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
          ),
        ],
      ),
    );
    return Container(
      padding: EdgeInsets.symmetric(vertical: 1.6.h),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        children: [
          cell('${f.totalCalories.round()}', L.t('kcal', 'سعرة')),
          cell('${f.totalProtein.round()}g', L.t('Protein', 'بروتين')),
          cell('${f.totalCarbs.round()}g', L.t('Carbs', 'كارب')),
          cell('${f.totalFat.round()}g', L.t('Fat', 'دهون')),
        ],
      ),
    );
  }

  Widget _addButton(FoodModel f) {
    final empty = f.totalCalories <= 0 && f.grams <= 0;
    return GestureDetector(
      onTap: empty ? null : () => Navigator.pop(context, f),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: 1.8.h),
        decoration: BoxDecoration(
          color: empty ? Hp.fill : Hp.orange,
          borderRadius: BorderRadius.circular(3.5.w),
        ),
        alignment: Alignment.center,
        child: Text(
          L.t('Add to meal', 'أضِف للوجبة'),
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w800,
            color: empty ? Hp.muted : Hp.onOrange,
          ),
        ),
      ),
    );
  }
}
