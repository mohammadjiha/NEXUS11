import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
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
  const BodyDataSheet({super.key, this.quick = false});

  final bool quick;

  /// Returns true when the player saved or confirmed.
  static Future<bool> show(BuildContext context, {bool quick = false}) async {
    final r = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BodyDataSheet(quick: quick),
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
    _level = canonicalBodyLevel(m.experienceLevel);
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
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    setState(() => _saving = true);
    try {
      await markBodyDataConfirmed(uid);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      AppSnackbar.success(context, L.t('Thanks — noted', 'تمام، انسجّلت'));
    } catch (_) {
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
    final uid = FirebaseAuth.instance.currentUser?.uid;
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
    } catch (_) {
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
          style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink),
        ),
        SizedBox(height: 0.6.h),
        Text(
          L.t('Your plan is computed from these, and your coach sees them.',
              'خطتك بتنحسب من هالأرقام، ومدربك بيشوفها.'),
          style: TextStyle(fontSize: 13.5.sp, color: Ax.muted, height: 1.5),
        ),
        SizedBox(height: 1.8.h),
        _fact(Icons.monitor_weight_outlined, L.t('Weight', 'الوزن'),
            '${_num(m.weight)} ${L.t('kg', 'كغ')}'),
        _fact(Icons.height_rounded, L.t('Height', 'الطول'),
            '${_num(m.height)} ${L.t('cm', 'سم')}'),
        _fact(Icons.flag_outlined, L.t('Goal', 'الهدف'), bodyGoalLabel(m.goal)),
        _fact(Icons.fitness_center_rounded, L.t('Level', 'المستوى'),
            bodyLevelLabel(m.experienceLevel)),
        if (_error != null) _errorText(),
        SizedBox(height: 2.h),
        _primary(L.t('Yes, all correct', 'أيوه، كله صح'), _saving ? null : _confirmAsIs),
        SizedBox(height: 1.h),
        _secondary(L.t('Something changed — edit', 'في شي تغيّر — عدّل'),
            _saving ? null : () => setState(() => _editing = true)),
      ];

  Widget _fact(IconData icon, String label, String value) => Container(
        margin: EdgeInsets.only(bottom: 1.h),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.4.h),
        decoration: BoxDecoration(color: Ax.fill, borderRadius: BorderRadius.circular(3.5.w)),
        child: Row(
          children: [
            Icon(icon, size: 16.sp, color: Ax.orangeText),
            SizedBox(width: 3.w),
            Text(label, style: TextStyle(fontSize: 14.sp, color: Ax.inkSoft)),
            const Spacer(),
            Text(value,
                style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
          ],
        ),
      );

  // ── Full form ────────────────────────────────────────────────────────────

  List<Widget> _full(BodyMetrics m, List<String> missing) => [
        Text(
          L.t('Confirm your details', 'أكّد بياناتك'),
          style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink),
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
            color: missing.isEmpty ? Ax.muted : Ax.orangeText,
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
            decoration: BoxDecoration(color: Ax.fill, borderRadius: BorderRadius.circular(3.w)),
            child: Row(
              children: [
                Icon(Icons.cake_outlined, size: 16.sp, color: Ax.muted),
                SizedBox(width: 3.w),
                Text(
                  _birth == null
                      ? L.t('Pick a date', 'اختار التاريخ')
                      : '${_date(_birth!)} · ${_ageOf(_birth!)} ${L.t('yrs', 'سنة')}',
                  style: TextStyle(fontSize: 15.sp, color: Ax.ink, fontWeight: FontWeight.w700),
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
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.inkSoft)),
      );

  Widget _numField(TextEditingController c, String label, {bool decimals = true}) =>
      TextField(
        controller: c,
        keyboardType: TextInputType.numberWithOptions(decimal: decimals),
        // Arabic-Indic digits would parse as nothing and save 0.
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(decimals ? r'[0-9.]' : r'[0-9]')),
        ],
        style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Ax.ink),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(fontSize: 13.5.sp, color: Ax.muted),
          filled: true,
          fillColor: Ax.fill,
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
                  color: selected == e.key ? Ax.orangeBg : Ax.fill,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: selected == e.key ? Ax.orange : Colors.transparent,
                    width: 1.6,
                  ),
                ),
                child: Text(
                  e.value,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: selected == e.key ? Ax.orangeText : Ax.ink,
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _errorText() => Padding(
        padding: EdgeInsets.only(top: 1.4.h),
        child: Text(_error!,
            style: TextStyle(fontSize: 14.sp, color: Ax.danger, fontWeight: FontWeight.w700)),
      );

  Widget _primary(String label, VoidCallback? onTap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.9.h),
          decoration: BoxDecoration(
            color: onTap == null ? Ax.fill : Ax.orange,
            borderRadius: BorderRadius.circular(99),
          ),
          alignment: Alignment.center,
          child: Text(label,
              style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Ax.onOrange)),
        ),
      );

  Widget _secondary(String label, VoidCallback? onTap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 1.2.h),
          child: Center(
            child: Text(label,
                style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800, color: Ax.inkSoft)),
          ),
        ),
      );
}

