import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:nexus/src/core/design/home_palette.dart';

/// A one-shot burst of confetti behind a badge, plus the badge's own pop-in.
///
/// WHY THIS EXISTS
/// ───────────────
/// Finishing a workout is the only moment in this app that the player actually
/// worked for. It ended in a dialog that simply appeared — the same entrance a
/// validation error gets. The screen said "Workout completed!" in a tone that
/// nothing on it supported.
///
/// WHAT IT DELIBERATELY IS NOT
/// ───────────────────────────
/// No Lottie, no package, no looping controller. It runs for [duration] once
/// and stops, and a stopped AnimationController schedules no frames at all —
/// so the dialog costs nothing to leave open. Every particle is a circle drawn
/// by one CustomPainter on one layer; there are no widgets per particle.
///
/// The count is small on purpose. Confetti that fills the screen reads as a
/// slot machine; a short burst around a badge reads as an acknowledgement.
class CelebrationBurst extends StatefulWidget {
  const CelebrationBurst({
    super.key,
    required this.child,
    this.colors = const [
      Hp.good,
      Color(0xFFF97316),
      Color(0xFF2E7C9E),
      Color(0xFFB8730E),
    ],
    this.particles = 22,
    this.duration = const Duration(milliseconds: 1400),
  });

  /// The badge the burst happens behind — drawn on top of the particles.
  final Widget child;

  final List<Color> colors;
  final int particles;
  final Duration duration;

  @override
  State<CelebrationBurst> createState() => _CelebrationBurstState();
}

class _CelebrationBurstState extends State<CelebrationBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  /// Generated once in initState, never in build.
  ///
  /// A build can run many times while the dialog is open (a rebuild from a
  /// parent, a keyboard inset, a rotation). Seeding the particles there would
  /// re-scatter them mid-flight and the burst would visibly stutter.
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();

    // Fixed seed: the burst should look the same every time a player finishes,
    // the way a physical thing does. Random-per-run confetti makes one workout
    // feel luckier than another for no reason.
    final rnd = math.Random(7);
    _particles = List.generate(widget.particles, (i) {
      // Spread around the circle with jitter, so it reads as a burst rather
      // than a clock face.
      final angle = (i / widget.particles) * 2 * math.pi +
          (rnd.nextDouble() - 0.5) * 0.5;
      return _Particle(
        angle: angle,
        distance: 0.55 + rnd.nextDouble() * 0.75,
        size: 2.2 + rnd.nextDouble() * 3.4,
        color: widget.colors[i % widget.colors.length],
        spin: (rnd.nextDouble() - 0.5) * 6,
        // Staggered starts, so the particles do not leave as one ring.
        delay: rnd.nextDouble() * 0.18,
      );
    });

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;

        // The badge overshoots then settles. elasticOut is too springy for
        // something this size — it reads as wobble, not weight.
        final pop = Curves.easeOutBack.transform(
          (t / 0.45).clamp(0.0, 1.0),
        );

        return CustomPaint(
          painter: _BurstPainter(
            progress: t,
            particles: _particles,
          ),
          child: Transform.scale(scale: 0.6 + 0.4 * pop, child: child),
        );
      },
      child: widget.child,
    );
  }
}

class _Particle {
  const _Particle({
    required this.angle,
    required this.distance,
    required this.size,
    required this.color,
    required this.spin,
    required this.delay,
  });

  final double angle;

  /// How far it travels, as a multiple of the badge's radius.
  final double distance;
  final double size;
  final Color color;
  final double spin;
  final double delay;
}

class _BurstPainter extends CustomPainter {
  _BurstPainter({required this.progress, required this.particles});

  final double progress;
  final List<_Particle> particles;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;

    final centre = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final paint = Paint()..style = PaintingStyle.fill;

    for (final p in particles) {
      // Each particle owns a slice of the timeline starting at its delay.
      final local = ((progress - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (local <= 0) continue;

      // Fast out, slowing as it goes — the way something thrown behaves.
      final eased = Curves.easeOutCubic.transform(local);
      final travel = radius * p.distance * eased;

      // A little gravity, so the burst falls rather than hanging.
      final gravity = radius * 0.35 * local * local;

      final offset = Offset(
        centre.dx + math.cos(p.angle) * travel,
        centre.dy + math.sin(p.angle) * travel + gravity,
      );

      // Holds full opacity for the first half, then fades out — a particle
      // that starts fading immediately never reads as solid.
      final opacity = local < 0.5 ? 1.0 : 1.0 - ((local - 0.5) / 0.5);

      paint.color = p.color.withValues(alpha: opacity.clamp(0.0, 1.0));

      // Rectangles, not circles: a spinning rectangle catches the eye at this
      // size where a dot just slides.
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      canvas.rotate(p.spin * eased);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: p.size,
            height: p.size * 1.8,
          ),
          Radius.circular(p.size * 0.3),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _BurstPainter old) =>
      old.progress != progress;
}
