import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/services/gemini_proxy_service.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../library_submissions/presentation/suggest_food_screen.dart';
import '../../domain/models/meal_scan.dart';
import '../../providers/ai_food_provider.dart';

/// Photo of a meal -> the items on the plate -> the player checks them -> one
/// loggable food.
///
/// Gemini names each item and estimates its grams and macros (server:
/// `analyzeFoodPhoto`). The player confirms the amounts before saving
/// (portion size is the biggest source of error in any photo calorie
/// counter), and a wrong guess is fixed by naming the dish and analysing
/// again.
class AIFoodScannerScreen extends ConsumerStatefulWidget {
  const AIFoodScannerScreen({super.key});

  @override
  ConsumerState<AIFoodScannerScreen> createState() => _AIFoodScannerScreenState();
}

class _AIFoodScannerScreenState extends ConsumerState<AIFoodScannerScreen> {
  Uint8List? _imageBytes;
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _hint = TextEditingController();

  /// What the model returned, kept to log what the player changed.
  List<ScannedFoodItem> _original = const [];

  /// The player's editable copy.
  List<ScannedFoodItem> _items = const [];
  bool _saving = false;

  @override
  void dispose() {
    _hint.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      // 1280 px: enough detail to tell rice from bulgur and to see the fork
      // used as a size reference, still a small upload.
      final pickedFile = await _picker.pickImage(
        source: source,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 85,
      );
      if (pickedFile != null) {
        final bytes = await pickedFile.readAsBytes();
        _hint.clear();
        setState(() => _imageBytes = bytes);
        unawaited(ref.read(aiFoodScanStateProvider.notifier).scanImage(bytes));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${'error_picking_image'.tr(context)} $e')));
    }
  }

  void _reanalyze() {
    final bytes = _imageBytes;
    if (bytes == null) return;
    FocusScope.of(context).unfocus();
    ref.read(aiFoodScanStateProvider.notifier).scanImage(bytes, hint: _hint.text);
  }

