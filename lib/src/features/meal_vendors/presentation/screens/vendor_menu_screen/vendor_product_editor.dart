part of '../vendor_menu_screen.dart';

class VendorProductEditor extends StatefulWidget {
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
  State<VendorProductEditor> createState() => _VendorProductEditorState();
}

class _VendorProductEditorState extends State<VendorProductEditor> {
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

  Future<void> _pickPhoto() async {
    final bytes = await pickVendorImage(context, VendorImageKind.dish);
    if (bytes == null || !mounted) return;
    setState(() => _pendingPhoto = bytes);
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

  Future<void> _save() async {
    final name = _name.text.trim();
    final price = double.tryParse(_price.text.trim()) ?? 0;
    final kcal = int.tryParse(_kcal.text.trim()) ?? 0;

    // Calories are refused rather than defaulted. A listing with 0 kcal would
    // score 0 against every coach target and sink to the bottom of the menu
    // forever — visible in the editor, invisible in the app, with nothing
    // saying why.
    if (name.isEmpty) {
      setState(() => _error = L.t('Name is required', 'الاسم مطلوب'));
      return;
    }
    if (price <= 0) {
      setState(
        () => _error = L.t(
          'Price must be above zero',
          'السعر لازم يكون أكبر من صفر',
        ),
      );
      return;
    }
    if (kcal <= 0) {
      setState(
        () => _error = L.t(
          'Calories are required — this is what a player matches against '
              'their plan',
          'السعرات مطلوبة — هي اللي بيطابق عليها اللاعب خطّته',
        ),
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final product = VendorProduct(
      id: widget.existing?.id ?? '',
      vendorId: widget.vendorId,
      name: name,
      description: _desc.text.trim(),
      kind: _kind,
      price: price,
      durationDays: int.tryParse(_days.text.trim()) ?? _kind.defaultDays,
      mealsPerDay: int.tryParse(_meals.text.trim()) ?? 1,
      calories: kcal,
      protein: double.tryParse(_protein.text.trim()) ?? 0,
      carbs: double.tryParse(_carbs.text.trim()) ?? 0,
      fat: double.tryParse(_fat.text.trim()) ?? 0,
      ingredients: _ingredients.text.trim(),
      allergens: _allergens.text
          .split(RegExp(r'[,،]'))
          .map((a) => a.trim())
          .where((a) => a.isNotEmpty)
          .toList(),
      // Hidden while the recipe is unconfirmed — see _needsConfirm.
      isActive: _active && !(_needsConfirm && !_recipeConfirmed),
      isDraft: (widget.existing?.isDraft ?? false) && !_recipeConfirmed,
      needsReview: _needsConfirm && !_recipeConfirmed && widget.existing?.isDraft != true,
      bundleMeals: _kind == MealPlanKind.weekly
          ? (int.tryParse(_bundleMeals.text.trim()) ?? 0).clamp(0, 14)
          : 0,
      bundleChoices: widget.existing?.bundleChoices ?? const [],
      // Both were left out, and toMap() writes them: every edit — a new
      // price, a typo — saved the dish with no photo and no extras.
      images: widget.existing?.images ?? const [],
      options: _options,
      createdAt: widget.existing?.createdAt,
      portion: _portion.text.trim(),
      category: _category.text.trim(),
      dailyLimit: (int.tryParse(_dailyLimit.text.trim()) ?? 0).clamp(0, 9999),
    );

    try {
      final col = FirebaseFirestore.instance.collection('vendorProducts');

      // Write first, upload second, then patch the URL in.
      //
      // WHY NOT UPLOAD BEFORE WRITING
      // ─────────────────────────────
      // A new listing has no id until Firestore assigns one, and the photo is
      // stored at vendorAssets/{vendorId}/{productId}.jpg so that re-uploading
      // REPLACES it instead of piling up orphaned files nobody references and
      // everybody pays for. Uploading first would mean inventing a name now
      // and reconciling it later — or uploading to a random name and leaking a
      // file every time a kitchen changes a photo.
      final id = widget.existing == null
          ? (await col.add(product.toMap())).id
          : widget.existing!.id;
      if (widget.existing != null) {
        await col.doc(id).update(product.toMap());
        await _logRecipeChange(id, widget.existing!, product);
      }

      final pending = _pendingPhoto;
      if (pending != null) {
        // No separate _uploading flag: _saving is already true for the whole
        // of this method and already drives the button's spinner. A second
        // field that nothing reads is a state variable pretending to be one —
        // the analyzer caught it as an unused field, which is exactly what it
        // was.
        final url = await VendorImageService.upload(
          vendorId: widget.vendorId,
          slot: id,
          bytes: pending,
        );
        // A failed upload does NOT fail the save. The listing — name, price,
        // macros, the things a player is matched against — is already safely
        // written; losing it because a picture would not upload would be the
        // wrong trade. The kitchen sees the item saved without its photo and
        // can try again.
        if (url != null) {
          await col.doc(id).update({
            'images': [url],
          });
        } else if (mounted) {
          AppSnackbar.error(
            context,
            L.t(
              'Saved, but the photo did not upload',
              'انحفظ، بس الصورة ما انرفعت',
            ),
          );
        }
      }

      if (mounted) {
        Navigator.pop(context);
        if (_needsConfirm && !_recipeConfirmed) {
          AppSnackbar.success(
            context,
            L.t('Saved — hidden until you confirm the recipe',
                'انحفظ — مخفي لحد ما تأكد الوصفة'),
          );
        } else {
          AppSnackbar.success(context, L.t('Saved', 'تم الحفظ'));
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = L.t('Could not save', 'تعذّر الحفظ');
        });
      }
    }
  }

  /// A draft, a dish already waiting for review, or a dish whose ingredients
  /// were just edited must be re-confirmed before players see it again.
  bool get _needsConfirm {
    final e = widget.existing;
    if (e == null) return false;
    if (e.isDraft || e.needsReview) return true;
    return _ingredients.text.trim() != e.ingredients.trim();
  }

  /// Recipe log: vendorProducts/{id}/history — what changed in ingredients,
  /// allergens or nutrition, when, and whether the kitchen confirmed it.
  Future<void> _logRecipeChange(String id, VendorProduct before, VendorProduct after) async {
    Map<String, dynamic> snap(VendorProduct p) => {
      'ingredients': p.ingredients,
      'allergens': p.allergens,
      'calories': p.calories,
      'protein': p.protein,
      'carbs': p.carbs,
      'fat': p.fat,
    };
    final b = snap(before), a = snap(after);
    final changed = [
      for (final k in a.keys)
        if ('${a[k]}' != '${b[k]}') k,
    ];
    if (changed.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('vendorProducts')
          .doc(id)
          .collection('history')
          .add({
        'vendorId': widget.vendorId,
        'changed': changed,
        'before': b,
        'after': a,
        'confirmed': !_needsConfirm || _recipeConfirmed,
        'at': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // The dish itself is saved; a missing log line is not worth failing
      // the save over.
    }
  }

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NxColor.surface,
        shape: RoundedRectangleBorder(borderRadius: NxRadius.lgAll),
        title: Text(
          L.t('Delete this item?', 'تحذف هذا الصنف؟'),
          style: NxType.title,
        ),
        // Orders keep a copy of the product name and price, so deleting a
        // listing never rewrites an order that was already placed.
        content: Text(
          L.t(
            'Orders already placed keep their details.',
            'الطلبات اللي انعملت بتضلّ محتفظة بتفاصيلها.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              L.t('Delete', 'حذف'),
              style: NxType.body.copyWith(
                fontWeight: NxType.strong,
                color: NxColor.bad,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await FirebaseFirestore.instance
          .collection('vendorProducts')
          .doc(widget.existing!.id)
          .delete();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        AppSnackbar.error(context, L.t('Could not delete', 'تعذّر الحذف'));
      }
    }
  }

  // ── Pieces ────────────────────────────────────────────────────────────────

  /// Optional, and it says so.
  ///
  /// The macros above are refused when missing because a listing without them
  /// cannot be ranked. A photo changes nothing about the ranking — so it is
  /// marked optional, and a kitchen in a hurry at 07:00 is not blocked from
  /// listing today's food by a picture it does not have.
  Widget _photoPicker() {
    final pending = _pendingPhoto;
    final has = pending != null || _photoUrl.isNotEmpty;
    final image = pending != null
        ? Image.memory(pending, fit: BoxFit.cover)
        : _photoUrl.isNotEmpty
        ? CachedNetworkImage(
            imageUrl: _photoUrl,
            fit: BoxFit.cover,
            errorWidget: (_, _, _) => _photoPrompt(),
          )
        : null;
    return Pressable(
      scale: 0.98,
      onTap: _saving ? null : _pickPhoto,
      child: has
          ? ClipRRect(
              borderRadius: NxRadius.lgAll,
              child: SizedBox(
                height: 48.w,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    image!,
                    // "Change" chip over the picture, so a set photo still
                    // says it can be tapped.
                    PositionedDirectional(
                      bottom: NxSpace.sm,
                      end: NxSpace.sm,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: NxSpace.sm,
                          vertical: NxSpace.xxs * 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: NxColor.night.withValues(alpha: 0.75),
                          borderRadius: NxRadius.pillAll,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.photo_camera_rounded,
                              size: NxIconSize.xs,
                              color: NxColor.onPanel,
                            ),
                            SizedBox(width: NxSpace.xxs),
                            Text(
                              L.t('Change', 'غيّر'),
                              style: NxType.caption.copyWith(
                                fontWeight: NxType.strong,
                                color: NxColor.onPanel,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : NxDropZone(height: 40.w, child: _photoPrompt()),
    );
  }

  Widget _photoPrompt() => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Container(
        width: 12.w,
        height: 12.w,
        decoration: BoxDecoration(
          color: NxColor.surface,
          shape: BoxShape.circle,
          boxShadow: NxShadow.card,
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.add_a_photo_rounded,
          size: NxIconSize.md,
          color: NxColor.ink,
        ),
      ),
      SizedBox(height: NxSpace.sm),
      Text(
        L.t('Add a photo', 'أضف صورة'),
        style: NxType.body.copyWith(fontWeight: NxType.emphasis),
      ),
      Text(
        L.t(
          'Optional — dishes with a photo sell better',
          'اختياري — الأصناف يلي إلها صورة بتنطلب أكثر',
        ),
        style: NxType.caption,
      ),
    ],
  );

  Widget _grabber() => Padding(
    padding: EdgeInsets.only(top: NxSpace.sm, bottom: NxSpace.xxs),
    child: Center(
      child: Container(
        width: 12.w,
        height: 1.2.w,
        decoration: BoxDecoration(
          color: NxColor.line,
          borderRadius: NxRadius.pillAll,
        ),
      ),
    ),
  );

  Widget _label(String text) => Padding(
    padding: EdgeInsets.only(top: NxSpace.xl, bottom: NxSpace.sm),
    child: Text(text, style: NxType.overline),
  );

  // ── Paid extras ────────────────────────────────────────────────────────────

  Widget _optionRow(int i) {
    final o = _options[i];
    final price = o.price > 0 ? '+${_num(o.price)} ${L.t('JD', 'د.أ')}' : L.t('free', 'مجاناً');
    final kcal = o.calories > 0 ? ' · ${o.calories} ${L.t('kcal', 'سعرة')}' : '';
    return Container(
      margin: EdgeInsets.only(bottom: NxSpace.xs),
      padding: EdgeInsetsDirectional.fromSTEB(NxSpace.sm, NxSpace.xs, NxSpace.xxs, NxSpace.xs),
      decoration: BoxDecoration(
        color: NxColor.inset,
        borderRadius: NxRadius.mdAll,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.name, style: NxType.body.copyWith(fontWeight: NxType.strong)),
                Text('$price$kcal', style: NxType.caption),
              ],
            ),
          ),
          IconButton(
            tooltip: L.t('Edit', 'تعديل'),
            icon: Icon(Icons.edit_rounded, size: NxIconSize.sm, color: NxColor.muted),
            onPressed: () => _editOption(i),
          ),
          IconButton(
            tooltip: L.t('Remove', 'احذف'),
            icon: Icon(Icons.close_rounded, size: NxIconSize.sm, color: NxColor.bad),
            onPressed: () => setState(() => _options = [..._options]..removeAt(i)),
          ),
        ],
      ),
    );
  }

  /// Add ([index] null) or edit one extra. Names are unique per dish — the
  /// cart tells two bowls apart by which extras they carry, by name.
  Future<void> _editOption([int? index]) async {
    final cur = index == null ? null : _options[index];
    final name = TextEditingController(text: cur?.name ?? '');
    final price = TextEditingController(text: cur == null ? '' : _num(cur.price));
    final kcal = TextEditingController(
      text: cur == null || cur.calories == 0 ? '' : '${cur.calories}',
    );
    String? error;
    final digits = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    final result = await showDialog<ProductOption>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(
            index == null ? L.t('New extra', 'إضافة جديدة') : L.t('Edit extra', 'تعديل الإضافة'),
            style: NxType.title,
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NxTextField(controller: name, label: L.t('Name (e.g. garlic bread)', 'الاسم (مثلاً خبز بالثوم)')),
                SizedBox(height: NxSpace.xs),
                NxTextField(
                  controller: price,
                  label: L.t('Extra price (JD) — 0 = free', 'السعر الإضافي (د.أ) — ٠ = مجاناً'),
                  keyboard: const TextInputType.numberWithOptions(decimal: true),
                  formatters: digits,
                ),
                SizedBox(height: NxSpace.xs),
                NxTextField(
                  controller: kcal,
                  label: L.t('Calories it adds', 'كم سعرة بيزيد'),
                  keyboard: TextInputType.number,
                  formatters: [FilteringTextInputFormatter.digitsOnly],
                ),
                if (error != null) ...[
                  SizedBox(height: NxSpace.xs),
                  Text(error!, style: NxType.caption.copyWith(color: NxColor.bad)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(L.t('Cancel', 'إلغاء')),
            ),
            TextButton(
              onPressed: () {
                final n = name.text.trim();
                final pr = double.tryParse(price.text.trim()) ?? 0;
                final kc = int.tryParse(kcal.text.trim()) ?? 0;
                final taken = _options.asMap().entries.any(
                  (e) => e.key != index && e.value.name.trim().toLowerCase() == n.toLowerCase(),
                );
                if (n.isEmpty) {
                  setLocal(() => error = L.t('Name is required', 'الاسم مطلوب'));
                } else if (taken) {
                  setLocal(() => error = L.t('This dish already has an extra with that name',
                      'في إضافة بنفس الاسم على هالصنف'));
                } else if (pr < 0 || pr > 100) {
                  setLocal(() => error = L.t('Check the price', 'راجع السعر'));
                } else {
                  Navigator.pop(ctx, ProductOption(name: n, price: pr, calories: kc.clamp(0, 5000)));
                }
              },
              child: Text(L.t('Save', 'حفظ')),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    price.dispose();
    kcal.dispose();
    if (result == null || !mounted) return;
    setState(() {
      final next = [..._options];
      if (index == null) {
        next.add(result);
      } else {
        next[index] = result;
      }
      _options = next;
    });
  }

  Widget _field(
    TextEditingController c,
    String label, {
    bool number = false,
    int lines = 1,
  }) => Padding(
    padding: EdgeInsets.only(bottom: NxSpace.sm),
    child: NxTextField(
      controller: c,
      label: label,
      lines: lines,
      keyboard: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      formatters: number
          // Arabic-Indic digits reach double.tryParse as null, and the
          // field would silently save 0. Restricting the input is the
          // only place this can be caught before it becomes a listing
          // nobody can order.
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
          : null,
    ),
  );
}

// ── Data ────────────────────────────────────────────────────────────────────

/// One kitchen's whole menu, hidden items included.
///
/// Public because the player-facing browser reads the same collection — it
/// filters to `isActive` itself rather than having a second provider that
/// could drift out of step with this one.
final vendorMenuProvider = StreamProvider.autoDispose
    .family<List<VendorProduct>, String>((ref, vid) {
      return FirebaseFirestore.instance
          .collection('vendorProducts')
          .where('vendorId', isEqualTo: vid)
          .snapshots()
          .map(
            (q) =>
                q.docs
                    .map((d) => VendorProduct.fromMap(d.id, d.data()))
                    .toList()
                  ..sort((a, b) => a.name.compareTo(b.name)),
          );
    });

extension on Widget {
  /// Under the empty menu: the shortcut to import an existing menu instead of
  /// typing every dish.
  Widget withImportLink(BuildContext context, String vendorId) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Flexible(child: this),
      TextButton.icon(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VendorMenuAiImportScreen(vendorId: vendorId),
          ),
        ),
        icon: const Icon(Icons.document_scanner_rounded),
        label: Text(
          L.t('Or import it from a photo, PDF or WhatsApp',
              'أو استورده من صورة أو PDF أو واتساب'),
        ),
      ),
    ],
  );
}
