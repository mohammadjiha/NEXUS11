part of '../ai_coach_plan_screen.dart';

/// Turns a raw plan-generation error (often a full Cloud Functions exception
/// with a nested JSON body and Dart stack trace) into a short, friendly
/// message. The Gemini backend occasionally returns a 503/UNAVAILABLE "model
/// is currently experiencing high demand" error — that's a transient,
/// expected condition (not a bug), so it gets its own clearer message telling
/// the player to just try again shortly instead of a generic error.
String _friendlyPlanError(Object error, BuildContext context) {
  final msg = error.toString();
  final isBusy = msg.contains('503') ||
      msg.contains('UNAVAILABLE') ||
      msg.contains('high demand') ||
      msg.contains('overloaded');
  return (isBusy ? 'ai_plan_busy_error' : 'ai_plan_generic_error').tr(context);
}

/// Base notification id for the AI plan's automatic meal reminders.
///
/// Fixed and index-derived (base + meal position) rather than timestamp-based,
/// so regenerating the plan REPLACES yesterday's reminders instead of stacking
/// a fresh set on top of them. Sits above the bundled-plan ids (0-9) and below
/// the coach-plan block (200+).
const int _kAiPlanAlarmIdBase = 300;

/// Signature of the plan whose reminders are already scheduled, so a rebuild
/// (scrolling, locale change, keyboard) doesn't reschedule on every frame.
String? _scheduledAiPlanSignature;

/// The coach's note, cut to three lines with a "read more" toggle — the full
/// paragraph pushed the targets card halfway down the screen.
class _AiSummaryCard extends StatefulWidget {
  final String summary;
  const _AiSummaryCard({required this.summary});

  @override
  State<_AiSummaryCard> createState() => _AiSummaryCardState();
}

class _AiSummaryCardState extends State<_AiSummaryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(fontSize: 13.sp, color: Hp.inkSoft, height: 1.45);
    final span = TextSpan(
      style: textStyle,
      children: [
        TextSpan(text: 'ai_coach_colon'.tr(context), style: const TextStyle(fontWeight: FontWeight.w800, color: Hp.ink)),
        TextSpan(text: widget.summary),
      ],
    );

    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Hp.orangeBg,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8.w,
            height: 8.w,
            decoration: BoxDecoration(
              color: Hp.orange,
              borderRadius: BorderRadius.circular(2.5.w),
            ),
            alignment: Alignment.center,
            child: AppGlyph(PhosphorIconsDuotone.sparkle, color: Colors.white, size: 14.sp),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final painter = TextPainter(
                  text: span,
                  maxLines: 3,
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout(maxWidth: constraints.maxWidth);
                final overflows = painter.didExceedMaxLines;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      span,
                      maxLines: _expanded ? null : 3,
                      overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                    ),
                    if (overflows) ...[
                      SizedBox(height: 0.6.h),
                      GestureDetector(
                        onTap: () => setState(() => _expanded = !_expanded),
                        child: Text(
                          (_expanded ? 'ai_plan_show_less' : 'ai_plan_read_more').tr(context),
                          style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.orange),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A single indigo arc for calories eaten against the day's target.
class _CalorieRingPainter extends CustomPainter {
  final double progress;

  _CalorieRingPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = 2.2.w;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: size.width / 2 - strokeWidth / 2);

    final track = Paint()
      ..color = Hp.fill
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawArc(rect, 0, 2 * math.pi, false, track);

    if (progress <= 0) return;
    final arc = Paint()
      ..color = Hp.orange
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, progress * 2 * math.pi, false, arc);
  }

  @override
  bool shouldRepaint(covariant _CalorieRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
