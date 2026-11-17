import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import 'mirror_data.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

String mirrorDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

/// A progress photo loaded through Storage (so the rules decide who sees it).
class MirrorImage extends StatelessWidget {
  const MirrorImage(this.photo, {super.key, this.fit = BoxFit.cover});
  final MirrorPhoto photo;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: mirrorImageUrl(photo.storagePath),
    builder: (_, s) {
      if (s.hasError) {
        return Container(
          color: Hp.fill,
          alignment: Alignment.center,
          child: const AppGlyph(PhosphorIconsDuotone.lock, color: Hp.faint),
        );
      }
      if (!s.hasData) return Container(color: Hp.fill);
      // Decode at the size it is drawn, not the camera's full resolution: a
      // grid of week thumbnails used to hold every 1600px photo in memory.
      return LayoutBuilder(builder: (context, c) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final w = c.maxWidth.isFinite ? (c.maxWidth * dpr).round() : null;
        return CachedNetworkImage(
        imageUrl: s.data!,
        fit: fit,
        memCacheWidth: w,
        placeholder: (_, _) => Container(color: Hp.fill),
        errorWidget: (_, _, _) => Container(
          color: Hp.fill,
          alignment: Alignment.center,
          child: const AppGlyph(PhosphorIconsDuotone.imageBroken, color: Hp.faint),
        ),
      );
      });
    },
  );
}

/// Two photos: a draggable divider over one frame, or the two side by side,
/// with every number that changed between them — and what was done between.
class MirrorCompareScreen extends StatefulWidget {
  const MirrorCompareScreen({
    super.key,
    required this.uid,
    required this.photos,
    this.before,
    this.after,
  });

  final String uid;
  final List<MirrorPhoto> photos; // oldest first
  final MirrorPhoto? before;
  final MirrorPhoto? after;

  @override
  State<MirrorCompareScreen> createState() => _MirrorCompareScreenState();
}

class _MirrorCompareScreenState extends State<MirrorCompareScreen> {
  late MirrorPhoto _a;
  late MirrorPhoto _b;
  bool _slider = true;
  double _split = 0.5;
  Future<int>? _workouts;

  @override
  void initState() {
    super.initState();
    final p = widget.photos;
    _b = widget.after ?? p.last;
    // Default "before": the first photo of the same pose.
    _a = widget.before ??
        p.firstWhere((x) => x.pose == _b.pose && x.id != _b.id,
            orElse: () => p.first);
    _loadWorkouts();
  }

  void _loadWorkouts() {
    final from = _a.takenAt.isBefore(_b.takenAt) ? _a.takenAt : _b.takenAt;
    final to = _a.takenAt.isBefore(_b.takenAt) ? _b.takenAt : _a.takenAt;
    _workouts = MirrorApi.workoutsBetween(widget.uid, from, to).catchError((_) => -1);
  }

