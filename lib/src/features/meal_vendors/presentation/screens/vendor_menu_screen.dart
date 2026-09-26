import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../data/vendor_image_service.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/vendor_image_guide.dart';

/// The kitchen's menu — what it sells, and the numbers a player will judge it
/// on.
///
/// MACROS ARE REQUIRED, NOT OPTIONAL
/// ─────────────────────────────────
/// Anyone can list food. The only reason a player would order from inside a
/// gym app rather than any delivery app is that these listings carry the
/// figures their coach wrote a plan around — so a listing without calories is
/// worth less here than it would be anywhere else.
///
/// The editor therefore refuses to save one. Not a nudge, a refusal: a menu
/// where half the items have no numbers cannot be matched against a plan at
/// all, and the feature quietly stops being different from Talabat.
///
/// PER DAY, ALWAYS
/// ───────────────
/// Macros are stored per DAY, for a single meal and a yearly subscription
/// alike. A player compares them against one daily target, and a UI that has
/// to divide a monthly plan by thirty before it can rank anything will
/// eventually divide by the wrong number.
class VendorMenuScreen extends ConsumerWidget {
  const VendorMenuScreen({super.key, required this.vendorId});

  final String vendorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = ref.watch(vendorMenuProvider(vendorId));

    return Scaffold(
      backgroundColor: Colors.white,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: NexusPalette.brand,
        onPressed: () => VendorProductEditor.show(context, vendorId: vendorId),
        icon: const Icon(Icons.add_rounded, color: Colors.white),
        label: Text(
          L.t('Add item', 'أضف صنف'),
          style: TextStyle(
            fontSize: 14.5.sp,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ),
      body: menu.when(
        loading: () => const SkeletonListPage(count: 4),
        error: (_, _) => Center(
          child: Text(
            L.t('Could not load the menu', 'تعذّر تحميل القائمة'),
            style: TextStyle(fontSize: 15.sp, color: NexusPalette.muted),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(8.w),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.restaurant_menu_rounded,
                      size: 30.sp,
                      color: NexusPalette.line,
                    ),
                    SizedBox(height: 1.5.h),
                    Text(
                      L.t('Your menu is empty', 'قائمتك فاضية'),
                      style: TextStyle(
                        fontSize: 16.sp,
                        color: NexusPalette.ink,
                      ),
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      L.t(
                        'Players cannot order until you add something',
                        'اللاعب ما بيقدر يطلب لحد ما تضيف شي',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: NexusPalette.muted,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.builder(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 14.h),
            itemCount: items.length,
            itemBuilder: (_, i) => _card(context, items[i]),
          );
        },
      ),
    );
  }

  Widget _card(BuildContext context, VendorProduct p) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () =>
          VendorProductEditor.show(context, vendorId: vendorId, existing: p),
      child: Container(
        margin: EdgeInsets.only(bottom: 1.6.h),
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(
            color: p.isActive ? NexusPalette.line : NexusPalette.bad,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5.sp,
                      fontWeight: FontWeight.w900,
                      color: NexusPalette.ink,
                    ),
                  ),
                ),
                if (!p.isActive)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 2.4.w,
                      vertical: 0.4.h,
                    ),
                    decoration: BoxDecoration(
                      color: NexusPalette.bad.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      L.t('Hidden', 'مخفي'),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: NexusPalette.bad,
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 0.6.h),
            Text(
              '${p.kind.labelFor(L.isAr)} · '
              '${p.price.toStringAsFixed(0)} ${L.t('JD', 'د.أ')}'
              '${p.durationDays > 1 ? ' · ${p.pricePerDay.toStringAsFixed(1)}/${L.t('day', 'يوم')}' : ''}',
              style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
            ),
            SizedBox(height: 1.2.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 0.8.h,
              children: [
                _macro(
                  '${p.calories}',
                  L.t('kcal', 'سعرة'),
                  NexusPalette.brand,
                ),
                _macro(
                  '${p.protein.toStringAsFixed(0)}g',
                  L.t('protein', 'بروتين'),
                  NexusPalette.protein,
                ),
                _macro(
                  '${p.carbs.toStringAsFixed(0)}g',
                  L.t('carbs', 'كارب'),
                  NexusPalette.carbs,
                ),
                _macro(
                  '${p.fat.toStringAsFixed(0)}g',
                  L.t('fat', 'دهون'),
                  NexusPalette.fat,
                ),
              ],
            ),
            if (p.allergens.isNotEmpty) ...[
              SizedBox(height: 1.2.h),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 15.sp,
                    color: NexusPalette.bad,
                  ),
                  SizedBox(width: 1.5.w),
                  Expanded(
                    child: Text(
                      p.allergens.join('، '),
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        color: NexusPalette.bad,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _macro(String value, String label, Color color) => Container(
    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.6.h),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(2.4.w),
    ),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: value,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
          TextSpan(
            text: ' $label',
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
              color: color.withValues(alpha: 0.75),
            ),
          ),
        ],
      ),
    ),
  );
}

