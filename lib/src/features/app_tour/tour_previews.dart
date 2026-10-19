import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/nexus_athletic.dart';
import 'app_tour_state.dart';

/// The small "phone" on each tour slide: a live mock of the screen it talks
/// about, drawn with the app's own colours — not a screenshot, so it follows
/// the language and never goes out of date with a redesign. [t] (0…1, on a
/// loop) moves the tapping finger and the bits that animate.
///
/// Drawn at a fixed size (220 × 440) and scaled by the caller.
class TourPreview extends StatelessWidget {
  const TourPreview({
    super.key,
    required this.slide,
    required this.t,
    this.name = '',
    this.hasCoach = false,
  });

  final TourSlide slide;
  final double t;
  final String name;
  final bool hasCoach;

  static const w = 220.0;
  static const h = 440.0;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: w,
        height: h,
        child: _Phone(
          child: switch (slide) {
            TourSlide.welcome => _Welcome(name: name, t: t),
            TourSlide.workout => _TryIt(t: t),
            TourSlide.start => _Start(t: t),
          },
        ),
      );
}

const _ts = TextStyle(fontFamily: 'Tajawal', color: Ax.ink);

class _Phone extends StatelessWidget {
  const _Phone({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: Ax.ink,
          borderRadius: BorderRadius.circular(34),
          boxShadow: [
            BoxShadow(
              color: Ax.ink.withValues(alpha: 0.25),
              blurRadius: 24,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(27),
          child: ColoredBox(
            color: Ax.ground,
            child: Column(
              children: [
                // The notch.
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Container(
                    width: 64,
                    height: 14,
                    decoration: BoxDecoration(
                      color: Ax.ink,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      );
}

Widget _card({required Widget child, Color? color, EdgeInsets? pad}) =>
    Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      padding: pad ?? const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color ?? Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: color == null ? Border.all(color: Ax.line) : null,
      ),
      child: child,
    );

class _Welcome extends StatelessWidget {
  const _Welcome({required this.name, required this.t});
  final String name;
  final double t;

  @override
  Widget build(BuildContext context) {
    final glow = (math.sin(t * 2 * math.pi) + 1) / 2;
    return Container(
      color: Ax.ink,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset('assets/images/nexus_logo_white.png',
              height: 34,
              errorBuilder: (_, _, _) => Text('NEXUS',
                  style: _ts.copyWith(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w900))),
          const SizedBox(height: 18),
          Text(
            name.isEmpty ? L.t('Welcome!', 'أهلاً فيك!') : L.t('Welcome, $name!', 'أهلاً $name!'),
            style: _ts.copyWith(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 22),
          for (final (icon, en, ar) in [
            (Icons.calendar_month_rounded, 'Your plan', 'خطتك'),
            (Icons.fitness_center_rounded, 'Your workouts', 'تمارينك'),
            (Icons.insights_rounded, 'Your progress', 'تقدّمك'),
          ])
            Container(
              margin: const EdgeInsets.fromLTRB(22, 0, 22, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08 + 0.05 * glow),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(icon, color: Ax.orange, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(L.t(en, ar),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _ts.copyWith(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The hands-on slide: no picture of the Workout tab — an invitation to
/// tap the real one.
class _TryIt extends StatelessWidget {
  const _TryIt({required this.t});
  final double t;

  @override
  Widget build(BuildContext context) {
    final press = (math.sin(t * 2 * math.pi) + 1) / 2; // 0…1
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 120 + 30 * press,
                height: 120 + 30 * press,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Ax.orange.withValues(alpha: 0.10 + 0.12 * (1 - press)),
                ),
              ),
              Container(
                width: 92,
                height: 92,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Ax.orange,
                ),
                child: const Icon(Icons.fitness_center_rounded,
                    size: 44, color: Ax.onOrange),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              L.t('On the app itself — no pictures.',
                  'على التطبيق نفسه — مش صورة.'),
              textAlign: TextAlign.center,
              style: _ts.copyWith(fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _Start extends StatelessWidget {
  const _Start({required this.t});
  final double t;

  @override
  Widget build(BuildContext context) {
    final ring = (math.sin(t * 2 * math.pi) + 1) / 2;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 90 + 20 * ring,
              height: 90 + 20 * ring,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Ax.orange.withValues(alpha: 0.18 * (1 - ring) + 0.06),
              ),
            ),
            const Icon(Icons.notifications_active_rounded,
                size: 46, color: Ax.orange),
          ],
        ),
        const SizedBox(height: 18),
        _card(
          child: Row(
            children: [
              const Icon(Icons.chat_bubble_rounded, size: 15, color: Ax.blueText),
              const SizedBox(width: 6),
              Expanded(
                child: Text(L.t('Your coach replied', 'مدربك رد عليك'),
                    style: _ts.copyWith(fontSize: 11.5)),
              ),
            ],
          ),
        ),
        _card(
          child: Row(
            children: [
              const Icon(Icons.fitness_center_rounded,
                  size: 15, color: Ax.orangeText),
              const SizedBox(width: 6),
              Expanded(
                child: Text(L.t('Workout reminder at 6 pm', 'تذكير بالتمرين الساعة 6'),
                    style: _ts.copyWith(fontSize: 11.5)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