  Future<void> _pick(bool before) async {
    final chosen = await showModalBottomSheet<MirrorPhoto>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (ctx) => Padding(
        padding: EdgeInsets.all(4.w),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(before ? L.t('Pick the “before” photo', 'اختار صورة «قبل»') : L.t('Pick the “after” photo', 'اختار صورة «بعد»'),
              style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
          SizedBox(height: 1.5.h),
          SizedBox(
            height: 26.h,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: widget.photos.length,
              separatorBuilder: (_, _) => SizedBox(width: 2.w),
              itemBuilder: (_, i) {
                final p = widget.photos[i];
                return GestureDetector(
                  onTap: () => Navigator.pop(ctx, p),
                  child: Column(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3.w),
                      child: SizedBox(width: 28.w, height: 20.h, child: MirrorImage(p)),
                    ),
                    SizedBox(height: 0.5.h),
                    Text('${mirrorDate(p.takenAt)} · ${p.pose.label}',
                        style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                  ]),
                );
              },
            ),
          ),
        ]),
      ),
    );
    if (chosen == null) return;
    setState(() {
      if (before) {
        _a = chosen;
      } else {
        _b = chosen;
      }
      _loadWorkouts();
    });
  }

  @override
  Widget build(BuildContext context) {
    final days = _b.takenAt.difference(_a.takenAt).inDays.abs();
    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.hero,
        foregroundColor: Colors.white,
        title: Text(L.t('Compare', 'قارن'), style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Colors.white)),
        actions: [
          IconButton(
            tooltip: _slider ? L.t('Side by side', 'جنب بعض') : L.t('Slider', 'خط سحب'),
            icon: AppGlyph(_slider ? PhosphorIconsDuotone.columns : PhosphorIconsDuotone.columns),
            onPressed: () => setState(() => _slider = !_slider),
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
        children: [
          Row(children: [
            Expanded(child: _pickerButton(true, _a)),
            SizedBox(width: 3.w),
            Expanded(child: _pickerButton(false, _b)),
          ]),
          SizedBox(height: 1.5.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(4.w),
            child: AspectRatio(
              aspectRatio: _slider ? 3 / 4 : 3 / 2,
              child: _slider ? _sliderView() : _sideBySide(),
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            days == 0 ? L.t('Same day', 'نفس اليوم') : L.t('$days days apart', 'الفرق: $days يوم'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.sp, color: Hp.muted),
          ),
          SizedBox(height: 2.h),
          _numbers(),
          SizedBox(height: 1.5.h),
          FutureBuilder<int>(
            future: _workouts,
            builder: (_, s) {
              final n = s.data;
              if (n == null || n < 0) return const SizedBox.shrink();
              return Container(
                padding: EdgeInsets.all(4.w),
                decoration: BoxDecoration(
                  color: Hp.hero,
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: Row(children: [
                  AppIcon(AppIcons.workoutToday, size: (22.sp) * 1.3),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Text(
                      n == 0
                          ? L.t('No workouts logged between the two photos', 'ما في تمارين مسجّلة بين الصورتين')
                          : L.t('$n workouts between the two photos', 'بين الصورتين: $n تمرين'),
                      style: TextStyle(color: Colors.white, fontSize: 14.sp, fontWeight: FontWeight.w800),
                    ),
                  ),
                ]),
              );
            },
          ),
          if (_a.note.isNotEmpty || _b.note.isNotEmpty) ...[
            SizedBox(height: 1.5.h),
            if (_a.note.isNotEmpty) _noteLine(L.t('Before', 'قبل'), _a.note),
            if (_b.note.isNotEmpty) _noteLine(L.t('After', 'بعد'), _b.note),
          ],
        ],
      ),
    );
  }

  Widget _pickerButton(bool before, MirrorPhoto p) => GestureDetector(
    onTap: () => _pick(before),
    child: Container(
      padding: EdgeInsets.symmetric(vertical: 1.h, horizontal: 3.w),
      decoration: Hp.card,
      child: Column(children: [
        Text(before ? L.t('Before', 'قبل') : L.t('After', 'بعد'),
            style: TextStyle(fontSize: 12.5.sp, color: before ? Hp.muted : Hp.orangeText, fontWeight: FontWeight.w800)),
        Text('${mirrorDate(p.takenAt)} · ${p.pose.label}',
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
        Text(L.t('Change', 'تغيير'), style: TextStyle(fontSize: 12.5.sp, color: Hp.blueText)),
      ]),
    ),
  );

  Widget _sliderView() => LayoutBuilder(builder: (_, c) {
    final w = c.maxWidth;
    // LTR inside: "before" on the left edge, "after" revealed to the right.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: GestureDetector(
        onHorizontalDragUpdate: (d) =>
            setState(() => _split = (_split + d.delta.dx / w).clamp(0.02, 0.98)),
        onTapDown: (d) => setState(() => _split = (d.localPosition.dx / w).clamp(0.02, 0.98)),
        child: Stack(fit: StackFit.expand, children: [
          MirrorImage(_b),
          ClipRect(
            clipper: _LeftClip(_split),
            child: MirrorImage(_a),
          ),
          Positioned(
            left: w * _split - 1.5,
            top: 0,
            bottom: 0,
            child: Container(width: 3, color: Colors.white),
          ),
          Positioned(
            left: w * _split - 5.w,
            top: c.maxHeight / 2 - 5.w,
            child: Container(
              width: 10.w,
              height: 10.w,
              decoration: const BoxDecoration(color: Hp.orange, shape: BoxShape.circle),
              child: AppGlyph(PhosphorIconsDuotone.code, color: Colors.white, size: 16.sp),
            ),
          ),
          Positioned(left: 8, top: 8, child: _tag(L.t('Before', 'قبل'))),
          Positioned(right: 8, top: 8, child: _tag(L.t('After', 'بعد'))),
        ]),
      ),
    );
  });

  Widget _sideBySide() => Directionality(
    textDirection: TextDirection.ltr,
    child: Row(children: [
      Expanded(child: Stack(fit: StackFit.expand, children: [
        MirrorImage(_a),
        Positioned(left: 8, top: 8, child: _tag(L.t('Before', 'قبل'))),
      ])),
      const SizedBox(width: 2),
      Expanded(child: Stack(fit: StackFit.expand, children: [
        MirrorImage(_b),
        Positioned(right: 8, top: 8, child: _tag(L.t('After', 'بعد'))),
      ])),
    ]),
  );

  Widget _tag(String t) => Container(
    padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.4.h),
    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(99)),
    child: Text(t, style: TextStyle(color: Colors.white, fontSize: 12.5.sp, fontWeight: FontWeight.w800)),
  );

  Widget _numbers() {
    final rows = <(String, double?, double?, String)>[
      (L.t('Weight', 'الوزن'), _a.weight, _b.weight, L.t('kg', 'كغ')),
      (L.t('Waist', 'الخصر'), _a.waist, _b.waist, L.t('cm', 'سم')),
      (L.t('Chest', 'الصدر'), _a.chest, _b.chest, L.t('cm', 'سم')),
      (L.t('Arm', 'الذراع'), _a.arm, _b.arm, L.t('cm', 'سم')),
      (L.t('Hips', 'الورك'), _a.hips, _b.hips, L.t('cm', 'سم')),
    ].where((r) => r.$2 != null || r.$3 != null).toList();
    if (rows.isEmpty) {
      return Text(L.t('No measurements saved with these two photos.', 'ما في قياسات مسجّلة مع هالصورتين.'),
          textAlign: TextAlign.center, style: TextStyle(fontSize: 14.sp, color: Hp.muted));
    }
    String f(double? v) => v == null ? '—' : (v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1));

    // The whole point: a flat scale next to a smaller waist.
    final dw = (_a.weight != null && _b.weight != null) ? _b.weight! - _a.weight! : null;
    final dWaist = (_a.waist != null && _b.waist != null) ? _b.waist! - _a.waist! : null;
    final scaleStill = dw != null && dw.abs() < 1 && dWaist != null && dWaist <= -1;

    return Column(children: [
      Container(
        decoration: Hp.card,
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
        child: Column(children: [
          for (final r in rows)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 0.8.h),
              child: Row(children: [
                SizedBox(width: 18.w, child: Text(r.$1, style: TextStyle(fontSize: 14.sp, color: Hp.muted))),
                Expanded(child: Text('${f(r.$2)} ← ${f(r.$3)} ${r.$4}',
                    style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink))),
                if (r.$2 != null && r.$3 != null) _delta(r.$3! - r.$2!, r.$4),
              ]),
            ),
        ]),
      ),
      if (scaleStill) ...[
        SizedBox(height: 1.2.h),
        Container(
          padding: EdgeInsets.all(3.5.w),
          decoration: BoxDecoration(color: Hp.goodBg, borderRadius: BorderRadius.circular(3.w)),
          child: Text(
            L.t('The scale barely moved, but your waist is down ${f(-dWaist)} cm. That is real change.', 'الميزان تقريباً ما تحرّك، بس خصرك نزل ${f(-dWaist)} سم. هاد تغيير حقيقي بالجسم.'),
            style: TextStyle(fontSize: 14.sp, color: Hp.goodText, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ]);
  }

  Widget _delta(double d, String unit) {
    if (d.abs() < 0.05) {
      return Text('=', style: TextStyle(fontSize: 14.sp, color: Hp.muted));
    }
    final s = d > 0 ? '+' : '−';
    final v = d.abs() % 1 == 0 ? d.abs().toInt().toString() : d.abs().toStringAsFixed(1);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.3.h),
      decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(99)),
      child: Text('\u2066$s$v\u2069 $unit', style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.inkSoft)),
    );
  }

  Widget _noteLine(String who, String note) => Padding(
    padding: EdgeInsets.only(bottom: 0.8.h),
    child: Text('$who: “$note”', style: TextStyle(fontSize: 14.sp, color: Hp.inkSoft)),
  );
}

class _LeftClip extends CustomClipper<Rect> {
  const _LeftClip(this.f);
  final double f;
  @override
  Rect getClip(Size s) => Rect.fromLTWH(0, 0, s.width * f, s.height);
  @override
  bool shouldReclip(_LeftClip old) => old.f != f;
}
