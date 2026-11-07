part of '../steps_detail_screen.dart';

// The home palette: navy ink, indigo accent, white cards on a soft ground.
const Color _kInk = Hp.ink;

const Color _kMuted = Hp.muted;

const Color _kFill = Hp.fill;

const Color _kLine = Hp.line;

// One colour per derived figure, the same hues the fitness score uses.
const Color _kKcal = Color(0xFFF59E0B); // amber — energy

const Color _kKm = Color(0xFF0EA5E9); // sky — distance

const Color _kTime = Color(0xFF8B5CF6); // violet — time

/// Distance, energy and time worked out from a step count.
///
/// Every field is nullable and stays null when its input is missing. There is
/// no default body here on purpose: a 1.5 m player and a 2 m player walking
/// the same 5,000 steps do not cover the same ground, and printing one number
/// for both is a guess wearing a decimal point.
class _StepEstimate {
  const _StepEstimate({
    required this.km,
    required this.kcal,
    required this.minutes,
    required this.hasBody,
  });

  final double? km;
  final int? kcal;
  final int? minutes;

  /// Whether height and weight were both available.
  final bool hasBody;

  factory _StepEstimate.from({
    required int steps,
    required double heightCm,
    required double weightKg,
  }) {
    if (steps <= 0) {
      return const _StepEstimate(
        km: null,
        kcal: null,
        minutes: null,
        hasBody: true,
      );
    }

    final hasHeight = heightCm > 50 && heightCm < 260;
    final hasWeight = weightKg > 20 && weightKg < 400;

    // Walking stride ≈ 0.415 × height. A widely used approximation, and the
    // only one available without a GPS track to measure against.
    final double? km = hasHeight ? (steps * heightCm * 0.415) / 100000 : null;

    // Net walking cost ≈ 0.5 kcal per kg of body weight per kilometre. "Net"
    // meaning above resting, which is what "calories burned" is taken to mean.
    final int? kcal = (km != null && hasWeight)
        ? (km * weightKg * 0.5).round()
        : null;

    // Average walking cadence ≈ 100 steps per minute. The weakest of the
    // three: it counts steps taken pacing a kitchen as walking minutes.
    final minutes = (steps / 100).round();

    return _StepEstimate(
      km: km,
      kcal: kcal,
      minutes: minutes > 0 ? minutes : null,
      hasBody: hasHeight && hasWeight,
    );
  }
}

// ── Painting ─────────────────────────────────────────────────────────────────

/// Today's progress as an arc, starting at 12 o'clock and running clockwise.
class _StepRingPainter extends CustomPainter {
  _StepRingPainter({
    required this.progress,
    required this.overflowProgress,
    required this.track,
    required this.fill,
    required this.overflow,
    required this.strokeWidth,
  });

  final double progress;
  final double overflowProgress;
  final Color track;
  final Color fill;
  final Color overflow;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      strokeWidth / 2,
      strokeWidth / 2,
      size.width - strokeWidth,
      size.height - strokeWidth,
    );
    const start = -math.pi / 2;

    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, start, math.pi * 2, false, base..color = track);

    if (progress > 0) {
      canvas.drawArc(
        rect,
        start,
        math.pi * 2 * progress,
        false,
        base..color = fill,
      );
    }

    // Drawn OVER the goal arc, from 12 o'clock again, so the second lap reads
    // as a second lap rather than as a longer first one.
    if (overflowProgress > 0) {
      canvas.drawArc(
        rect,
        start,
        math.pi * 2 * overflowProgress,
        false,
        base..color = overflow,
      );
    }
  }

  @override
  bool shouldRepaint(_StepRingPainter old) =>
      old.progress != progress ||
      old.overflowProgress != overflowProgress ||
      old.fill != fill;
}

/// One day of the chart. [steps] is null when nothing measured that day.
class _DayBar {
  const _DayBar({required this.day, required this.steps});
  final DateTime day;
  final int? steps;
}

/// Daily bars, with a dashed line at the goal.
///
/// Bars rather than the reference's smooth area chart: that one plots a running
/// total through a single day against the same curve for the day before, and
/// neither source here reports WHEN a step was taken — only how many there
/// were by the end of the day. A line drawn through daily totals would imply
/// an intraday shape that was never measured.
class _StepBars extends StatelessWidget {
  const _StepBars({required this.bars, required this.goal});

  final List<_DayBar> bars;
  final int goal;

  @override
  Widget build(BuildContext context) {
    final measured = bars.where((b) => b.steps != null).map((b) => b.steps!);
    // The goal is always in range, so a quiet week still reads as a quiet week
    // instead of rescaling itself into looking like a good one.
    final peak = math.max(
      goal,
      measured.isEmpty ? goal : measured.reduce(math.max),
    );

    // Labels only on the ends and the middle; thirty of them would be a smear.
    final labelled = <int>{0, bars.length ~/ 2, bars.length - 1};

    return Directionality(
      // The x-axis runs old → new left to right, like every other chart here.
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final gap = bars.length > 10 ? 0.6.w : 1.4.w;
          final labelHeight = 2.2.h;
          final chartHeight = constraints.maxHeight - labelHeight;

          return Stack(
            children: [
              // The goal line, behind the bars.
              Positioned(
                left: 0,
                right: 0,
                top: chartHeight * (1 - goal / peak),
                child: CustomPaint(
                  size: Size(constraints.maxWidth, 1),
                  painter: _DashedLinePainter(color: _kLine),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (int i = 0; i < bars.length; i++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: gap / 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            SizedBox(
                              height: chartHeight,
                              child: _bar(bars[i], peak, chartHeight),
                            ),
                            SizedBox(
                              height: labelHeight,
                              child: labelled.contains(i)
                                  ? FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        '${bars[i].day.day}/'
                                        '${bars[i].day.month}',
                                        style: TextStyle(
                                          fontSize: 9.5.sp,
                                          fontWeight: FontWeight.w600,
                                          color: _kMuted,
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _bar(_DayBar bar, int peak, double chartHeight) {
    // Untracked: a hollow stub at the bottom. Not a full-height grey bar,
    // which would read as a huge day, and not nothing at all, which would
    // silently shift every other bar sideways.
    if (bar.steps == null) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          height: 0.5.h,
          decoration: BoxDecoration(
            color: _kLine,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
      );
    }

    // A minimum so a 200-step day is still visible as a day that happened.
    final h = math.max(
      0.8.h,
      chartHeight * (bar.steps! / peak).clamp(0.0, 1.0),
    );

    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        height: h,
        decoration: BoxDecoration(
          // Goal met is the brand orange; short of it is a muted version of
          // the same colour, so the bar says whether the day landed without
          // needing a second colour or a legend.
          color: bar.steps! >= goal
              ? Hp.orange
              : Hp.orange.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  _DashedLinePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;

    const dash = 4.0;
    const space = 4.0;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(math.min(x + dash, size.width), 0),
        paint,
      );
      x += dash + space;
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter old) => old.color != color;
}
