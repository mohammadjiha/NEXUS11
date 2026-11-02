import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../../core/widgets/app_snackbar.dart';
import '../auth/data/auth_repository.dart';
import '../profile/providers/body_metrics_provider.dart';
import 'mirror_camera_screen.dart';
import 'mirror_data.dart';

/// After the shot: the numbers and a line that go with it. Weight and waist
/// also update the body metrics the rest of the app already tracks, so the
/// photo joins the existing progress log instead of living in an album.
class MirrorSaveScreen extends ConsumerStatefulWidget {
  const MirrorSaveScreen({super.key, required this.shot});
  final MirrorShot shot;

  @override
  ConsumerState<MirrorSaveScreen> createState() => _MirrorSaveScreenState();
}

class _MirrorSaveScreenState extends ConsumerState<MirrorSaveScreen> {
  late MirrorPose _pose = widget.shot.pose;
  final _weight = TextEditingController();
  final _waist = TextEditingController();
  final _chest = TextEditingController();
  final _arm = TextEditingController();
  final _hips = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;
  bool _prefilled = false;

  static List<String> get _quickNotes => [
    L.t('I got stronger', 'زادت قوتي'),
    L.t('Sticking to my diet', 'صرت ألتزم بالأكل'),
    L.t('Sleeping better', 'نومي أحسن'),
    L.t('More energy', 'طاقتي أعلى'),
    L.t('Clothes fit looser', 'أواعيي صارت أوسع'),
  ];

  @override
  void dispose() {
    for (final c in [_weight, _waist, _chest, _arm, _hips, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(TextEditingController c) {
    final v = double.tryParse(c.text.trim().replaceAll(',', '.'));
    return v != null && v > 0 ? v : null;
  }

  String _fmt(double v) => v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

  Future<void> _save() async {
    final me = ref.read(currentUserModelProvider).asData?.value;
    if (me == null || _busy) return;
    setState(() => _busy = true);
    try {
      final share = ref.read(mirrorShareProvider).asData?.value ?? false;
      final w = _num(_weight), waist = _num(_waist);
      await MirrorApi.add(
        uid: me.uid,
        image: widget.shot.file,
        pose: _pose,
        share: share,
        weight: w,
        waist: waist,
        chest: _num(_chest),
        arm: _num(_arm),
        hips: _num(_hips),
        note: _note.text,
      );
      // Into the existing progress log (body_composition + the dated history).
      final cur = ref.read(bodyMetricsProvider).asData?.value;
      if ((w != null && w != cur?.weight) || (waist != null && waist != cur?.waist)) {
        await ref.read(bodyMetricsProvider.notifier).updateMetrics(weight: w, waist: waist);
      }
      if (!mounted) return;
      AppSnackbar.auto(context, L.t('This week\'s photo is saved ✅', 'انحفظت صورة الأسبوع ✅'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) AppSnackbar.auto(context, L.t('Not saved: $e', 'ما انحفظت: $e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_prefilled) {
      final m = ref.watch(bodyMetricsProvider).asData?.value;
      if (m != null) {
        _prefilled = true;
        if (m.weight > 0) _weight.text = _fmt(m.weight);
        if (m.waist > 0) _waist.text = _fmt(m.waist);
      }
    }
    final share = ref.watch(mirrorShareProvider).asData?.value ?? false;

    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.hero,
        foregroundColor: Colors.white,
        title: Text(L.t('This week\'s photo', 'صورة الأسبوع'),
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Colors.white)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4.w),
              child: Image.file(widget.shot.file, height: 38.h, fit: BoxFit.cover),
            ),
          ),
          SizedBox(height: 1.6.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final p in MirrorPose.values)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 1.w),
                  child: ChoiceChip(
                    label: Text(p.label, style: TextStyle(fontSize: 14.sp)),
                    selected: _pose == p,
                    selectedColor: Hp.orangeBg,
                    onSelected: (_) => setState(() => _pose = p),
                  ),
                ),
            ],
          ),
          SizedBox(height: 2.h),
          _label(L.t('Weight & measurements (optional)', 'الوزن والقياسات (اختياري)')),
          Container(
            padding: EdgeInsets.all(3.5.w),
            decoration: Hp.card,
            child: Column(children: [
              Row(children: [
                Expanded(child: _field(_weight, L.t('Weight', 'الوزن'), L.t('kg', 'كغ'))),
                SizedBox(width: 3.w),
                Expanded(child: _field(_waist, L.t('Waist', 'الخصر'), L.t('cm', 'سم'))),
              ]),
              SizedBox(height: 1.2.h),
              Row(children: [
                Expanded(child: _field(_chest, L.t('Chest', 'الصدر'), L.t('cm', 'سم'))),
                SizedBox(width: 3.w),
                Expanded(child: _field(_arm, L.t('Arm', 'الذراع'), L.t('cm', 'سم'))),
                SizedBox(width: 3.w),
                Expanded(child: _field(_hips, L.t('Hips', 'الورك'), L.t('cm', 'سم'))),
              ]),
            ]),
          ),
          SizedBox(height: 2.h),
          _label(L.t('How do you feel this week?', 'شو حاسس هالأسبوع؟')),
          Wrap(spacing: 2.w, runSpacing: 0.8.h, children: [
            for (final q in _quickNotes)
              ActionChip(
                label: Text(q, style: TextStyle(fontSize: 14.sp)),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Hp.line),
                onPressed: () {
                  final t = _note.text.trim();
                  _note.text = t.isEmpty ? q : L.t('$t, $q', '$t، $q');
                },
              ),
          ]),
          SizedBox(height: 1.h),
          TextField(
            controller: _note,
            maxLength: 200,
            maxLines: 2,
            style: TextStyle(fontSize: 14.sp),
            decoration: InputDecoration(
              hintText: L.t('A short note…', 'ملاحظة قصيرة…'),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(3.w),
                borderSide: const BorderSide(color: Hp.line),
              ),
            ),
          ),
          Row(children: [
            AppGlyph(share ? PhosphorIconsDuotone.eye : PhosphorIconsDuotone.lock,
                size: 16.sp, color: share ? Hp.blueText : Hp.goodText),
            SizedBox(width: 2.w),
            Expanded(
              child: Text(
                share ? L.t('Your coach can see this photo (change it in privacy)', 'مدربك بيقدر يشوف هالصورة (غيّرها من الإعدادات)') : L.t('Private to you — nobody else sees it', 'خاصة إلك بس — ما حدا بيشوفها'),
                style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
              ),
            ),
          ]),
          SizedBox(height: 2.h),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Hp.orange,
              padding: EdgeInsets.symmetric(vertical: 1.8.h),
            ),
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(L.t('Save', 'احفظ'),
                    style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }

  Widget _label(String t) => Padding(
    padding: EdgeInsets.only(bottom: 1.h),
    child: Text(t,
        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
  );

  Widget _field(TextEditingController c, String label, String unit) => TextField(
    controller: c,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800),
    decoration: InputDecoration(
      labelText: label,
      suffixText: unit,
      isDense: true,
      filled: true,
      fillColor: Hp.fill,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(2.5.w),
        borderSide: BorderSide.none,
      ),
    ),
  );
}
