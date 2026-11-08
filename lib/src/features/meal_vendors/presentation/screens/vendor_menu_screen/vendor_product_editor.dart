part of '../vendor_menu_screen.dart';

class VendorProductEditor extends ConsumerStatefulWidget {
  const VendorProductEditor({super.key, required this.vendorId, this.existing});

  final String vendorId;
  final VendorProduct? existing;

  static Future<void> show(
    BuildContext context, {
    required String vendorId,
    VendorProduct? existing,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          VendorProductEditor(vendorId: vendorId, existing: existing),
    );
  }

  @override
  ConsumerState<VendorProductEditor> createState() => _VendorProductEditorState();
}

class _VendorProductEditorState extends ConsumerState<VendorProductEditor> {
  late final TextEditingController _name;

  late final TextEditingController _desc;

  late final TextEditingController _price;

  late final TextEditingController _days;

  late final TextEditingController _meals;

  late final TextEditingController _kcal;

  late final TextEditingController _protein;

  late final TextEditingController _carbs;

  late final TextEditingController _fat;

  late final TextEditingController _ingredients;

  late final TextEditingController _portion;

  late final TextEditingController _category;

  late final TextEditingController _dailyLimit;

  late final TextEditingController _allergens;

  late MealPlanKind _kind;

  late bool _active;

  bool _saving = false;

  /// Paid extras ("garlic bread +1 JD, 180 kcal"). Edited here, kept on the
  /// listing; the player ticks them on the dish screen and the server prices
  /// them from this list, never from what the phone sends.
  late List<ProductOption> _options;

  static const _maxOptions = 12;

  /// "I checked calories, macros and allergens" — required to publish a draft,
  /// a dish waiting for review, or any dish whose ingredients just changed.
  bool _recipeConfirmed = false;

  late final TextEditingController _bundleMeals;

  String? _error;

  /// The dish photo: an already-uploaded URL, or bytes waiting to go up.
  ///
  /// WHY THE UPLOAD WAITS FOR SAVE
  /// ─────────────────────────────
  /// Uploading on pick would be simpler to write and worse to live with: a
  /// kitchen that picks a photo, changes its mind and closes the sheet would
  /// leave a paid-for file in Storage referenced by nothing, and a NEW item
  /// has no id yet to name the file after. So the bytes are held here and
  /// uploaded in _save(), once, when there is an id to key them to.
  String _photoUrl = '';

