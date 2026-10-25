import 'package:flutter/material.dart';

import '../constants/app_constants.dart';

/// Shrinks slightly while held, and springs back on release.
///
/// WHY THIS EXISTS
/// ───────────────
/// The app has ~434 `GestureDetector`s and ~16 `InkWell`s. That ratio is the
/// problem: on the overwhelming majority of taps, NOTHING happens visually
/// between the finger going down and the next screen appearing. On a fast
/// connection that gap is short enough to read as "nothing registered"; on a
/// slow one it reads as "the app froze". Either way the player taps again.
///
/// This is not decoration. It is the acknowledgement that every touch target
/// owes the person touching it, and it is the cheapest possible one — a scale
/// transform on an already-composited layer, no rebuild of the child, no
/// layout pass, and nothing running when the finger is not down.
///
/// WHY NOT InkWell
/// ───────────────
/// InkWell paints its ripple on the nearest Material ancestor. Half of these
/// targets are Containers with their own rounded corners and colours sitting
/// outside any Material, so the ripple either does not show or bleeds past the
/// corner radius. A scale works the same on everything.
///
/// USAGE
/// ─────
/// Wrap what was already there. The tap handling does not move:
///
///     Pressable(
///       onTap: () => ...,
///       child: Container(...),
///     )
///
/// [onTap] being null disables the effect entirely, so a disabled card reads as
/// disabled rather than pressing and doing nothing.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.96,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// How far it shrinks. 0.96 is deliberately small: enough to feel, not
  /// enough to look like the layout moved. Large targets (a full-width card)
  /// can go to 0.98 — the same ratio reads as a bigger movement the bigger the
  /// thing is.
  final double scale;

  /// Defaults to opaque so the whole box takes the tap, not just its painted
  /// pixels — the same default every hand-rolled GestureDetector in this app
  /// had to remember to set, and several forgot.
  final HitTestBehavior behavior;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppDurations.pressIn,
    reverseDuration: AppDurations.pressOut,
  );

  late final Animation<double> _animation = Tween<double>(
    begin: 1,
    end: widget.scale,
  ).animate(
    // easeOut going down so it responds instantly; a gentle overshoot coming
    // back up so release feels like a spring rather than a rewind.
    CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeOutBack,
    ),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _down(_) {
    if (widget.onTap == null && widget.onLongPress == null) return;
    // Reduced motion: no press transform — the tap still lands and acts.
    if (MediaQuery.of(context).disableAnimations) return;
    _controller.forward();
  }

  void _up([_]) => _controller.reverse();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: widget.behavior,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onTapDown: _down,
      onTapUp: _up,
      // Cancel matters as much as up: a finger that slides off the target must
      // release it, or the card stays shrunk until the next tap.
      onTapCancel: _up,
      child: ScaleTransition(
        scale: _animation,
        child: widget.child,
      ),
    );
  }
}
