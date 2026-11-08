import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../data/body_data.dart';
import '../../providers/body_metrics_provider.dart';

/// «أكّد بياناتك» — the player's height, weight, goal, gender, birth date
/// and level, the numbers the automatic plan is computed from and the coach
/// reads.
///
/// Two faces:
///   • full — something is missing, or the player chose to edit: every field.
///   • quick — all there but not confirmed for [kBodyReconfirmDays] days:
///     "Still 82 kg, still building muscle?" with «تمام» and «عدّل».
///
/// Saving goes through the same notifier as the profile screen (both
/// documents, the weight history), then stamps bodyConfirmedAt.
class BodyDataSheet extends ConsumerStatefulWidget {
  const BodyDataSheet({super.key, this.quick = false, this.levelHint = ''});

  final bool quick;

  /// The level the player already picked for their plan (the setup
  /// wizard's first step) — put in so it is not asked twice. Empty: the
  /// saved body level.
  final String levelHint;

  /// Returns true when the player saved or confirmed.
  static Future<bool> show(
    BuildContext context, {
    bool quick = false,
    String levelHint = '',
  }) async {
    final r = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BodyDataSheet(quick: quick, levelHint: levelHint),
    );
    return r ?? false;
  }

  @override
  ConsumerState<BodyDataSheet> createState() => _BodyDataSheetState();
}

class _BodyDataSheetState extends ConsumerState<BodyDataSheet> {
  late bool _editing = !widget.quick;
  bool _prefilled = false;
  bool _saving = false;
  String? _error;

  final _height = TextEditingController();
  final _weight = TextEditingController();
  final _fat = TextEditingController();
  final _muscle = TextEditingController();
  String _goal = '';
  String _gender = '';
  String _level = '';
  DateTime? _birth;

  @override
  void dispose() {
    for (final c in [_height, _weight, _fat, _muscle]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _num(double v) =>
      v <= 0 ? '' : (v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1));

  void _prefill(BodyMetrics m) {
    if (_prefilled) return;
    _prefilled = true;
    _height.text = _num(m.height);
    _weight.text = _num(m.weight);
    _fat.text = _num(m.bodyFat);
    _muscle.text = _num(m.muscleMass);
    _goal = canonicalBodyGoal(m.goal);
    _gender = canonicalGender(m.gender);
    final hint = canonicalBodyLevel(widget.levelHint);
    _level = hint.isNotEmpty ? hint : canonicalBodyLevel(m.experienceLevel);
    _birth = DateTime.tryParse(m.dateOfBirth);
  }

  static int _ageOf(DateTime d) {
    final now = DateTime.now();
    var a = now.year - d.year;
    if (now.month < d.month || (now.month == d.month && now.day < d.day)) a--;
    return a;
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _confirmAsIs() async {
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid == null) return;
    setState(() => _saving = true);
    try {
      await markBodyDataConfirmed(uid);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      AppSnackbar.success(context, L.t('Thanks — noted', 'تمام، انسجّلت'));
    } catch (caught) {
      logIgnoredError(caught, 'profile.body_data_sheet');
      if (mounted) {
        setState(() {
          _saving = false;
          _error = L.t('Could not save', 'تعذّر الحفظ');
        });
      }
    }
  }

  Future<void> _save(BodyMetrics current) async {
    final height = double.tryParse(_height.text.trim()) ?? 0;
    final weight = double.tryParse(_weight.text.trim()) ?? 0;
    final fat = double.tryParse(_fat.text.trim());
    final muscle = double.tryParse(_muscle.text.trim());
    String? why;
    if (height < 100 || height > 250) {
      why = L.t('Height in cm, e.g. 175', 'الطول بالسنتيمتر، مثلاً ١٧٥');
    } else if (weight < 25 || weight > 300) {
      why = L.t('Weight in kg, e.g. 80', 'الوزن بالكيلو، مثلاً ٨٠');
    } else if (_goal.isEmpty) {
      why = L.t('Pick your goal', 'اختار هدفك');
    } else if (_gender.isEmpty) {
      why = L.t('Pick your gender', 'اختار الجنس');
    } else if (_birth == null) {
      why = L.t('Pick your birth date', 'اختار تاريخ ميلادك');
    } else if (_level.isEmpty) {
      why = L.t('Pick your level', 'اختار مستواك');
    }
    if (why != null) {
      setState(() => _error = why);
      return;
    }
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(bodyMetricsProvider.notifier).updateProfileMetrics(
            weight: weight,
            height: height,
            bodyFat: fat ?? current.bodyFat,
            muscleMass: muscle ?? current.muscleMass,
            age: _ageOf(_birth!),
            dateOfBirth: _date(_birth!),
            goal: _goal,
            gender: _gender,
            experienceLevel: _level,
          );
      await markBodyDataConfirmed(uid);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      AppSnackbar.success(context, L.t('Saved', 'انحفظت بياناتك'));
    } catch (caught) {
      logIgnoredError(caught, 'profile.body_data_sheet');
      if (mounted) {
        setState(() {
          _saving = false;
          _error = L.t('Could not save — try again', 'تعذّر الحفظ — جرّب كمان مرة');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(bodyMetricsProvider).asData?.value ?? const BodyMetrics();
    _prefill(m);
    final missing = m.missingRequiredLabels;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: 90.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
          children: _editing ? _full(m, missing) : _quick(m),
        ),
      ),
    );
  }

  // ── Quick: "still you?" ──────────────────────────────────────────────────

  List<Widget> _quick(BodyMetrics m) => [
        Text(
          L.t('Is this still you?', 'بياناتك لسا هيك؟'),
          style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink),
        ),
        SizedBox(height: 0.6.h),
        Text(
          L.t('Your plan is computed from these, and your coach sees them.',
              'خطتك بتنحسب من هالأرقام، ومدربك بيشوفها.'),
          style: TextStyle(fontSize: 13.5.sp, color: Hp.muted, height: 1.5),
        ),
        SizedBox(height: 1.8.h),
        _fact(PhosphorIconsDuotone.scales, L.t('Weight', 'الوزن'),
            '${_num(m.weight)} ${L.t('kg', 'كغ')}'),
        _fact(PhosphorIconsDuotone.ruler, L.t('Height', 'الطول'),
            '${_num(m.height)} ${L.t('cm', 'سم')}'),
        _fact(PhosphorIconsDuotone.flag, L.t('Goal', 'الهدف'), bodyGoalLabel(m.goal)),
        _fact(PhosphorIconsDuotone.barbell, L.t('Level', 'المستوى'),
            bodyLevelLabel(m.experienceLevel)),
        if (_error != null) _errorText(),
        SizedBox(height: 2.h),
        _primary(L.t('Yes, all correct', 'أيوه، كله صح'), _saving ? null : _confirmAsIs),
        SizedBox(height: 1.h),
        _secondary(L.t('Something changed — edit', 'في شي تغيّر — عدّل'),
            _saving ? null : () => setState(() => _editing = true)),
      ];