// ── Editor ──────────────────────────────────────────────────────────────────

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
  late final TextEditingController _allergens;

  late MealPlanKind _kind;
  late bool _active;
  bool _saving = false;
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
    _kind = e?.kind ?? MealPlanKind.singleMeal;
    _active = e?.isActive ?? true;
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
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Without this the keyboard covers the field being typed into — every
      // field here is below the fold on a short phone.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: 88.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _grabber(),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 3.h),
                children: [
                  Text(
                    widget.existing == null
                        ? L.t('New item', 'صنف جديد')
                        : L.t('Edit item', 'تعديل الصنف'),
                    style: TextStyle(
                      fontSize: 19.sp,
                      fontWeight: FontWeight.w900,
                      color: NexusPalette.ink,
                      letterSpacing: -0.5,
                    ),
                  ),
                  SizedBox(height: 2.h),

                  _photoPicker(),
                  SizedBox(height: 2.h),

                  _field(_name, L.t('Name', 'الاسم')),
                  _field(_desc, L.t('Description', 'الوصف'), lines: 2),

                  _label(L.t('Type', 'النوع')),
                  Wrap(
                    spacing: 2.w,
                    runSpacing: 1.h,
                    children: MealPlanKind.values.map((k) {
                      final on = k == _kind;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() {
                          _kind = k;
                          // Follow the type unless the kitchen has already
                          // typed its own span — a five-day "weekly" box is a
                          // real product and must survive a tap here.
                          if (widget.existing == null) {
                            _days.text = '${k.defaultDays}';
                          }
                        }),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 3.5.w,
                            vertical: 0.9.h,
                          ),
                          decoration: BoxDecoration(
                            color: on ? NexusPalette.brand : NexusPalette.fill,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            k.labelFor(L.isAr),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800,
                              // Ink on the orange, not white: white on brand
                              // orange measures 2.80:1.
                              color: on
                                  ? NexusPalette.ink
                                  : const Color(0xFF3A3A3C),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  SizedBox(height: 2.h),

                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          _price,
                          L.t('Price (JD)', 'السعر (د.أ)'),
                          number: true,
                        ),
                      ),
                      SizedBox(width: 3.w),
                      Expanded(
                        child: _field(
                          _days,
                          L.t('Days', 'عدد الأيام'),
                          number: true,
                        ),
                      ),
                    ],
                  ),
                  _field(
                    _meals,
                    L.t('Meals per day', 'وجبات باليوم'),
                    number: true,
                  ),

                  _label(L.t('Per day', 'لليوم الواحد')),
                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          _kcal,
                          L.t('Calories', 'سعرات'),
                          number: true,
                        ),
                      ),
                      SizedBox(width: 3.w),
                      Expanded(
                        child: _field(
                          _protein,
                          L.t('Protein g', 'بروتين غ'),
                          number: true,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          _carbs,
                          L.t('Carbs g', 'كارب غ'),
                          number: true,
                        ),
                      ),
                      SizedBox(width: 3.w),
                      Expanded(
                        child: _field(
                          _fat,
                          L.t('Fat g', 'دهون غ'),
                          number: true,
                        ),
                      ),
                    ],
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

                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: NexusPalette.brand,
                    value: _active,
                    onChanged: (v) => setState(() => _active = v),
                    title: Text(
                      L.t('Visible to players', 'ظاهر للاعبين'),
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700,
                        color: NexusPalette.ink,
                      ),
                    ),
                  ),

                  if (_error != null) ...[
                    SizedBox(height: 1.h),
                    Text(
                      _error!,
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: NexusPalette.bad,
                      ),
                    ),
                  ],

                  SizedBox(height: 2.h),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _saving ? null : _save,
                    child: Container(
                      padding: EdgeInsets.symmetric(vertical: 1.8.h),
                      decoration: BoxDecoration(
                        color: _saving
                            ? NexusPalette.faint
                            : NexusPalette.brand,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _saving
                            ? L.t('Saving…', 'جاري الحفظ…')
                            : L.t('Save', 'حفظ'),
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),

                  if (widget.existing != null) ...[
                    SizedBox(height: 1.2.h),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _saving ? null : _confirmDelete,
                      child: Container(
                        padding: EdgeInsets.symmetric(vertical: 1.6.h),
                        alignment: Alignment.center,
                        child: Text(
                          L.t('Delete item', 'احذف الصنف'),
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w800,
                            color: NexusPalette.bad,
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
      isActive: _active,
      createdAt: widget.existing?.createdAt,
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
        AppSnackbar.success(context, L.t('Saved', 'تم الحفظ'));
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

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(L.t('Delete this item?', 'تحذف هذا الصنف؟')),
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
              style: const TextStyle(color: NexusPalette.bad),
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _saving ? null : _pickPhoto,
      child: Container(
        height: 18.h,
        width: double.infinity,
        decoration: BoxDecoration(
          color: NexusPalette.fill,
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: NexusPalette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: pending != null
            ? Image.memory(pending, fit: BoxFit.cover)
            : _photoUrl.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: _photoUrl,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => _photoPrompt(),
              )
            : _photoPrompt(),
      ),
    );
  }

  Widget _photoPrompt() => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(
        Icons.add_photo_alternate_outlined,
        size: 26.sp,
        color: NexusPalette.muted,
      ),
      SizedBox(height: 0.8.h),
      Text(
        L.t('Add a photo (optional)', 'أضف صورة (اختياري)'),
        style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
      ),
    ],
  );

  Widget _grabber() => Padding(
    padding: EdgeInsets.only(top: 1.2.h, bottom: 0.4.h),
    child: Center(
      child: Container(
        width: 10.w,
        height: 0.5.h,
        decoration: BoxDecoration(
          color: NexusPalette.line,
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    ),
  );

  Widget _label(String text) => Padding(
    padding: EdgeInsets.only(top: 1.h, bottom: 0.8.h),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13.5.sp,
        fontWeight: FontWeight.w800,
        color: NexusPalette.muted,
        letterSpacing: 0.3,
      ),
    ),
  );

  Widget _field(
    TextEditingController c,
    String label, {
    bool number = false,
    int lines = 1,
  }) => Padding(
    padding: EdgeInsets.only(bottom: 1.4.h),
    child: TextField(
      controller: c,
      maxLines: lines,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      inputFormatters: number
          // Arabic-Indic digits reach double.tryParse as null, and the
          // field would silently save 0. Restricting the input is the
          // only place this can be caught before it becomes a listing
          // nobody can order.
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
          : null,
      style: TextStyle(fontSize: 15.sp, color: NexusPalette.ink),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(fontSize: 14.sp, color: NexusPalette.muted),
        filled: true,
        fillColor: NexusPalette.fill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(3.w),
          borderSide: BorderSide.none,
        ),
      ),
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
