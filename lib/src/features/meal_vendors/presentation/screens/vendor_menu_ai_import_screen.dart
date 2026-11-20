import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../data/meal_vendor_repository.dart';
import '../../domain/models/meal_vendor_models.dart';

// ─────────────────────────────────────────────────────────────────────────────
// استيراد المنيو من صورة أو PDF أو واتساب.
//
// The kitchen gives us its current menu — a photo, a PDF, or the text it
// already sends on WhatsApp — and extractMenuDraft returns names and prices.
// That becomes an editable draft here. Saving writes the dishes HIDDEN
// (isActive false, isDraft true): nothing is published, and no calories,
// macros or allergens are guessed. Each draft is completed and confirmed by
// the kitchen in the normal dish editor before a player can see it.
// ─────────────────────────────────────────────────────────────────────────────

class _Draft {
  _Draft({required String name, required String price, required String category, this.description = ''})
      : name = TextEditingController(text: name),
        price = TextEditingController(text: price),
        category = TextEditingController(text: category);
  final TextEditingController name;
  final TextEditingController price;
  final TextEditingController category;
  final String description;
  bool keep = true;

  void dispose() {
    name.dispose();
    price.dispose();
    category.dispose();
  }
}

class VendorMenuAiImportScreen extends ConsumerStatefulWidget {
  const VendorMenuAiImportScreen({super.key, required this.vendorId});

  final String vendorId;

  @override
  ConsumerState<VendorMenuAiImportScreen> createState() => _VendorMenuAiImportScreenState();
}

