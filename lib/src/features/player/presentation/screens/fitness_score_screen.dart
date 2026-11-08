import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../wearables/presentation/screens/connect_device_screen.dart';
import '../../providers/fitness_score_provider.dart';
import 'bmi_detail_screen.dart';
import 'calorie_detail_screen.dart';
import 'steps_detail_screen.dart';
import 'water_detail_screen.dart';

const Color _kInk = Hp.ink;
const Color _kMuted = Hp.muted;
const Color _kGrid = Hp.line;

/// One colour per axis, used everywhere that axis appears: its vertex on the
/// chart, its icon tile and its progress bar in the list below. So the list
/// doubles as the chart's key.
///
/// The app measures one subject, so the radar draws one series; colour tells
/// the six axes apart instead. BMI wears the brand indigo, the rest pick hues
/// that sit next to it in the home palette (no more brand orange).
const Map<ScoreAxis, Color> _kAxisColors = {
  ScoreAxis.calorie: Color(0xFFF59E0B), // amber — energy
  ScoreAxis.bmi: Hp.orange, // brand indigo — the body
  ScoreAxis.bpm: Color(0xFFE11D48), // rose — the heart
  ScoreAxis.hydration: Color(0xFF0EA5E9), // sky — water
  ScoreAxis.sleep: Color(0xFF8B5CF6), // violet — night
  ScoreAxis.steps: Hp.good, // green — movement
};

Color _axisColor(ScoreAxis axis) => _kAxisColors[axis] ?? Hp.orange;

DuoIcon _axisIcon(ScoreAxis axis) => switch (axis) {
  ScoreAxis.calorie => PhosphorIconsDuotone.fire,
  ScoreAxis.bmi => PhosphorIconsDuotone.scales,
  ScoreAxis.bpm => PhosphorIconsDuotone.heartbeat,
  ScoreAxis.hydration => PhosphorIconsDuotone.drop,
  ScoreAxis.sleep => PhosphorIconsDuotone.moonStars,
  ScoreAxis.steps => PhosphorIconsDuotone.footprints,
};

/// The six-axis fitness radar, in the home palette.
///
/// Reads fitnessScoreProvider and draws it — no scoring happens in this file.
/// The outer ring is the ideal on every axis (each ratio is normalised so 1.0
/// is ideal), so there is one polygon: the player's own.
class FitnessScoreScreen extends ConsumerWidget {
  const FitnessScoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final score = ref.watch(fitnessScoreProvider);
    final measured = score.measured.length;

