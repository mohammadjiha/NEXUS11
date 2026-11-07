import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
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


  // ── Picking a photo ────────────────────────────────────────────────────────

  void _showImageSourceActionSheet(BuildContext context) {
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      backgroundColor: Hp.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(7.w))),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(5.w, 1.2.h, 5.w, 2.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 11.w,
                  height: 0.55.h,
                  decoration: BoxDecoration(color: Hp.line, borderRadius: BorderRadius.circular(8)),
                ),
              ),
              SizedBox(height: 2.2.h),
              Text(
                'scan_food_title'.tr(sheet),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w800, color: Hp.ink, letterSpacing: -0.3),
              ),
              SizedBox(height: 0.8.h),
              Text(
                'scan_photo_tip'.tr(sheet),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.sp, color: Hp.muted, height: 1.4),
              ),
              SizedBox(height: 2.4.h),
              _sourceOption(
                icon: PhosphorIconsDuotone.camera,
                label: 'take_photo'.tr(sheet),
                onTap: () {
                  Navigator.pop(sheet);
                  _pickImage(ImageSource.camera);
                },
              ),
              SizedBox(height: 1.2.h),
              _sourceOption(
                icon: PhosphorIconsDuotone.images,
                label: 'choose_from_gallery'.tr(sheet),
                onTap: () {
                  Navigator.pop(sheet);
                  _pickImage(ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One row of the photo-source sheet: indigo icon tile, label, chevron.
  Widget _sourceOption({required DuoIcon icon, required String label, required VoidCallback onTap}) {
    return Material(
      color: Hp.fill,
      borderRadius: BorderRadius.circular(5.w),
      child: InkWell(
        borderRadius: BorderRadius.circular(5.w),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
          child: Row(
            children: [
              _iconTile(icon, Hp.orange),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Text(label, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Hp.ink)),
              ),
              AppGlyph(PhosphorIconsDuotone.caretRight, size: 14.sp, color: Hp.faint, matchTextDirection: true),
            ],
          ),
        ),
      ),
    );
  }

  Widget _iconTile(DuoIcon icon, Color color, {double? size}) => Container(
        width: size ?? 11.w,
        height: size ?? 11.w,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(3.5.w),
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: 16.sp, color: color),
      );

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

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(context),
              Expanded(
                child: SingleChildScrollView(
                  primary: false,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_imageBytes == null)
                        _introCard(context)
                      else ...[
                        _photoCard(context),
                        SizedBox(height: 2.h),
                        aiState.when(
                          data: (scan) => scan == null ? _introButtons(context) : _buildResult(context, scan),
                          loading: () => _loadingCard(context),
                          error: (e, _) => _errorCard(context, e),
                        ),
                      ],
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

  Widget _topBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 0),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: MaterialLocalizations.of(context).backButtonTooltip,
            child: SizedBox(
              width: 12.w,
              height: 12.w,
              child: Material(
                color: Hp.surface,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.of(context).maybePop(),
                  // AppGlyph mirrors arrowLeft in Arabic on its own.
                  child: Center(child: AppGlyph(PhosphorIconsDuotone.arrowLeft, size: 16.sp, color: Hp.ink)),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              'ai_food_scanner_title'.tr(context),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w800, color: Hp.ink, letterSpacing: -0.3),
            ),
          ),
          SizedBox(width: 12.w),
        ],
      ),
    );
  }

  /// Before any photo: what the scanner does, and the two ways in.
  Widget _introCard(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(5.w, 3.5.h, 5.w, 2.6.h),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 24.w,
              height: 24.w,
              decoration: BoxDecoration(color: Hp.orangeBg, borderRadius: BorderRadius.circular(8.w)),
              alignment: Alignment.center,
              child: AppGlyph(PhosphorIconsDuotone.camera, size: 30.sp, color: Hp.orange),
            ),
          ),
          SizedBox(height: 2.2.h),
          Text(
            'scan_intro_title'.tr(context),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink, letterSpacing: -0.3),
          ),
          SizedBox(height: 0.8.h),
          Text(
            'scan_intro_sub'.tr(context),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.45),
          ),
          SizedBox(height: 2.4.h),
          _introButtons(context),
          SizedBox(height: 1.6.h),
          Container(
            padding: EdgeInsets.all(3.5.w),
            decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(4.w)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppGlyph(PhosphorIconsDuotone.lightbulb, size: 15.sp, color: Hp.orange),
                SizedBox(width: 2.5.w),
                Expanded(
                  child: Text('scan_photo_tip'.tr(context), style: TextStyle(fontSize: 11.5.sp, color: Hp.inkSoft, height: 1.45)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _introButtons(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _primaryButton(
          icon: PhosphorIconsDuotone.camera,
          label: 'take_photo'.tr(context),
          onTap: () => _pickImage(ImageSource.camera),
        ),
        SizedBox(height: 1.2.h),
        SizedBox(
          height: 6.2.h,
          child: OutlinedButton.icon(
            onPressed: () => _pickImage(ImageSource.gallery),
            style: OutlinedButton.styleFrom(
              foregroundColor: Hp.orange,
              backgroundColor: Hp.orangeBg,
              side: BorderSide.none,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
            ),
            icon: AppGlyph(PhosphorIconsDuotone.images, size: 15.sp, color: Hp.orange),
            label: Text('choose_from_gallery'.tr(context), style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }

  Widget _primaryButton({required DuoIcon icon, required String label, required VoidCallback? onTap}) {
    return Container(
      height: 6.4.h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4.w),
        boxShadow: onTap == null ? null : Hp.orangeShadow,
      ),
      child: ElevatedButton.icon(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: Hp.orange,
          foregroundColor: Hp.onOrange,
          disabledBackgroundColor: Hp.faint,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        ),
        icon: AppGlyph(icon, size: 15.sp, color: Hp.onOrange),
        label: Text(label, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.onOrange)),
      ),
    );
  }

  Widget _photoCard(BuildContext context) {
    return Container(
      height: 28.h,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(_imageBytes!, fit: BoxFit.cover, gaplessPlayback: true),
          PositionedDirectional(
            end: 3.w,
            bottom: 3.w,
            child: Material(
              color: Hp.surface.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _showImageSourceActionSheet(context),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.9.h),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(PhosphorIconsDuotone.camera, size: 13.sp, color: Hp.orange),
                      SizedBox(width: 1.5.w),
                      Text('scan_change_photo'.tr(context), style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _loadingCard(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 3.5.h),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      child: Column(
        children: [
          SizedBox(
            width: 12.w,
            height: 12.w,
            child: const CircularProgressIndicator(color: Hp.orange, backgroundColor: Hp.orangeBg, strokeWidth: 4),
          ),
          SizedBox(height: 2.h),
          Text('ai_analyzing_food'.tr(context), textAlign: TextAlign.center, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
        ],
      ),
    );
  }

  Widget _errorCard(BuildContext context, Object e) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 3.h),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: _iconTile(PhosphorIconsDuotone.warningCircle, Hp.danger, size: 14.w)),
          SizedBox(height: 1.6.h),
          Text(
            // Only ever show a curated message. Printing the raw error object
            // here is what put a Dart stack trace (extractReplyValueOrThrow,
            // pigeon internals…) on screen in front of end users.
            e is AiServiceException ? e.message : L.t('Something went wrong. Please try again.', 'تعذّر إتمام العملية. حاول مرة أخرى.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Hp.ink, fontSize: 13.sp, fontWeight: FontWeight.w600, height: 1.4),
          ),
          SizedBox(height: 2.h),
          _primaryButton(icon: PhosphorIconsDuotone.arrowClockwise, label: 'retry'.tr(context), onTap: _reanalyze),
        ],
      ),
    );
  }

  Widget _buildResult(BuildContext context, MealScan scan) {
    final locale = ref.watch(localeProvider).languageCode;
    final current = MealScan(_items);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (scan.isEmpty && _items.isEmpty)
          Container(
            padding: EdgeInsets.all(4.w),
            decoration: BoxDecoration(color: Hp.dangerBg, borderRadius: BorderRadius.circular(5.w)),
            child: Row(
              children: [
                AppGlyph(PhosphorIconsDuotone.warningCircle, size: 16.sp, color: Hp.danger),
                SizedBox(width: 2.5.w),
                Expanded(
                  child: Text('scan_no_food'.tr(context), style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w700, color: Hp.danger)),
                ),
              ],
            ),
          )
        else ...[
          _totalsCard(context, current),
          SizedBox(height: 2.2.h),
          Row(
            children: [
              Text('scan_items_title'.tr(context), style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
              SizedBox(width: 2.w),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.2.h),
                decoration: BoxDecoration(color: Hp.orangeBg, borderRadius: BorderRadius.circular(20)),
                child: Text('${_items.length}', style: TextStyle(fontSize: 11.5.sp, fontWeight: FontWeight.w800, color: Hp.orange)),
              ),
            ],
          ),
          SizedBox(height: 0.6.h),
          Text('scan_check_amounts'.tr(context), style: TextStyle(fontSize: 11.5.sp, color: Hp.muted)),
          SizedBox(height: 1.4.h),
          for (var i = 0; i < _items.length; i++) _buildItem(context, i, _items[i], locale),
        ],
        SizedBox(height: 0.6.h),
        _buildHint(context),
        SizedBox(height: 2.6.h),
        _primaryButton(
          icon: PhosphorIconsDuotone.checkCircle,
          label: 'add_to_meal'.tr(context),
          onTap: _items.isEmpty || _saving ? null : _save,
        ),
      ],
    );
  }

  /// The plate's calories big, and the three macros as coloured tiles.
  Widget _totalsCard(BuildContext context, MealScan scan) {
    Widget macro(String label, String value, Color color) => Expanded(
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 1.4.h),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(4.w)),
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(value, style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: color, height: 1.1)),
                ),
                SizedBox(height: 0.3.h),
                Text(label, style: TextStyle(fontSize: 11.sp, fontWeight: FontWeight.w700, color: Hp.muted)),
              ],
            ),
          ),
        );

    return Container(
      padding: EdgeInsets.fromLTRB(5.w, 2.6.h, 5.w, 2.2.h),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(6.w), boxShadow: Hp.cardShadow),
      child: Column(
        children: [
          Text('scan_total'.tr(context), style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.muted)),
          SizedBox(height: 0.6.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('${scan.calories.round()}', style: TextStyle(fontSize: 34.sp, fontWeight: FontWeight.w900, color: Hp.ink, height: 1, letterSpacing: -1)),
              SizedBox(width: 1.5.w),
              Text('scan_kcal'.tr(context), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.orange)),
            ],
          ),
          SizedBox(height: 1.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.5.h),
            decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(20)),
            child: Text('${scan.grams.round()} g', style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w800, color: Hp.inkSoft)),
          ),
          SizedBox(height: 2.h),
          Row(
            children: [
              macro('protein_upper'.tr(context), '${scan.protein.round()}g', NexusPalette.protein),
              SizedBox(width: 2.5.w),
              macro('carbs_upper'.tr(context), '${scan.carbs.round()}g', NexusPalette.carbs),
              SizedBox(width: 2.5.w),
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
      margin: EdgeInsets.only(bottom: 1.4.h),
      padding: EdgeInsets.fromLTRB(4.w, 1.8.h, 4.w, 1.h),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
        border: unsure ? Border.all(color: Hp.warn.withValues(alpha: 0.45)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(3.5.w)),
                alignment: Alignment.center,
                child: Text(item.emoji, style: TextStyle(fontSize: 17.sp)),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name(locale), style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                    SizedBox(height: 0.3.h),
                    Text(
                      'P ${item.protein.round()} · C ${item.carbs.round()} · F ${item.fat.round()}',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(fontSize: 11.sp, fontWeight: FontWeight.w600, color: Hp.muted),
                    ),
                    if (unsure) ...[
                      SizedBox(height: 0.6.h),
                      _chip('scan_low_confidence'.tr(context), Hp.warn, Hp.warnBg),
                    ],
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${item.calories.round()}', style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.ink, height: 1.1)),
                  Text('scan_kcal'.tr(context), style: TextStyle(fontSize: 10.5.sp, fontWeight: FontWeight.w700, color: Hp.orange)),
                ],
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
          Row(
            children: [
              _stepButton(PhosphorIconsDuotone.minus, () => _setGrams(index, item.grams - step)),
              GestureDetector(
                onTap: () => _editGrams(index, item),
                child: Container(
                  margin: EdgeInsets.symmetric(horizontal: 2.w),
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.9.h),
                  decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(3.w)),
                  child: Text('${item.grams.round()} g', style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
                ),
              ),
              _stepButton(PhosphorIconsDuotone.plus, () => _setGrams(index, item.grams + step)),
              const Spacer(),
              IconButton(
                tooltip: 'delete'.tr(context),
                onPressed: () => _remove(index),
                icon: AppGlyph(PhosphorIconsDuotone.trash, size: 16.sp, color: Hp.danger),
              ),
            ],
          ),
          if (item.gramsLow != null && item.gramsHigh != null && item.gramsHigh! > item.gramsLow!)
            Padding(
              padding: EdgeInsets.only(top: 0.6.h),
              child: Text(
                'scan_range'.tr(context)
                    .replaceAll('{low}', '${item.gramsLow!.round()}')
                    .replaceAll('{high}', '${item.gramsHigh!.round()}'),
                style: TextStyle(fontSize: 11.sp, color: Hp.muted),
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
                    selectedColor: Hp.orangeBg,
                    onSelected: (_) => _setGrams(index, p.grams),
                  ),
              ],
            ),
          ],
          Divider(height: 2.h, color: Hp.line),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
              onPressed: () => _suggestToLibrary(item),
              icon: AppGlyph(PhosphorIconsDuotone.plusCircle, size: 14.sp, color: Hp.orange),
              label: Text('scan_suggest_library'.tr(context), style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w800, color: Hp.orange)),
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
        padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.3.h),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: TextStyle(fontSize: 10.5.sp, fontWeight: FontWeight.w800, color: fg)),
      );

  Widget _stepButton(DuoIcon icon, VoidCallback onTap) => Material(
        color: Hp.orangeBg,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 9.5.w,
            height: 9.5.w,
            child: Center(child: AppGlyph(icon, size: 14.sp, color: Hp.orange)),
          ),
        ),
      );

  Future<void> _editGrams(int index, ScannedFoodItem item) async {
    final ctrl = TextEditingController(text: item.grams.round().toString());
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Hp.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6.w)),
        title: Text(item.name(ref.read(localeProvider).languageCode), style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            suffixText: 'g',
            filled: true,
            fillColor: Hp.fill,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(3.w), borderSide: BorderSide.none),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('cancel'.tr(ctx), style: const TextStyle(color: Hp.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(ctrl.text.trim())),
            child: Text('save'.tr(ctx), style: const TextStyle(color: Hp.orange, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (value != null && value > 0) _setGrams(index, value);
  }

  Widget _buildHint(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(color: Hp.surface, borderRadius: BorderRadius.circular(5.w), boxShadow: Hp.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _iconTile(PhosphorIconsDuotone.pencilSimple, Hp.orange, size: 9.w),
              SizedBox(width: 2.5.w),
              Expanded(
                child: Text('scan_hint_label'.tr(context), style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
              ),
            ],
          ),
          SizedBox(height: 1.2.h),
          TextField(
            controller: _hint,
            maxLength: 200,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _reanalyze(),
            style: TextStyle(fontSize: 13.sp, color: Hp.ink),
            decoration: InputDecoration(
              hintText: 'scan_hint_placeholder'.tr(context),
              hintStyle: TextStyle(fontSize: 12.5.sp, color: Hp.faint),
              counterText: '',
              isDense: true,
              filled: true,
              fillColor: Hp.fill,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(3.w), borderSide: BorderSide.none),
            ),
          ),
          SizedBox(height: 1.h),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: Hp.orangeBg,
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.8.h),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              onPressed: _reanalyze,
              icon: AppGlyph(PhosphorIconsDuotone.arrowsClockwise, size: 13.sp, color: Hp.orange),
              label: Text('scan_reanalyze'.tr(context), style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.orange)),
            ),
          ),
        ],
      ),
    );
  }
}