  Uint8List? _pendingPhoto;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _desc = TextEditingController(text: e?.description ?? '');
    _price = TextEditingController(text: e == null ? '' : _num(e.price));
    _days = TextEditingController(text: '${e?.durationDays ?? 1}');
    _meals = TextEditingController(text: '${e?.mealsPerDay ?? 1}');
    _kcal = TextEditingController(text: e == null ? '' : '${e.calories}');
    _protein = TextEditingController(text: e == null ? '' : _num(e.protein));
    _carbs = TextEditingController(text: e == null ? '' : _num(e.carbs));
    _fat = TextEditingController(text: e == null ? '' : _num(e.fat));
    _ingredients = TextEditingController(text: e?.ingredients ?? '');
    _allergens = TextEditingController(text: e?.allergens.join('، ') ?? '');
    _portion = TextEditingController(text: e?.portion ?? '');
    _category = TextEditingController(text: e?.category ?? '');
    _dailyLimit = TextEditingController(
      text: (e?.dailyLimit ?? 0) > 0 ? '${e!.dailyLimit}' : '',
    );
    _kind = e?.kind ?? MealPlanKind.singleMeal;
    _options = [...?e?.options];
    _bundleMeals = TextEditingController(
      text: (e?.bundleMeals ?? 0) > 0 ? '${e!.bundleMeals}' : '',
    );
    // A draft or a dish hidden for review was hidden by the system, not by
    // choice — once confirmed it should go live, so the switch starts on.
    _active = (e?.isActive ?? true) || (e?.isDraft ?? false) || (e?.needsReview ?? false);
    _photoUrl = (e?.images.isNotEmpty ?? false) ? e!.images.first : '';
  }

  static String _num(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    for (final c in [
      _name,
      _desc,
      _price,
      _days,
      _meals,
      _kcal,
      _protein,
      _carbs,
      _fat,
      _ingredients,
      _allergens,
      _portion,
      _category,
      _dailyLimit,
      _bundleMeals,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget pair(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a),
        SizedBox(width: NxSpace.sm),
        Expanded(child: b),
      ],
    );

    return Padding(
      // Without this the keyboard covers the field being typed into — every
      // field here is below the fold on a short phone.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: 88.h),
        decoration: BoxDecoration(
          color: NxColor.surface,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(NxRadius.sheet),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _grabber(),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  NxSpace.lg,
                  NxSpace.xs,
                  NxSpace.lg,
                  NxSpace.xl,
                ),
                children: [
                  Text(
                    widget.existing == null
                        ? L.t('New item', 'صنف جديد')
                        : L.t('Edit item', 'تعديل الصنف'),
                    style: NxType.display,
                  ),
                  SizedBox(height: NxSpace.lg),

                  _photoPicker(),

                  _label(L.t('The dish', 'الصنف')),
                  _field(_name, L.t('Name', 'الاسم')),
                  _field(_desc, L.t('Description', 'الوصف'), lines: 2),

                  _label(L.t('Type', 'النوع')),
                  Wrap(
                    spacing: NxSpace.xs,
                    runSpacing: NxSpace.xs,
                    children: [
                      for (final k in MealPlanKind.values)
                        NxChoice(
                          label: k.labelFor(L.isAr),
                          selected: k == _kind,
                          onTap: () => setState(() {
                            _kind = k;
                            // Follow the type unless the kitchen has already
                            // typed its own span — a five-day "weekly" box is
                            // a real product and must survive a tap here.
                            if (widget.existing == null) {
                              _days.text = '${k.defaultDays}';
                            }
                          }),
                        ),
                    ],
                  ),

                  _label(L.t('Price', 'السعر')),
                  pair(
                    _field(_price, L.t('Price (JD)', 'السعر (د.أ)'), number: true),
                    _field(_days, L.t('Days', 'عدد الأيام'), number: true),
                  ),
                  _field(
                    _meals,
                    L.t('Meals per day', 'وجبات باليوم'),
                    number: true,
                  ),

                  _label(
                    L.t('Nutrition — per day', 'القيم الغذائية — لليوم الواحد'),
                  ),
                  pair(
                    _field(_kcal, L.t('Calories', 'سعرات'), number: true),
                    _field(_protein, L.t('Protein g', 'بروتين غ'), number: true),
                  ),
                  pair(
                    _field(_carbs, L.t('Carbs g', 'كارب غ'), number: true),
                    _field(_fat, L.t('Fat g', 'دهون غ'), number: true),
                  ),

                  _label(L.t('Details', 'تفاصيل')),
                  pair(
                    _field(_portion, L.t('Portion (e.g. 350 g)', 'الحجم (مثلاً ٣٥٠ غ)')),
                    _field(_category, L.t('Category', 'التصنيف')),
                  ),
                  _field(
                    _dailyLimit,
                    L.t('Daily quantity (empty = no limit)',
                        'الكمية اليومية (فاضي = بلا حد)'),
                    number: true,
                  ),
                  _field(
                    _ingredients,
                    L.t('Ingredients', 'المكوّنات'),
                    lines: 2,
                  ),
                  _field(
                    _allergens,
                    L.t(
                      'Allergens (comma separated)',
                      'مسبّبات الحساسية (افصل بفاصلة)',
                    ),
                  ),

                  _label(L.t('Paid extras (optional)', 'إضافات مدفوعة (اختياري)')),
                  for (var i = 0; i < _options.length; i++) _optionRow(i),
                  if (_options.length < _maxOptions)
                    Pressable(
                      onTap: () => _editOption(),
                      child: Container(
                        margin: EdgeInsets.only(bottom: NxSpace.sm),
                        padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
                        decoration: BoxDecoration(
                          color: NxColor.inset,
                          borderRadius: NxRadius.mdAll,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add_rounded, size: NxIconSize.sm, color: NxColor.brandInk),
                            SizedBox(width: NxSpace.xxs),
                            Text(
                              L.t('Add an extra', 'أضف إضافة'),
                              style: NxType.body.copyWith(
                                fontWeight: NxType.strong,
                                color: NxColor.brandInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  if (_kind == MealPlanKind.weekly) ...[
                    _label(L.t('Weekly bundle', 'باقة أسبوعية')),
                    _field(
                      _bundleMeals,
                      L.t('Meals the player picks per week (e.g. 5) — empty = not a bundle',
                          'كم وجبة بيختار اللاعب بالأسبوع (مثلاً ٥) — فاضي = مش باقة'),
                      number: true,
                    ),
                  ],

                  if (_needsConfirm) ...[
                    NxNotice(
                      color: NxColor.bad,
                      icon: Icons.fact_check_rounded,
                      text: widget.existing?.isDraft ?? false
                          ? L.t('Imported draft — fill in calories, macros and allergens, then confirm.',
                              'مسودة مستوردة — عبّي السعرات والماكروز والحساسية وبعدين أكّد.')
                          : L.t('The recipe changed — update calories, macros and allergens, then confirm. Until then the dish stays hidden.',
                              'الوصفة تغيّرت — حدّث السعرات والماكروز والحساسية وأكّد. لحد هيك الصنف بضل مخفي.'),
                    ),
                    SizedBox(height: NxSpace.xs),
                    CheckboxListTile(
                      value: _recipeConfirmed,
                      onChanged: (v) => setState(() => _recipeConfirmed = v ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      activeColor: NxColor.brand,
                      title: Text(
                        L.t('I checked the calories, macros and allergens',
                            'راجعت السعرات والماكروز ومسبّبات الحساسية'),
                        style: NxType.body.copyWith(fontWeight: NxType.strong),
                      ),
                    ),
                  ],

                  NxSwitchRow(
                    label: L.t('Visible to players', 'ظاهر للاعبين'),
                    hint: _active
                        ? null
                        : L.t(
                            'Hidden — players will not see it',
                            'مخفي — اللاعبين ما رح يشوفوه',
                          ),
                    value: _active,
                    onChanged: (v) => setState(() => _active = v),
                  ),

                  if (_error != null) ...[
                    SizedBox(height: NxSpace.sm),
                    NxNotice(
                      color: NxColor.bad,
                      icon: Icons.error_outline_rounded,
                      text: _error!,
                    ),
                  ],

                  SizedBox(height: NxSpace.lg),
                  NxButton(
                    label: L.t('Save', 'حفظ'),
                    kind: NxButtonKind.brand,
                    loading: _saving,
                    onPressed: _save,
                  ),

                  if (widget.existing != null) ...[
                    SizedBox(height: NxSpace.xs),
                    Pressable(
                      onTap: _saving ? null : _confirmDelete,
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: NxSpace.md),
                        child: Center(
                          child: Text(
                            L.t('Delete item', 'احذف الصنف'),
                            style: NxType.body.copyWith(
                              fontWeight: NxType.strong,
                              color: NxColor.bad,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Save ──────────────────────────────────────────────────────────────────

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}

// ── Data ────────────────────────────────────────────────────────────────────
