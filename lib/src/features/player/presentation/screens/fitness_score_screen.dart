import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../../wearables/presentation/screens/connect_device_screen.dart';
import '../../providers/fitness_score_provider.dart';
import 'bmi_detail_screen.dart';
import 'calorie_detail_screen.dart';
import 'water_detail_screen.dart';

const Color _kInk = Color(0xFF0D0D0F);
const Color _kMuted = Color(0xFF8A8A90);
const Color _kFill = Color(0xFFF5F5F7);
const Color _kGrid = Color(0xFFE5E5EA);

/// The six-axis fitness radar.
///
/// Reads fitnessScoreProvider and draws it — no scoring happens in this file.
/// The reference design overlays three series (strength / agility / endurance);
/// this draws two, because the app measures one set of six values and a second
/// invented series would be decoration dressed as data. What it does have is a
/// real second polygon: the ideal range every axis is scored against.
class FitnessScoreScreen extends ConsumerWidget {
  const FitnessScoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final score = ref.watch(fitnessScoreProvider);
    final measured = score.measured.length;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // ── Bar ──────────────────────────────────────────────────────────
            Padding(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 11.w,
                      height: 11.w,
                      decoration: const BoxDecoration(
                        color: _kFill,
                        shape: BoxShape.circle,
                      ),
                      // Mirrors itself under an RTL Directionality.
                      child: Icon(
                        Icons.arrow_back_rounded,
                        size: 15.sp,
                        color: _kInk,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      L.t('Fitness Score', 'نتيجتك'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17.sp,
                        fontWeight: FontWeight.w900,
                        color: _kInk,
                      ),
                    ),
                  ),
                  // Balances the back button so the title stays centred.
                  SizedBox(width: 11.w),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
                child: Column(
                  children: [
                    // ── Radar ────────────────────────────────────────────────
                    AspectRatio(
                      aspectRatio: 1,
                      child: CustomPaint(
                        painter: _RadarPainter(
                          axes: score.axes,
                          labels: {
                            for (final a in score.axes)
                              a.axis: _axisLabel(a.axis),
                          },
                        ),
                      ),
                    ),
                    SizedBox(height: 2.h),

                    // ── Score ────────────────────────────────────────────────
                    if (score.overall != null) ...[
                      Text(
                        '${score.overall}',
                        style: TextStyle(
                          fontSize: 46.sp,
                          fontWeight: FontWeight.w900,
                          color: _kInk,
                          letterSpacing: -2,
                          height: 1,
                        ),
                      ),
                      SizedBox(height: 1.h),
                      Text(
                        _verdict(score.overall!),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w600,
                          color: _kMuted,
                        ),
                      ),
                      SizedBox(height: 0.8.h),
                      Text(
                        // Never let the number pass for more than it is: say
                        // out loud how many of the six axes fed it.
                        L.t(
                          'Based on $measured of 6 measures',
                          'محسوبة من $measured مقاييس من ٦',
                        ),
                        style: TextStyle(
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w600,
                          color: _kMuted.withValues(alpha: 0.8),
                        ),
                      ),
                    ] else
                      _NotEnoughData(measured: measured),

                    SizedBox(height: 3.h),

                    // ── Legend ───────────────────────────────────────────────
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _legendDot(kBrandOrange, L.t('You', 'قيمك')),
                        SizedBox(width: 5.w),
                        _legendDot(_kGrid, L.t('Ideal range', 'المدى المثالي')),
                      ],
                    ),
                    SizedBox(height: 3.h),

                    // ── Breakdown ────────────────────────────────────────────
                    ...score.axes.map((a) => _AxisRow(axis: a)),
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
    ScoreAxis.bmi => L.t('BMI', 'الكتلة'),
    ScoreAxis.bpm => L.t('BPM', 'النبض'),
    ScoreAxis.hydration => L.t('Hydration', 'ماء الجسم'),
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

  static Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 2.2.w,
          height: 2.2.w,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        SizedBox(width: 1.6.w),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5.sp,
            fontWeight: FontWeight.w800,
            color: _kMuted,
            letterSpacing: 0.4,
          ),
        ),
      ],
    );
  }
}