    return Scaffold(
      backgroundColor: Hp.ground,
      body: SafeArea(
        child: Column(
          children: [
            // ── Bar ──────────────────────────────────────────────────────────
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 0),
              child: Row(
                children: [
                  _BackChip(onTap: () => Navigator.pop(context)),
                  Expanded(
                    child: Text(
                      L.t('Fitness Score', 'نتيجتك'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w800,
                        color: _kInk,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  // Balances the back chip so the title stays centred.
                  SizedBox(width: 12.w),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 5.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Score / not enough data ──────────────────────────────
                    if (score.overall != null)
                      _ScoreCard(score: score.overall!, measured: measured)
                    else
                      _NotEnoughData(measured: measured),
                    SizedBox(height: 1.6.h),

                    // ── Radar ────────────────────────────────────────────────
                    Container(
                      padding: EdgeInsets.fromLTRB(3.w, 2.h, 3.w, 2.h),
                      decoration: BoxDecoration(
                        color: Hp.surface,
                        borderRadius: BorderRadius.circular(5.w),
                        boxShadow: Hp.cardShadow,
                      ),
                      child: Column(
                        children: [
                          AspectRatio(
                            aspectRatio: 1.08,
                            child: CustomPaint(
                              painter: _RadarPainter(
                                axes: score.axes,
                                labels: {
                                  for (final a in score.axes)
                                    a.axis: _axisLabel(a.axis),
                                },
                                textDirection: Directionality.of(context),
                              ),
                            ),
                          ),
                          SizedBox(height: 1.h),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AppGlyph(
                                PhosphorIconsDuotone.target,
                                size: 12.sp,
                                color: _kMuted,
                              ),
                              SizedBox(width: 1.5.w),
                              Flexible(
                                child: Text(
                                  L.t(
                                    'The outer ring is ideal on every axis.',
                                    'الحلقة الخارجية هي المثالي على كل محور.',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11.5.sp,
                                    fontWeight: FontWeight.w600,
                                    color: _kMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 1.6.h),

                    // ── Breakdown ────────────────────────────────────────────
                    Container(
                      decoration: BoxDecoration(
                        color: Hp.surface,
                        borderRadius: BorderRadius.circular(5.w),
                        boxShadow: Hp.cardShadow,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < score.axes.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                thickness: 1,
                                indent: 4.w,
                                endIndent: 4.w,
                                color: Hp.fill,
                              ),
                            _AxisRow(axis: score.axes[i]),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _axisLabel(ScoreAxis axis) => switch (axis) {
    ScoreAxis.calorie => L.t('Calorie', 'السعرات'),
    ScoreAxis.bmi => L.t('BMI', 'مؤشر الكتلة'),
    ScoreAxis.bpm => L.t('BPM', 'النبض'),
    ScoreAxis.hydration => L.t('Water', 'الماء'),
    ScoreAxis.sleep => L.t('Sleep', 'النوم'),
    ScoreAxis.steps => L.t('Steps', 'الخطوات'),
  };

  static String _verdict(int score) {
    if (score >= 85) return L.t('You are in great shape.', 'أنت في حالة ممتازة.');
    if (score >= 70) return L.t('You are doing well.', 'أنت على الطريق الصحيح.');
    if (score >= 50) {
      return L.t('There is room to improve.', 'هناك مجال للتحسّن.');
    }
    return L.t("Let's work on the basics.", 'لنبدأ بالأساسيات.');
  }
}

/// The round back chip used across the redesigned screens.
class _BackChip extends StatelessWidget {
  const _BackChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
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
            onTap: onTap,
            // AppGlyph mirrors arrowLeft in Arabic on its own, so it points
            // right there. (Asking for matchTextDirection as well is fine,
            // but not needed.)
            child: Center(
              child: AppGlyph(
                PhosphorIconsDuotone.arrowLeft,
                size: 16.sp,
                color: _kInk,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon in a soft tinted square, as on the health dashboard.
class _IconTile extends StatelessWidget {
  const _IconTile(this.icon, {required this.fg, required this.bg, this.box});

  final DuoIcon icon;
  final Color fg;
  final Color bg;
  final double? box;

  @override
  Widget build(BuildContext context) {
    final d = box ?? 10.w;
    return Container(
      width: d,
      height: d,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(3.w),
      ),
      alignment: Alignment.center,
      child: AppGlyph(icon, size: 16.sp, color: fg),
    );
  }
}

/// Navy score card, like the home header.
class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.score, required this.measured});

  final int score;
  final int measured;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.heroShadow,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 22.w,
            height: 22.w,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: (score / 100).clamp(0.0, 1.0),
                    strokeWidth: 6,
                    strokeCap: StrokeCap.round,
                    backgroundColor: Hp.heroRaised,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Hp.onHeroAccent,
                    ),
                  ),
                ),
                Text(
                  '$score',
                  style: TextStyle(
                    fontSize: 24.sp,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: -1,
                    height: 1,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 4.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  FitnessScoreScreen._verdict(score),
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.3,
                  ),
                ),
                SizedBox(height: 0.8.h),
                Text(
                  // Never let the number pass for more than it is: say out
                  // loud how many of the six axes fed it.
                  L.t(
                    'Based on $measured of 6 measures',
                    'محسوبة من $measured مقاييس من ٦',
                  ),
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.onHeroMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown instead of the score when too few axes have data.
class _NotEnoughData extends StatelessWidget {
  const _NotEnoughData({required this.measured});

  final int measured;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _IconTile(
                PhosphorIconsDuotone.watch,
                fg: Hp.orange,
                bg: Hp.orangeBg,
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('Not enough data yet', 'البيانات غير كافية بعد'),
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                        color: _kInk,
                      ),
                    ),
                    SizedBox(height: 0.4.h),
                    Text(
                      L.t(
                        'Only $measured of 6 measures are available. Connect '
                            'a watch and finish your profile to see your score.',
                        'يتوفّر $measured مقاييس من ٦ فقط. اربط ساعتك وأكمل '
                            'ملفك لتظهر نتيجتك.',
                      ),
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w500,
                        color: _kMuted,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.8.h),
          ElevatedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const ConnectDeviceScreen()),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Hp.orange,
              // White on indigo is 6.3:1.
              foregroundColor: Hp.onOrange,
              elevation: 0,
              padding: EdgeInsets.symmetric(vertical: 1.7.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4.w),
              ),
            ),
            icon: AppGlyph(
              PhosphorIconsDuotone.watch,
              size: 15.sp,
              color: Hp.onOrange,
            ),
            label: Text(
              L.t('Connect a device', 'اربط جهازاً'),
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

/// One row of the breakdown list under the radar.
///
/// Five of the six axes have a detail screen behind them; sleep and BPM have
/// no screen yet, so their rows stay inert rather than pretend to be tappable.
class _AxisRow extends StatelessWidget {
  const _AxisRow({required this.axis});

  final AxisScore axis;

  /// The screen this axis drills into, or null when there isn't one.
  Widget? _detailScreen() => switch (axis.axis) {
    ScoreAxis.calorie => const CalorieDetailScreen(),
    ScoreAxis.bmi => const BmiDetailScreen(),
    ScoreAxis.hydration => const WaterDetailScreen(),
    ScoreAxis.sleep => null,
    ScoreAxis.bpm => null,
    // Opens even when the axis has no data: the screen's own empty states
    // explain what is missing and how to fix it.
    ScoreAxis.steps => const StepsDetailScreen(),
  };

  @override
  Widget build(BuildContext context) {
    final label = FitnessScoreScreen._axisLabel(axis.axis);
    final target = _detailScreen();
    final colour = _axisColor(axis.axis);
    final has = axis.hasData;

    return InkWell(
      onTap: target == null
          ? null
          : () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => target),
            ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
        child: Row(
          children: [
            // The same colour the vertex carries on the chart, so this list
            // doubles as the chart's key.
            _IconTile(
              _axisIcon(axis.axis),
              fg: has ? colour : Hp.faint,
              bg: has ? colour.withValues(alpha: 0.12) : Hp.fill,
              box: 9.5.w,
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w700,
                            color: has ? _kInk : _kMuted,
                          ),
                        ),
                      ),
                      Text(
                        has ? axis.display : L.t('No data', 'لا توجد بيانات'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: has ? 13.sp : 11.5.sp,
                          fontWeight: has ? FontWeight.w800 : FontWeight.w600,
                          color: has ? _kInk : _kMuted,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 0.8.h),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: has ? axis.ratio : 0,
                      minHeight: 0.6.h,
                      backgroundColor: Hp.fill,
                      valueColor: AlwaysStoppedAnimation<Color>(colour),
                    ),
                  ),
                ],
              ),
            ),
            // Reserved either way, so the rows line up whether or not a
            // given row can be opened.
            SizedBox(
              width: 7.w,
              child: target == null
                  ? null
                  : Align(
                      alignment: AlignmentDirectional.centerEnd,
                      // AppGlyph mirrors the caret in Arabic on its own.
                      child: AppGlyph(
                        PhosphorIconsDuotone.caretRight,
                        size: 13.sp,
                        color: Hp.faint,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hexagonal radar: grid rings, spokes, labels, and the value polygon.
class _RadarPainter extends CustomPainter {
  _RadarPainter({
    required this.axes,
    required this.labels,
    required this.textDirection,
  });

  final List<AxisScore> axes;
  final Map<ScoreAxis, String> labels;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    // Leave a margin for the labels printed outside the outer ring.
    final radius = math.min(size.width, size.height) / 2 * 0.68;
    final n = axes.length;

    // First axis points straight up; the rest run clockwise from there.
    Offset pointAt(int i, double r) {
      final angle = -math.pi / 2 + (2 * math.pi / n) * i;
      return centre + Offset(math.cos(angle) * r, math.sin(angle) * r);
    }

    Path polygonAt(double Function(int) radiusFor) {
      final path = Path();
      for (var i = 0; i < n; i++) {
        final p = pointAt(i, radiusFor(i));
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      return path..close();
    }

    // ── Grid rings ───────────────────────────────────────────────────────────
    final gridPaint = Paint()
      ..color = _kGrid
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final step in const [0.25, 0.5, 0.75, 1.0]) {
      canvas.drawPath(polygonAt((_) => radius * step), gridPaint);
    }

    // ── Spokes ───────────────────────────────────────────────────────────────
    for (var i = 0; i < n; i++) {
      canvas.drawLine(centre, pointAt(i, radius), gridPaint);
    }

    // ── Value polygon ────────────────────────────────────────────────────────
    // An axis with no data sits at the centre. That reads as a dent rather than
    // a gap, so the label for it is greyed out below and the breakdown list
    // prints "--" — the shape alone is never the whole story.
    final valuePath = polygonAt((i) => radius * (axes[i].ratio ?? 0));
    canvas.drawPath(
      valuePath,
      Paint()..color = Hp.orange.withValues(alpha: 0.16),
    );
    canvas.drawPath(
      valuePath,
      Paint()
        ..color = Hp.orange
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );

    // ── Vertex dots ──────────────────────────────────────────────────────────
    //
    // Each vertex carries its own axis colour, which is what lets the shape be
    // read one axis at a time instead of only as a whole. Drawn as a filled
    // disc on a white ring so a dot never disappears into the polygon fill it
    // sits on.
    for (var i = 0; i < n; i++) {
      if (!axes[i].hasData) continue;
      final p = pointAt(i, radius * axes[i].ratio!);
      canvas.drawCircle(p, 5.6, Paint()..color = Colors.white);
      canvas.drawCircle(p, 4.2, Paint()..color = _axisColor(axes[i].axis));
    }

    // ── Labels ───────────────────────────────────────────────────────────────
    for (var i = 0; i < n; i++) {
      final axis = axes[i];
      final tp = TextPainter(
        text: TextSpan(
          text: labels[axis.axis] ?? '',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            // Ink when measured, faint grey when not. The axis colour lives
            // on the vertex and the list's icon tile; some of those hues are
            // too light to be read as text on white.
            color: axis.hasData ? _kInk : Hp.faint,
          ),
        ),
        textDirection: textDirection,
      )..layout();

      // Push the label past the ring, then pull it back by half its own box so
      // it is centred on the spoke instead of hanging off it.
      final anchor = pointAt(i, radius * 1.22);
      tp.paint(
        canvas,
        Offset(anchor.dx - tp.width / 2, anchor.dy - tp.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) {
    if (old.textDirection != textDirection) return true;
    if (old.axes.length != axes.length) return true;
    for (var i = 0; i < axes.length; i++) {
      if (old.axes[i].ratio != axes[i].ratio) return true;
      if (old.axes[i].display != axes[i].display) return true;
    }
    return false;
  }
}