  Widget _fact(DuoIcon icon, String label, String value) => Container(
        margin: EdgeInsets.only(bottom: 1.h),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.4.h),
        decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(3.5.w)),
        child: Row(
          children: [
            AppGlyph(icon, size: 16.sp, color: Hp.orangeText),
            SizedBox(width: 3.w),
            Text(label, style: TextStyle(fontSize: 14.sp, color: Hp.inkSoft)),
            const Spacer(),
            Text(value,
                style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
          ],
        ),
      );

  // ── Full form ────────────────────────────────────────────────────────────

  List<Widget> _full(BodyMetrics m, List<String> missing) => [
        Text(
          L.t('Confirm your details', 'أكّد بياناتك'),
          style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink),
        ),
        SizedBox(height: 0.6.h),
        Text(
          missing.isEmpty
              ? L.t('Your plan is computed from these, and your coach sees the same.',
                  'خطتك بتنحسب من هالأرقام، ومدربك بيشوف نفسها.')
              : L.t('Missing: ${missing.join(', ')}. Your automatic plan needs them.',
                  'ناقص: ${missing.join('، ')}. خطتك التلقائية بتحتاجهم.'),
          style: TextStyle(
            fontSize: 13.5.sp,
            color: missing.isEmpty ? Hp.muted : Hp.orangeText,
            height: 1.5,
            fontWeight: missing.isEmpty ? FontWeight.w500 : FontWeight.w800,
          ),
        ),
        SizedBox(height: 2.h),
        Row(
          children: [
            Expanded(child: _numField(_height, L.t('Height (cm)', 'الطول (سم)'), decimals: false)),
            SizedBox(width: 3.w),
            Expanded(child: _numField(_weight, L.t('Weight (kg)', 'الوزن (كغ)'))),
          ],
        ),
        _label(L.t('Your goal', 'هدفك')),
        _chips(
          selected: _goal,
          options: {for (final g in kBodyGoals) g: bodyGoalLabel(g)},
          onTap: (v) => setState(() => _goal = v),
        ),
        _label(L.t('Gender', 'الجنس')),
        _chips(
          selected: _gender,
          options: {'male': L.t('Male', 'ذكر'), 'female': L.t('Female', 'أنثى')},
          onTap: (v) => setState(() => _gender = v),
        ),
        _label(L.t('Birth date', 'تاريخ الميلاد')),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _birth ?? DateTime(DateTime.now().year - 25),
              firstDate: DateTime(1940),
              lastDate: DateTime.now(),
            );
            if (picked != null) setState(() => _birth = picked);
          },
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
            decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(3.w)),
            child: Row(
              children: [
                AppGlyph(PhosphorIconsDuotone.cake, size: 16.sp, color: Hp.muted),
                SizedBox(width: 3.w),
                Text(
                  _birth == null
                      ? L.t('Pick a date', 'اختار التاريخ')
                      : '${_date(_birth!)} · ${_ageOf(_birth!)} ${L.t('yrs', 'سنة')}',
                  style: TextStyle(fontSize: 15.sp, color: Hp.ink, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
        _label(L.t('Training level', 'مستواك بالتمرين')),
        _chips(
          selected: _level,
          options: {for (final l in kBodyLevels) l: bodyLevelLabel(l)},
          onTap: (v) => setState(() => _level = v),
        ),
        _label(L.t('If you know them (optional)', 'إذا بتعرفهم (اختياري)')),
        Row(
          children: [
            Expanded(child: _numField(_fat, L.t('Body fat %', 'نسبة الدهون %'))),
            SizedBox(width: 3.w),
            Expanded(child: _numField(_muscle, L.t('Muscle (kg)', 'العضل (كغ)'))),
          ],
        ),
        if (_error != null) _errorText(),
        SizedBox(height: 2.2.h),
        _primary(
          _saving ? L.t('Saving…', 'جاري الحفظ…') : L.t('Save', 'احفظ'),
          _saving ? null : () => _save(m),
        ),
        SizedBox(height: 1.h),
        _secondary(L.t('Later', 'بعدين'),
            _saving ? null : () => Navigator.of(context).pop(false)),
      ];

  Widget _label(String t) => Padding(
        padding: EdgeInsets.only(top: 1.8.h, bottom: 0.9.h),
        child: Text(t,
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.inkSoft)),
      );

  Widget _numField(TextEditingController c, String label, {bool decimals = true}) =>
      TextField(
        controller: c,
        keyboardType: TextInputType.numberWithOptions(decimal: decimals),
        // Arabic-Indic digits would parse as nothing and save 0.
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(decimals ? r'[0-9.]' : r'[0-9]')),
        ],
        style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Hp.ink),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(fontSize: 13.5.sp, color: Hp.muted),
          filled: true,
          fillColor: Hp.fill,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.w),
            borderSide: BorderSide.none,
          ),
        ),
      );

  Widget _chips({
    required String selected,
    required Map<String, String> options,
    required ValueChanged<String> onTap,
  }) =>
      Wrap(
        spacing: 2.w,
        runSpacing: 1.h,
        children: [
          for (final e in options.entries)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(e.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.1.h),
                decoration: BoxDecoration(
                  color: selected == e.key ? Hp.orangeBg : Hp.fill,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: selected == e.key ? Hp.orange : Colors.transparent,
                    width: 1.6,
                  ),
                ),
                child: Text(
                  e.value,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: selected == e.key ? Hp.orangeText : Hp.ink,
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _errorText() => Padding(
        padding: EdgeInsets.only(top: 1.4.h),
        child: Text(_error!,
            style: TextStyle(fontSize: 14.sp, color: Hp.danger, fontWeight: FontWeight.w700)),
      );

  Widget _primary(String label, VoidCallback? onTap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.9.h),
          decoration: BoxDecoration(
            color: onTap == null ? Hp.fill : Hp.orange,
            borderRadius: BorderRadius.circular(99),
          ),
          alignment: Alignment.center,
          child: Text(label,
              style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.onOrange)),
        ),
      );

  Widget _secondary(String label, VoidCallback? onTap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 1.2.h),
          child: Center(
            child: Text(label,
                style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800, color: Hp.inkSoft)),
          ),
        ),
      );
}
