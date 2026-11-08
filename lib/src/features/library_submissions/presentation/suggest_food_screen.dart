import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../nutrition/data/food_repository.dart';
import '../data/library_submissions_repository.dart';
import '../domain/library_rules.dart';
import 'my_submissions_screen.dart';
import 'widgets/lib_form.dart';
import 'widgets/review_actions.dart';

/// Suggest a food the library lacks — or, with [review], the super admin's
/// view of one waiting for approval.
///
/// The fields a `foods` document carries, per ONE serving of a stated weight.
/// The calories have to agree with the macros (4/4/9 kcal per gram), here
/// and on the server.
class SuggestFoodScreen extends ConsumerStatefulWidget {
  const SuggestFoodScreen({
    super.key,
    this.initialName = '',
    this.review,
    this.prefill,
  });

  final String initialName;

  /// A food the form starts filled with, e.g. what the food-photo scanner
  /// worked out: name / nameAr / emoji, and calories, protein, carbs, fat,
  /// fiber per 100 g. The player can still edit everything before sending,
  /// and it goes to the super admin for approval like any suggestion.
  final Map<String, dynamic>? prefill;
  final LibrarySubmission? review;

  @override
  ConsumerState<SuggestFoodScreen> createState() => _SuggestFoodScreenState();
}

class _SuggestFoodScreenState extends ConsumerState<SuggestFoodScreen> {
  final _form = GlobalKey<FormState>();
  final _nameAr = TextEditingController();
  final _nameEn = TextEditingController();
  final _grams = TextEditingController(text: '100');
  final _label = TextEditingController();
  final _calories = TextEditingController();
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  final _fiber = TextEditingController();
  String _emoji = kFoodEmojis.first;
  bool _busy = false;

  bool get _reviewing => widget.review != null;

  @override
  void initState() {
    super.initState();
    final r = widget.review?.item;
    final p = widget.prefill;
    if (r == null && p != null) {
      String fmt1(Object? v) {
        if (v is! num) return '';
        final x = (v * 10).round() / 10;
        return x == x.roundToDouble() ? '${x.toInt()}' : '$x';
      }

      _nameAr.text = '${p['nameAr'] ?? ''}'.trim();
      _nameEn.text = '${p['name'] ?? ''}'.trim();
      _grams.text = '100';
      _calories.text = fmt1(p['calories']);
      _protein.text = fmt1(p['protein']);
      _carbs.text = fmt1(p['carbs']);
      _fat.text = fmt1(p['fat']);
      _fiber.text = fmt1(p['fiber']);
      if (kFoodEmojis.contains(p['emoji'])) _emoji = p['emoji'] as String;
      return;
    }
    if (r == null) {
      final n = widget.initialName;
      if (RegExp('[\u0600-\u06FF]').hasMatch(n)) {
        _nameAr.text = n;
      } else {
        _nameEn.text = n;
      }
      return;
    }
    String fmt(Object? v) {
      if (v is! num) return '';
      return v == v.roundToDouble() ? '${v.toInt()}' : '$v';
    }

    _nameAr.text = '${r['nameAr'] ?? ''}';
    final en = '${r['name'] ?? ''}';
    _nameEn.text = en == _nameAr.text ? '' : en;
    // servingSize is "100g" or "قطعة (150g)" — split back into its parts.
    final serving = '${r['servingSize'] ?? ''}';
    final m = RegExp(r'^(.*?)\s*\(?(\d+(?:\.\d+)?)g\)?$').firstMatch(serving);
    if (m != null) {
      _label.text = m.group(1)!.trim();
      _grams.text = m.group(2)!;
    }
    _calories.text = fmt(r['calories']);
    _protein.text = fmt(r['protein']);
    _carbs.text = fmt(r['carbs']);
    _fat.text = fmt(r['fat']);
    _fiber.text = fmt(r['fiber']);
    if (kFoodEmojis.contains(r['emoji'])) _emoji = r['emoji'] as String;
  }