class _VendorMenuAiImportScreenState extends ConsumerState<VendorMenuAiImportScreen> {
  final _paste = TextEditingController();
  final List<_Draft> _drafts = [];
  bool _reading = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _paste.dispose();
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> _fromImage(ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, maxWidth: 2200, imageQuality: 85);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    final lower = x.path.toLowerCase();
    await _extract(
      bytes: bytes,
      mime: lower.endsWith('.png') ? 'image/png' : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg'),
    );
  }

  Future<void> _fromPdf() async {
    final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf'], withData: true);
    final bytes = r?.files.firstOrNull?.bytes;
    if (bytes == null) return;
    if (bytes.length > 10 * 1024 * 1024) {
      setState(() => _error = L.t('The PDF is too big (max 10 MB)', 'الملف كبير (أكثر إشي ١٠ ميجا)'));
      return;
    }
    await _extract(bytes: bytes, mime: 'application/pdf');
  }

  Future<void> _fromText() async {
    if (_paste.text.trim().length < 5) {
      setState(() => _error = L.t('Paste your menu text first', 'الصق نص المنيو أول'));
      return;
    }
    await _extract(text: _paste.text.trim());
  }

  Future<void> _extract({Uint8List? bytes, String? mime, String? text}) async {
    setState(() {
      _reading = true;
      _error = null;
    });
    try {
      final items = await ref.read(mealVendorRepositoryProvider).extractMenuDraft(
            text: text,
            fileBase64: bytes == null ? null : base64Encode(bytes),
            mimeType: mime,
          );
      if (!mounted) return;
      setState(() {
        for (final it in items.whereType<Map<dynamic, dynamic>>()) {
          final p = it['price'];
          _drafts.add(_Draft(
            name: '${it['name'] ?? ''}',
            price: p is num ? p.toString() : '',
            category: '${it['category'] ?? ''}',
            description: '${it['description'] ?? ''}',
          ));
        }
        _reading = false;
        if (items.isEmpty) {
          _error = L.t('No dishes found — try a clearer photo', 'ما لقينا أصناف — جرّب صورة أوضح');
        }
      });
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() {
        _reading = false;
        _error = switch (e.message ?? '') {
          final m when m.startsWith('AI_RATE_LIMITED') =>
            L.t('Too many tries — wait a minute', 'محاولات كثير — استنى دقيقة'),
          'AI_QUOTA_EXCEEDED' => L.t('Reading is unavailable right now', 'القراءة مش متاحة هلأ'),
          'AI_DAILY_LIMIT' || 'AI_BUDGET_REACHED' =>
            L.t('Daily AI limit reached — try again tomorrow', 'وصلت حد الذكاء الاصطناعي اليومي — جرّب بكرا'),
          _ => L.t('Could not read the menu (${e.code})', 'ما قدرنا نقرأ المنيو (${e.code})'),
        };
      });
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.vendor_menu_ai_import_screen');
      if (mounted) {
        setState(() {
          _reading = false;
          _error = L.t('Could not read the menu', 'ما قدرنا نقرأ المنيو');
        });
      }
    }
  }

  Future<void> _save() async {
    final keep = _drafts.where((d) => d.keep && d.name.text.trim().isNotEmpty).toList();
    if (keep.isEmpty) return;
    setState(() => _saving = true);
    try {
      await ref.read(mealVendorRepositoryProvider).addProducts([
        for (final d in keep)
          VendorProduct(
            id: '',
            vendorId: widget.vendorId,
            name: d.name.text.trim(),
            description: d.description,
            kind: MealPlanKind.singleMeal,
            price: double.tryParse(d.price.text.trim().replaceAll('٫', '.')) ?? 0,
            category: d.category.text.trim(),
            // Hidden until the kitchen completes calories, macros and
            // allergens in the dish editor and saves it.
            isActive: false,
            isDraft: true,
          ),
      ]);
      if (!mounted) return;
      Navigator.pop(context);
      AppSnackbar.success(
        context,
        L.t('${keep.length} drafts saved (hidden) — complete each one to publish it',
            'انحفظت ${keep.length} مسودة (مخفية) — كمّل كل صنف عشان ينشر'),
      );
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.vendor_menu_ai_import_screen');
      if (mounted) {
        setState(() => _saving = false);
        AppSnackbar.error(context, L.t('Could not save', 'تعذّر الحفظ'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final kept = _drafts.where((d) => d.keep).length;
    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        Container(
          width: double.infinity,
          color: Ax.hero,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 2.2.h),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20.sp),
                ),
                Text(L.t('Import your menu', 'استورد منيو مطبخك'),
                    style: TextStyle(color: Colors.white, fontSize: 21.sp, fontWeight: FontWeight.w900)),
                SizedBox(height: 0.5.h),
                Text(
                  L.t('A photo, a PDF or your WhatsApp menu text → names and prices as a draft. Nothing is published, and calories and allergens are yours to fill in.',
                      'صورة أو PDF أو نص المنيو من واتساب ← أسماء وأسعار كمسودة. ما بينشر إشي، والسعرات والحساسية إنت بتعبّيها.'),
                  style: TextStyle(color: Ax.onHeroMuted, fontSize: 13.5.sp, height: 1.45),
                ),
              ]),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 3.h),
            children: [
              if (_drafts.isEmpty) ...[
                Row(children: [
                  Expanded(child: _source(Icons.photo_library_rounded, L.t('Photo', 'صورة'), () => _fromImage(ImageSource.gallery))),
                  SizedBox(width: 2.5.w),
                  Expanded(child: _source(Icons.photo_camera_rounded, L.t('Camera', 'كاميرا'), () => _fromImage(ImageSource.camera))),
                  SizedBox(width: 2.5.w),
                  Expanded(child: _source(Icons.picture_as_pdf_rounded, 'PDF', _fromPdf)),
                ]),
                SizedBox(height: 2.h),
                Container(
                  padding: EdgeInsets.all(4.w),
                  decoration: Ax.card,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Icon(Icons.chat_rounded, color: Ax.goodText, size: 17.sp),
                      SizedBox(width: 2.w),
                      Text(L.t('Or paste it from WhatsApp', 'أو الصقه من واتساب'),
                          style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
                    ]),
                    SizedBox(height: 1.h),
                    TextField(
                      controller: _paste,
                      minLines: 4,
                      maxLines: 10,
                      style: TextStyle(fontSize: 14.sp, color: Ax.ink),
                      decoration: InputDecoration(
                        hintText: L.t('Chicken bowl – 4.5\nSalmon salad – 6…', 'بول دجاج - 4.5\nسلطة سلمون - 6…'),
                        filled: true,
                        fillColor: Ax.fill,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                    SizedBox(height: 1.2.h),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Ax.orange,
                        padding: EdgeInsets.symmetric(vertical: 1.5.h),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _reading ? null : _fromText,
                      child: Text(L.t('Read the text', 'اقرأ النص'),
                          style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900)),
                    ),
                  ]),
                ),
              ],
              if (_reading)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 3.h),
                  child: Column(children: [
                    const CircularProgressIndicator(color: Ax.orange),
                    SizedBox(height: 1.4.h),
                    Text(L.t('Reading your menu…', 'عم نقرأ المنيو…'),
                        style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
                  ]),
                ),
              if (_error != null)
                Container(
                  margin: EdgeInsets.only(top: 1.5.h),
                  padding: EdgeInsets.all(3.5.w),
                  decoration: BoxDecoration(color: Ax.dangerBg, borderRadius: BorderRadius.circular(12)),
                  child: Text(_error!,
                      style: TextStyle(fontSize: 14.sp, color: Ax.danger, fontWeight: FontWeight.w800)),
                ),
              if (_drafts.isNotEmpty) ...[
                Container(
                  padding: EdgeInsets.all(3.5.w),
                  margin: EdgeInsets.only(bottom: 1.5.h),
                  decoration: BoxDecoration(color: Ax.orangeBg, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    L.t('Check each name and price. Untick what you don\'t sell. They\'ll be saved hidden — you add calories and allergens next.',
                        'راجع كل اسم وسعر. شيل الصح عن يلي ما بتبيعه. بينحفظوا مخفيين — وبعدين بتضيف السعرات والحساسية.'),
                    style: TextStyle(fontSize: 13.5.sp, color: Ax.orangeText, fontWeight: FontWeight.w800, height: 1.4),
                  ),
                ),
                for (final d in _drafts) _draftRow(d),
              ],
            ],
          ),
        ),
        if (_drafts.isNotEmpty)
          Container(
            decoration: BoxDecoration(color: Colors.white, boxShadow: Ax.cardShadow),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(4.w, 1.2.h, 4.w, 1.2.h),
                child: SizedBox(
                  width: double.infinity,
                  height: 6.4.h,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Ax.orange,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _saving || kept == 0 ? null : _save,
                    child: Text(L.t('Save $kept as drafts', 'احفظ $kept كمسودة'),
                        style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900)),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _draftRow(_Draft d) => Opacity(
        opacity: d.keep ? 1 : 0.45,
        child: Container(
          margin: EdgeInsets.only(bottom: 1.h),
          padding: EdgeInsets.fromLTRB(1.w, 1.h, 3.w, 1.h),
          decoration: Ax.card,
          child: Row(children: [
            Checkbox(
              value: d.keep,
              activeColor: Ax.orange,
              onChanged: (v) => setState(() => d.keep = v ?? false),
            ),
            Expanded(
              flex: 5,
              child: Column(children: [
                _mini(d.name, L.t('Name', 'الاسم')),
                SizedBox(height: 0.6.h),
                _mini(d.category, L.t('Section', 'القسم')),
              ]),
            ),
            SizedBox(width: 2.w),
            Expanded(flex: 2, child: _mini(d.price, L.t('JD', 'د.أ'), number: true)),
          ]),
        ),
      );

  Widget _mini(TextEditingController c, String hint, {bool number = false}) => TextField(
        controller: c,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Ax.ink),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: TextStyle(fontSize: 13.sp, color: Ax.faint),
          filled: true,
          fillColor: Ax.fill,
          contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        ),
      );

  Widget _source(IconData icon, String label, VoidCallback onTap) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _reading ? null : onTap,
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 2.2.h),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Ax.line),
            ),
            child: Column(children: [
              Icon(icon, color: Ax.orange, size: 22.sp),
              SizedBox(height: 0.8.h),
              Text(label, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
            ]),
          ),
        ),
      );
}