/// Put once on the player's home screen. Shortly after it opens, it asks —
/// once per app session — for the body data when something is missing, and
/// at most once a day for the quick "still you?" when the data has not been
/// confirmed for [kBodyReconfirmDays] days. Players only.
///
/// It decides from the two documents read fresh (not the cached metrics,
/// which carry no confirmation date): a value present on either counts as
/// present — the sign-in reconcile copies it across.
class BodyDataPrompt extends ConsumerStatefulWidget {
  const BodyDataPrompt({super.key});

  @override
  ConsumerState<BodyDataPrompt> createState() => _BodyDataPromptState();
}

class _BodyDataPromptState extends ConsumerState<BodyDataPrompt> {
  static final _askedThisSession = <String>{};

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1500), _check);
  }

  Future<void> _check() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (!mounted || uid == null || _askedThisSession.contains(uid)) return;
    try {
      final db = FirebaseFirestore.instance;
      final userSnap = await db.collection('users').doc(uid).get();
      final u = userSnap.data() ?? const <String, dynamic>{};
      if ('${u['role'] ?? ''}'.toLowerCase() != 'player') return;
      final m = (await db
                  .collection('users')
                  .doc(uid)
                  .collection('metrics')
                  .doc('body_composition')
                  .get())
              .data() ??
          const <String, dynamic>{};
      double n(Object? v) => (v as num?)?.toDouble() ?? 0;
      String s(Object? v) => (v as String?) ?? '';
      final missing = missingBodyEssentials(
        weight: n(m['weight']) > 0 ? n(m['weight']) : n(u['weight']),
        height: n(m['height']) > 0 ? n(m['height']) : n(u['height']),
        goal: s(m['goal']).isNotEmpty ? s(m['goal']) : s(u['goal']),
        gender: s(m['gender']).isNotEmpty ? s(m['gender']) : s(u['gender']),
        hasBirth: s(m['dateOfBirth']).isNotEmpty ||
            u['dateOfBirth'] != null ||
            n(m['age']) > 0,
      );
      final confirmed = [bodyTime(u['bodyConfirmedAt']), bodyTime(m['bodyConfirmedAt'])]
          .whereType<DateTime>()
          .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
      final state = bodyDataState(missing: missing, confirmedAt: confirmed);
      if (state == BodyDataState.ok) return;

      if (state == BodyDataState.stale) {
        // The quick check at most once a day.
        final prefs = await SharedPreferences.getInstance();
        final key = 'body_quick_prompt_day_$uid';
        final today = DateTime.now().toIso8601String().substring(0, 10);
        if (prefs.getString(key) == today) return;
        await prefs.setString(key, today);
      }
      if (!mounted) return;
      _askedThisSession.add(uid);
      await BodyDataSheet.show(context, quick: state == BodyDataState.stale);
    } catch (e) {
      debugPrint('BodyDataPrompt: $e');
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
