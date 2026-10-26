import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/nexus_athletic.dart';

/// A coach mark on the live screen: everything dims except [target] (a
/// widget on the real screen, found by its key), which stays lit and — when
/// [targetTappable] — takes the player's tap itself. A card next to it says
/// what to do. Taps anywhere else are held, so the tour can't be lost by a
/// stray touch.
///
/// The target is measured every frame while this shows, so it follows the
/// screen as it scrolls or the keyboard opens. A target that isn't on the
/// screen for [kTourTargetGrace] (a bar that changed under it, a section
/// that never came) gets the card anyway, at the bottom, so the player is
/// never left under a dimmed screen with nothing to press.
/// How long a missing target is waited for before the card shows without it.
const kTourTargetGrace = Duration(milliseconds: 900);

class TourSpotlight extends StatefulWidget {
  const TourSpotlight({
    super.key,
    required this.target,
    required this.title,
    required this.body,
    this.targetTappable = true,
    this.action,
    this.lostAction,
    this.onSkip,
  });

  final GlobalKey target;
  final String title;
  final String body;
  final bool targetTappable;

  /// A button on the card (e.g. «كمّل»), when the next step isn't a tap on
  /// the target.
  final Widget? action;

  /// The card's button instead of [action] while the target is lost — for a
  /// step that waits on a tap there is nothing else to press.
  final Widget? lostAction;

  /// «تخطّي الجولة» on the card.
  final VoidCallback? onSkip;

  @override
  State<TourSpotlight> createState() => _TourSpotlightState();
}

class _TourSpotlightState extends State<TourSpotlight>
    with SingleTickerProviderStateMixin {
  Rect? _hole;
  /// The target has been missing past [kTourTargetGrace].
  bool _lost = false;
  Duration _seenAt = Duration.zero;
  late final Ticker _ticker = createTicker((elapsed) {
    final r = _measure();
    if (r != null) _seenAt = elapsed;
    final lost = r == null && elapsed - _seenAt >= kTourTargetGrace;
    if ((r != _hole || lost != _lost) && mounted) {
      setState(() {
        _hole = r;
        _lost = lost;
      });
    }
  });

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Rect? _measure() {
    final box = widget.target.currentContext?.findRenderObject();
    final me = context.findRenderObject();
    if (box is! RenderBox || me is! RenderBox) return null;
    if (!box.attached || !box.hasSize || !me.hasSize) return null;
    final at = box.localToGlobal(Offset.zero, ancestor: me);
    return (at & box.size).inflate(6);
  }

  @override
  Widget build(BuildContext context) {
    final hole = _hole;
    return LayoutBuilder(builder: (context, c) {
      final size = c.biggest;
      // Held taps: the whole screen while the target isn't laid out, the
      // four sides of the hole once it is.
      Widget hold({double? left, double? top, double? right, double? bottom,
              double? width, double? height}) =>
          Positioned(
            left: left,
            top: top,
            right: right,
            bottom: bottom,
            width: width,
            height: height,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
            ),
          );
      // Keyboard up: the card stays in what is left of the screen.
      final visibleBottom = size.height - MediaQuery.of(context).viewInsets.bottom;
      final above = hole != null && hole.center.dy > visibleBottom / 2;
      // Off the visible screen (scrolling, the keyboard): the card waits at
      // the bottom of what is left. The ring may run past the edge — a tab
      // at the very bottom is still on screen.
      final offScreen = hole != null &&
          (hole.top + 6 < 0 || hole.bottom - 6 > visibleBottom);
      return Stack(
        children: [
          IgnorePointer(
            child: CustomPaint(
              size: size,
              painter: _DimPainter(hole),
            ),
          ),
          if (hole == null || !widget.targetTappable)
            hold(left: 0, top: 0, right: 0, bottom: 0)
          else ...[
            hold(left: 0, top: 0, right: 0, height: hole.top.clamp(0, size.height)),
            hold(left: 0, top: hole.bottom, right: 0, bottom: 0),
            hold(left: 0, top: hole.top, width: hole.left.clamp(0, size.width), height: hole.height),
            hold(left: hole.right, top: hole.top, right: 0, height: hole.height),
          ],
          if (hole == null && _lost)
            Positioned(
              left: 4.w,
              right: 4.w,
              bottom: size.height - visibleBottom + 2.h,
              child: _Card(
                title: widget.title,
                body: widget.body,
                action: widget.lostAction ?? widget.action,
                onSkip: widget.onSkip,
              ),
            ),
          if (hole != null)
            Positioned(
              left: 4.w,
              right: 4.w,
              top: offScreen || above ? null : hole.bottom + 1.6.h,
              bottom: offScreen
                  ? size.height - visibleBottom + 2.h
                  : above
                      ? size.height - hole.top + 1.6.h
                      : null,
              child: _Card(
                title: widget.title,
                body: widget.body,
                action: widget.action,
                onSkip: widget.onSkip,
              ),
            ),
        ],
      );
    });
  }
}

class _DimPainter extends CustomPainter {
  _DimPainter(this.hole);
  final Rect? hole;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Path()..addRect(Offset.zero & size);
    final h = hole;
    if (h == null) {
      canvas.drawPath(screen, Paint()..color = Ax.ink.withValues(alpha: 0.72));
      return;
    }
    final lit = RRect.fromRectAndRadius(h, const Radius.circular(18));
    canvas.drawPath(
      Path.combine(PathOperation.difference, screen, Path()..addRRect(lit)),
      Paint()..color = Ax.ink.withValues(alpha: 0.72),
    );
    canvas.drawRRect(
      lit,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Ax.orange,
    );
  }

  @override
  bool shouldRepaint(_DimPainter old) => old.hole != hole;
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.body, this.action, this.onSkip});
  final String title;
  final String body;
  final Widget? action;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        elevation: 6,
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.w, 1.6.h, 4.w, 1.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink)),
              SizedBox(height: 0.6.h),
              Text(body,
                  style: TextStyle(
                      fontSize: 13.5.sp, color: Ax.inkSoft, height: 1.45)),
              SizedBox(height: 0.6.h),
              Row(
                children: [
                  if (onSkip != null)
                    TextButton(
                      onPressed: onSkip,
                      child: Text(L.t('Skip the tour', 'تخطّي الجولة'),
                          style: TextStyle(
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w800,
                              color: Ax.muted)),
                    ),
                  const Spacer(),
                  ?action,
                ],
              ),
            ],
          ),
        ),
      );
}