/// Shown instead of the big number when too few axes have data.
class _NotEnoughData extends StatelessWidget {
  const _NotEnoughData({required this.measured});

  final int measured;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Icon(Icons.watch_outlined, size: 26.sp, color: _kMuted),
          SizedBox(height: 1.2.h),
          Text(
            L.t('Not enough data yet', 'البيانات غير كافية بعد'),
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w800,
              color: _kInk,
            ),
          ),
          SizedBox(height: 0.6.h),
          Text(
            L.t(
              'Only $measured of 6 measures are available. Connect a watch and '
                  'finish your profile to see your score.',
              'يتوفّر $measured مقاييس من ٦ فقط. اربط ساعتك وأكمل ملفك لتظهر نتيجتك.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w500,
              color: _kMuted,
              height: 1.5,
            ),
          ),
          SizedBox(height: 2.h),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ConnectDeviceScreen()),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: kBrandOrange,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: EdgeInsets.symmetric(vertical: 1.8.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              child: Text(
                L.t('Connect a device', 'اربط جهازاً'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One row of the breakdown list under the radar.
///
/// Four of the six axes have a detail screen behind them; the other two (BPM
/// and steps) have no screen yet, so their rows stay inert rather than pretend
/// to be tappable.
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
    ScoreAxis.steps => null,
  };

  @override
  Widget build(BuildContext context) {
    final label = FitnessScoreScreen._axisLabel(axis.axis);
    final target = _detailScreen();

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: target == null
          ? null
          : () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => target),
            ),
      child: Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w700,
                color: axis.hasData ? _kInk : _kMuted,
              ),
            ),
          ),
          if (axis.hasData)
            SizedBox(
              width: 30.w,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: axis.ratio,
                  minHeight: 0.7.h,
                  backgroundColor: _kGrid,
                  valueColor: const AlwaysStoppedAnimation<Color>(kBrandOrange),
                ),
              ),
            ),
          SizedBox(width: 3.w),
          SizedBox(
            width: 18.w,
            child: Text(
              axis.display,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
                color: axis.hasData ? _kInk : _kMuted,
              ),
            ),
          ),
          // Reserved either way, so the value column stays aligned down the
          // list whether or not a given row can be opened.
          SizedBox(
            width: 5.w,
            child: target == null
                ? null
                : Icon(
                    // Mirrors itself under an RTL Directionality.
                    Icons.arrow_forward_ios_rounded,
                    size: 11.sp,
                    color: _kMuted,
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
  _RadarPainter({required this.axes, required this.labels});

  final List<AxisScore> axes;
  final Map<ScoreAxis, String> labels;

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
      Paint()..color = kBrandOrange.withValues(alpha: 0.22),
    );
    canvas.drawPath(
      valuePath,
      Paint()
        ..color = kBrandOrange
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );

    // ── Vertex dots ──────────────────────────────────────────────────────────
    for (var i = 0; i < n; i++) {
      if (!axes[i].hasData) continue;
      canvas.drawCircle(
        pointAt(i, radius * axes[i].ratio!),
        3.2,
        Paint()..color = kBrandOrange,
      );
    }

    // ── Labels ───────────────────────────────────────────────────────────────
    for (var i = 0; i < n; i++) {
      final axis = axes[i];
      final tp = TextPainter(
        text: TextSpan(
          text: labels[axis.axis] ?? '',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: axis.hasData ? _kMuted : _kGrid,
          ),
        ),
        textDirection: TextDirection.ltr,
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
    if (old.axes.length != axes.length) return true;
    for (var i = 0; i < axes.length; i++) {
      if (old.axes[i].ratio != axes[i].ratio) return true;
      if (old.axes[i].display != axes[i].display) return true;
    }
    return false;
  }
}