  void _showImageSourceActionSheet(BuildContext context) {
    showModalBottomSheet(useSafeArea: true,
      context: context,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(5.w))),
      backgroundColor: Colors.white,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 2.h),
            Text('scan_food_title'.tr(context), style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
            SizedBox(height: 1.h),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 6.w),
              child: Text('scan_photo_tip'.tr(context), textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
            ),
            SizedBox(height: 1.h),
            ListTile(
              leading: const AppGlyph(PhosphorIconsDuotone.camera, color: Ax.ink),
              title: Text('take_photo'.tr(context), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const AppGlyph(PhosphorIconsDuotone.images, color: Ax.ink),
              title: Text('choose_from_gallery'.tr(context), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.gallery);
              },
            ),
            SizedBox(height: 3.h),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Pro gate. Here as well as at the three call sites, because a call
      // site can be added without one and this cannot be bypassed.
      if (!ref.read(proFeatureProvider(ProFeature.foodScan))) {
        await ProLockSheet.show(context, ProFeature.foodScan);
        if (mounted) Navigator.of(context).maybePop();
        return;
      }
      if (!mounted) return;
      // A result left over from the last visit must not show under a new photo.
      ref.read(aiFoodScanStateProvider.notifier).reset();
      _showImageSourceActionSheet(context);
    });
  }

  // ── Editing ────────────────────────────────────────────────────────────────

  void _setGrams(int index, double grams) {
    setState(() {
      _items = [..._items]..[index] = _items[index].withGrams(grams);
    });
  }

  void _remove(int index) {
    setState(() => _items = [..._items]..removeAt(index));
  }

  // ── Saving ─────────────────────────────────────────────────────────────────

  Future<void> _save() async {
    if (_items.isEmpty || _saving) return;
    setState(() => _saving = true);
    final locale = ref.read(localeProvider).languageCode;
    final scan = MealScan(_items);
    final food = scan.toFoodModel(locale, fallbackName: 'scanned_food'.tr(context));

    final prefs = await SharedPreferences.getInstance();
    final mealsList = jsonDecode(prefs.getString('custom_meals') ?? '[]') as List<dynamic>;
    mealsList.add({
      'name': locale == 'ar' && food.nameAr != null ? food.nameAr : food.name,
      'calories': food.calories,
      'protein': food.protein,
      'carbs': food.carbs,
      'fat': food.fat,
      'emoji': food.emoji,
      'tags': food.tags,
      'servingSize': food.servingSize,
      'gymScore': food.gymScore,
    });
    await prefs.setString('custom_meals', jsonEncode(mealsList));
    _logCorrection();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('saved_to_custom_meals'.tr(context))));
    Navigator.pop(context, food);
  }

  /// What the model said next to what the player saved: real labelled data
  /// for checking (and later improving) the scanner. No photo is stored.
  /// Best effort: a failure here never blocks logging the meal.
  void _logCorrection() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('foodScanCorrections')
        .add({
          'createdAt': FieldValue.serverTimestamp(),
          'hint': _hint.text.trim(),
          'ai': _original.map((i) => i.toMap()).toList(),
          'saved': _items.map((i) => i.toMap()).toList(),
          'edited': !_sameAsOriginal(),
        })
        .then<void>((_) {}, onError: (Object _) {});
  }

  bool _sameAsOriginal() {
    if (_items.length != _original.length) return false;
    for (var i = 0; i < _items.length; i++) {
      if (_items[i].foodId != _original[i].foodId) return false;
      if ((_items[i].grams - _original[i].grams).abs() > 0.5) return false;
    }
    return true;
  }

  // ── UI ─────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final aiState = ref.watch(aiFoodScanStateProvider);
    ref.listen<AsyncValue<MealScan?>>(aiFoodScanStateProvider, (_, next) {
      final scan = next.asData?.value;
      if (scan != null) {
        setState(() {
          _original = scan.items;
          _items = scan.items;
        });
      }
    });

    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true, size: 16.sp, color: Ax.ink),
        ),
        title: Text(
          'ai_food_scanner_title'.tr(context),
          style: TextStyle(color: Ax.ink, fontSize: 16.sp, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            children: [
              if (_imageBytes == null) ...[
                SizedBox(height: 10.h),
                Center(
                  child: GestureDetector(
                    onTap: () => _showImageSourceActionSheet(context),
                    child: Container(
                      width: 50.w,
                      height: 50.w,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10.w),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 20)],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AppGlyph(PhosphorIconsDuotone.camera, size: 30.sp, color: Ax.muted),
                          SizedBox(height: 2.h),
                          Text('tap_to_scan'.tr(context), style: TextStyle(fontSize: 14.sp, color: Ax.muted, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ),
              ] else ...[
                GestureDetector(
                  onTap: () => _showImageSourceActionSheet(context),
                  child: Container(
                    width: 90.w,
                    height: 26.h,
                    margin: EdgeInsets.all(5.w),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5.w),
                      image: DecorationImage(image: MemoryImage(_imageBytes!), fit: BoxFit.cover),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 10)],
                    ),
                  ),
                ),
                aiState.when(
                  data: (scan) {
                    if (scan == null) {
                      return Center(
                        child: ElevatedButton(
                          onPressed: () => _showImageSourceActionSheet(context),
                          style: ElevatedButton.styleFrom(backgroundColor: Ax.ink),
                          child: Text('try_again'.tr(context), style: const TextStyle(color: Colors.white)),
                        ),
                      );
                    }
                    return _buildResult(context, scan);
                  },
                  loading: () => Column(
                    children: [
                      SizedBox(height: 5.h),
                      const CircularProgressIndicator(color: Ax.ink),
                      SizedBox(height: 3.h),
                      Text('ai_analyzing_food'.tr(context), style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w600, color: Ax.ink)),
                    ],
                  ),
                  error: (e, _) => Padding(
                    padding: EdgeInsets.all(5.w),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppGlyph(PhosphorIconsDuotone.warningCircle, size: 10.w, color: Ax.danger),
                        SizedBox(height: 1.5.h),
                        Text(
                          // Only ever show a curated message. Printing the raw
                          // error object here is what put a Dart stack trace
                          // (extractReplyValueOrThrow, pigeon internals…) on
                          // screen in front of end users.
                          e is AiServiceException
                              ? e.message
                              : 'تعذّر إتمام العملية. حاول مرة أخرى.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Ax.danger, fontSize: 12.5.sp),
                        ),
                        SizedBox(height: 2.h),
                        ElevatedButton.icon(
                          onPressed: _reanalyze,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Ax.ink,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const AppGlyph(PhosphorIconsDuotone.arrowClockwise, size: 18),
                          label: Text('retry'.tr(context), style: TextStyle(fontSize: 12.5.sp)),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResult(BuildContext context, MealScan scan) {
    final locale = ref.watch(localeProvider).languageCode;
    final current = MealScan(_items);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 5.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scan.isEmpty && _items.isEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: 2.h),
              child: Text('scan_no_food'.tr(context), style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w700, color: Ax.danger)),
            )
          else ...[
            _buildTotals(context, current),
            SizedBox(height: 1.h),
            Text('scan_check_amounts'.tr(context), style: TextStyle(fontSize: 12.sp, color: Ax.muted)),
            SizedBox(height: 1.5.h),
            for (var i = 0; i < _items.length; i++) _buildItem(context, i, _items[i], locale),
          ],
          SizedBox(height: 1.h),
          _buildHint(context),
          SizedBox(height: 3.h),
          SizedBox(
            height: 6.5.h,
            child: ElevatedButton(
              onPressed: _items.isEmpty || _saving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: Ax.ink,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.w)),
              ),
              child: Text('add_to_meal'.tr(context), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
          ),
          SizedBox(height: 5.h),
        ],
      ),
    );
  }

  Widget _buildTotals(BuildContext context, MealScan scan) {
    Widget macro(String label, String value, Color color) => Column(
          children: [
            Text(value, style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: color)),
            SizedBox(height: 0.5.h),
            Text(label, style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
          ],
        );
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Ax.line, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("${'scan_total'.tr(context)} · ${scan.grams.round()}g",
              style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
          SizedBox(height: 2.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              macro('calories_upper'.tr(context), '${scan.calories.round()}', Ax.orange),
              macro('protein_upper'.tr(context), '${scan.protein.round()}g', NexusPalette.protein),
              macro('carbs_upper'.tr(context), '${scan.carbs.round()}g', NexusPalette.carbs),
              macro('fat_upper'.tr(context), '${scan.fat.round()}g', NexusPalette.fat),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildItem(BuildContext context, int index, ScannedFoodItem item, String locale) {
    final unsure = item.confidence < 0.6;
    final step = item.grams >= 200 ? 25.0 : 10.0;

    return Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: unsure ? Ax.warn.withValues(alpha: 0.5) : Ax.line, width: unsure ? 1 : 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.emoji, style: TextStyle(fontSize: 20.sp)),
              SizedBox(width: 2.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name(locale), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
                    if (unsure) ...[
                      SizedBox(height: 0.6.h),
                      _chip('scan_low_confidence'.tr(context), Ax.danger, Ax.dangerBg),
                    ],
                  ],
                ),
              ),
              Text('${item.calories.round()} kcal', style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800, color: Ax.orange)),
            ],
          ),
          SizedBox(height: 1.2.h),
          Row(
            children: [
              _stepButton(PhosphorIconsDuotone.minus, () => _setGrams(index, item.grams - step)),
              GestureDetector(
                onTap: () => _editGrams(index, item),
                child: Container(
                  margin: EdgeInsets.symmetric(horizontal: 2.w),
                  padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
                  decoration: BoxDecoration(color: Ax.fill, borderRadius: BorderRadius.circular(10)),
                  child: Text('${item.grams.round()} g', style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
                ),
              ),
              _stepButton(PhosphorIconsDuotone.plus, () => _setGrams(index, item.grams + step)),
              const Spacer(),
              IconButton(
                tooltip: 'delete'.tr(context),
                onPressed: () => _remove(index),
                icon: const AppGlyph(PhosphorIconsDuotone.trash, size: 18, color: Ax.danger),
              ),
            ],
          ),
          if (item.gramsLow != null && item.gramsHigh != null && item.gramsHigh! > item.gramsLow!)
            Padding(
              padding: EdgeInsets.only(top: 0.5.h),
              child: Text(
                'scan_range'.tr(context)
                    .replaceAll('{low}', '${item.gramsLow!.round()}')
                    .replaceAll('{high}', '${item.gramsHigh!.round()}'),
                style: TextStyle(fontSize: 11.5.sp, color: Ax.muted),
              ),
            ),
          if (item.portions.isNotEmpty) ...[
            SizedBox(height: 1.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 0.8.h,
              children: [
                for (final p in item.portions)
                  ChoiceChip(
                    label: Text('${p.localizedLabel(locale)} · ${p.grams.round()}g', style: TextStyle(fontSize: 11.5.sp)),
                    selected: (item.grams - p.grams).abs() < 0.5,
                    onSelected: (_) => _setGrams(index, p.grams),
                  ),
              ],
            ),
          ],
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
              onPressed: () => _suggestToLibrary(item),
              icon: const AppGlyph(PhosphorIconsDuotone.plusCircle, size: 16, color: Ax.blueText),
              label: Text('scan_suggest_library'.tr(context), style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w700, color: Ax.blueText)),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens the regular "suggest a food" form filled with this item's name and
  /// per-100 g values. The player checks it and sends it; it joins the shared
  /// library only once the super admin approves (library_submissions).
  Future<void> _suggestToLibrary(ScannedFoodItem item) async {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => SuggestFoodScreen(
          prefill: {
            'name': item.nameEn,
            'nameAr': item.nameAr,
            'calories': item.per100.calories,
            'protein': item.per100.protein,
            'carbs': item.per100.carbs,
            'fat': item.per100.fat,
            'fiber': item.per100.fiber,
          },
        ),
      ),
    );
  }

  Widget _chip(String text, Color fg, Color bg) => Container(
        padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.3.h),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(fontSize: 10.5.sp, fontWeight: FontWeight.w700, color: fg)),
      );

  Widget _stepButton(DuoIcon icon, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: 9.w,
          height: 9.w,
          decoration: const BoxDecoration(color: Ax.fill, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: AppGlyph(icon, size: 16, color: Ax.ink),
        ),
      );

  Future<void> _editGrams(int index, ScannedFoodItem item) async {
    final ctrl = TextEditingController(text: item.grams.round().toString());
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.name(ref.read(localeProvider).languageCode)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(suffixText: 'g'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('cancel'.tr(ctx))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(ctrl.text.trim())),
            child: Text('save'.tr(ctx)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (value != null && value > 0) _setGrams(index, value);
  }

  Widget _buildHint(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Ax.line, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('scan_hint_label'.tr(context), style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Ax.ink)),
          SizedBox(height: 1.h),
          TextField(
            controller: _hint,
            maxLength: 200,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _reanalyze(),
            decoration: InputDecoration(
              hintText: 'scan_hint_placeholder'.tr(context),
              counterText: '',
              isDense: true,
              filled: true,
              fillColor: Ax.fill,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            ),
          ),
          SizedBox(height: 1.h),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: _reanalyze,
              icon: const AppGlyph(PhosphorIconsDuotone.arrowsClockwise, size: 16, color: Ax.blueText),
              label: Text('scan_reanalyze'.tr(context), style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Ax.blueText)),
            ),
          ),
        ],
      ),
    );
  }
}