  @override
  void dispose() {
    for (final c in [
      _nameAr, _nameEn, _grams, _label, _calories, _protein, _carbs, _fat,
      _fiber,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double _v(TextEditingController c) => parseLibNumber(c.text) ?? 0;

  Map<String, dynamic> _item() => {
        'name': _nameEn.text.trim(),
        'nameAr': _nameAr.text.trim(),
        'emoji': _emoji,
        'servingGrams': _v(_grams),
        'servingLabel': _label.text.trim(),
        'calories': _v(_calories),
        'protein': _v(_protein),
        'carbs': _v(_carbs),
        'fat': _v(_fat),
        'fiber': _v(_fiber),
      };

  ({double expected, bool ok}) get _check => caloriesCheck(
        calories: _v(_calories),
        protein: _v(_protein),
        carbs: _v(_carbs),
        fat: _v(_fat),
      );

  String? _numberProblem(String v, String field, double max, {bool required = true}) {
    if (v.isEmpty) return required ? L.t('Required', 'مطلوب') : null;
    final n = parseLibNumber(v);
    if (n == null) return L.t('$field: numbers only', '$field: أرقام فقط');
    if (n < 0 || n > max) return '$field: 0 – ${max.toInt()}';
    return null;
  }

  bool _validate() {
    if (!(_form.currentState?.validate() ?? false)) {
      AppSnackbar.auto(context, L.t('Check the highlighted fields', 'راجع الحقول المعلّمة بالأحمر'));
      return false;
    }
    final grams = _v(_grams);
    if (_v(_protein) + _v(_carbs) + _v(_fat) + _v(_fiber) > grams * 1.05) {
      AppSnackbar.auto(context, L.t(
        'Protein + carbs + fat + fibre is more than the serving weighs',
        'مجموع البروتين والكارب والدهون والألياف أكثر من وزن الحصة',
      ));
      return false;
    }
    final c = _check;
    if (!c.ok) {
      AppSnackbar.auto(context, L.t(
        "Calories don't match the macros (about ${c.expected.round()} expected)",
        'السعرات ما بتتطابق مع الماكروز (المتوقع تقريباً ${c.expected.round()})',
      ));
      return false;
    }
    return true;
  }

  /// A food the library (or this user's own list) already has under one of
  /// these names. The server checks the shared library too; this also
  /// catches a near spelling the search finds.
  Future<String?> _existing() async {
    final keys = {libNameKey(_nameEn.text), libNameKey(_nameAr.text)}
      ..removeWhere((k) => k.length < 2);
    final repo = ref.read(foodRepositoryProvider);
    for (final q in [_nameAr.text.trim(), _nameEn.text.trim()]) {
      if (q.isEmpty) continue;
      try {
        final page = await repo.search(q);
        for (final f in page.foods) {
          if (keys.contains(libNameKey(f.name)) ||
              (f.nameAr != null && keys.contains(libNameKey(f.nameAr!)))) {
            return f.localizedName(L.code);
          }
        }
      } catch (caught) {
        logIgnoredError(caught, 'library_submissions.suggest_food_screen');
        // The server's own duplicate check still runs.
      }
    }
    return null;
  }

  Future<void> _submit() async {
    if (!_validate()) return;
    setState(() => _busy = true);
    try {
      final dup = await _existing();
      if (dup != null) {
        if (mounted) {
          AppSnackbar.auto(context, L.t('Already in the library: "$dup"', 'موجود بالمكتبة: «$dup»'));
        }
        return;
      }
      await ref
          .read(librarySubmissionsRepositoryProvider)
          .submit(kind: 'food', item: _item());
      if (!mounted) return;
      await showSubmittedDialog(context, exercise: false);
      if (mounted) Navigator.of(context).pop();
    } on LibrarySubmissionException catch (e) {
      if (mounted) AppSnackbar.auto(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _check;
    final hasMacros = _protein.text.isNotEmpty ||
        _carbs.text.isNotEmpty ||
        _fat.text.isNotEmpty;
    return Form(
      key: _form,
      child: LibFormScaffold(
        title: _reviewing
            ? L.t('Review food', 'مراجعة طعام مقترح')
            : L.t('Suggest a food', 'اقترح طعام'),
        subtitle: _reviewing
            ? reviewSubtitle(widget.review!)
            : L.t(
                'It shows in your own search right away, and for everyone once the admin approves it.',
                'بيظهر ببحثك انت فوراً، ولباقي اللاعبين بعد موافقة الإدارة.',
              ),
        action: _reviewing ? null : const MySubmissionsAction(),
        bottom: _reviewing
            ? ReviewActions(
                submission: widget.review!,
                validate: _validate,
                item: _item,
              )
            : LibPrimaryButton(
                label: L.t('Send for approval', 'أرسل للموافقة'),
                busy: _busy,
                onPressed: _submit,
              ),
        children: [
          LibSection(
            title: L.t('Name', 'الاسم'),
            children: [
              LibTextField(
                controller: _nameAr,
                label: L.t('Name in Arabic', 'الاسم بالعربي'),
                maxLength: LibLimits.name,
                textDirection: TextDirection.rtl,
                validator: (v) {
                  if (v.isEmpty && _nameEn.text.trim().isEmpty) {
                    return L.t('Enter a name', 'اكتب اسم الطعام');
                  }
                  return nameProblem(v, L.t('Arabic name', 'الاسم بالعربي'));
                },
              ),
              LibTextField(
                controller: _nameEn,
                label: L.t('Name in English', 'الاسم بالإنجليزي'),
                helper: L.t('Optional', 'اختياري'),
                maxLength: LibLimits.name,
                textDirection: TextDirection.ltr,
                validator: (v) => nameProblem(
                  v,
                  L.t('English name', 'الاسم بالإنجليزي'),
                  latinOnly: true,
                ),
              ),
              Wrap(
                spacing: 1.5.w,
                runSpacing: 0.8.h,
                children: [
                  for (final e in kFoodEmojis)
                    ChoiceChip(
                      label: Text(e, style: TextStyle(fontSize: 16.sp)),
                      selected: e == _emoji,
                      selectedColor: Hp.orangeBg,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _emoji = e),
                    ),
                ],
              ),
              SizedBox(height: 1.4.h),
            ],
          ),
          LibSection(
            title: L.t('Serving', 'الحصة'),
            children: [
              LibTextField(
                controller: _grams,
                label: L.t('Serving weight (g)', 'وزن الحصة (غرام)'),
                number: true,
                validator: (v) {
                  final p = _numberProblem(v, L.t('Weight', 'الوزن'), 2000);
                  if (p != null) return p;
                  return (parseLibNumber(v) ?? 0) < 1
                      ? L.t('At least 1 g', 'غرام واحد على الأقل')
                      : null;
                },
              ),
              LibTextField(
                controller: _label,
                label: L.t('Serving description (optional)', 'وصف الحصة (اختياري)'),
                hint: L.t('1 piece, 1 cup…', 'حبة، كوب، صحن…'),
                maxLength: LibLimits.servingLabel,
                validator: (v) => nameProblem(v, L.t('Description', 'الوصف')),
              ),
            ],
          ),
          LibSection(
            title: L.t('Per serving', 'القيم الغذائية للحصة'),
            children: [
              LibTextField(
                controller: _calories,
                label: L.t('Calories (kcal)', 'السعرات (kcal)'),
                number: true,
                onChanged: (_) => setState(() {}),
                validator: (v) => _numberProblem(v, L.t('Calories', 'السعرات'), 3000),
              ),
              LibTextField(
                controller: _protein,
                label: L.t('Protein (g)', 'بروتين (غرام)'),
                number: true,
                onChanged: (_) => setState(() {}),
                validator: (v) => _numberProblem(v, L.t('Protein', 'البروتين'), 500),
              ),
              LibTextField(
                controller: _carbs,
                label: L.t('Carbs (g)', 'كربوهيدرات (غرام)'),
                number: true,
                onChanged: (_) => setState(() {}),
                validator: (v) => _numberProblem(v, L.t('Carbs', 'الكارب'), 500),
              ),
              LibTextField(
                controller: _fat,
                label: L.t('Fat (g)', 'دهون (غرام)'),
                number: true,
                onChanged: (_) => setState(() {}),
                validator: (v) => _numberProblem(v, L.t('Fat', 'الدهون'), 300),
              ),
              LibTextField(
                controller: _fiber,
                label: L.t('Fibre (g, optional)', 'ألياف (غرام، اختياري)'),
                number: true,
                validator: (v) => _numberProblem(v, L.t('Fibre', 'الألياف'), 200, required: false),
              ),
              if (hasMacros)
                Padding(
                  padding: EdgeInsets.only(bottom: 1.4.h),
                  child: Row(
                    children: [
                      AppGlyph(
                        c.ok ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.info,
                        size: 16.sp,
                        color: c.ok ? Hp.goodText : Hp.warn,
                      ),
                      SizedBox(width: 2.w),
                      Expanded(
                        child: Text(
                          L.t(
                            'From the macros: about ${c.expected.round()} kcal',
                            'حسب الماكروز: تقريباً ${c.expected.round()} سعرة',
                          ),
                          style: TextStyle(
                            fontSize: 13.sp,
                            color: c.ok ? Hp.goodText : Hp.warn,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() =>
                            _calories.text = '${c.expected.round()}'),
                        child: Text(
                          L.t('Use it', 'استخدمه'),
                          style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w800,
                            color: Hp.orangeText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
