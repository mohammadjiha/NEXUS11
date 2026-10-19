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
    this.hasMachines = false,
  });

  final TourSlide slide;
  final double t;
  final String name;
  final bool hasCoach;
  final bool hasMachines;

  static const w = 220.0;
  static const h = 440.0;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: w,
        height: h,
        child: _Phone(
          child: switch (slide) {
            TourSlide.welcome => _Welcome(name: name, t: t),
            TourSlide.plan => _Plan(t: t),
            TourSlide.session => _Session(t: t, scan: hasMachines),
            TourSlide.progress => _Progress(t: t),
            TourSlide.food => _Food(t: t),
            TourSlide.people => _People(t: t, coach: hasCoach),
            TourSlide.start => _Start(t: t),
          },
        ),
      );
}

const _ts = TextStyle(fontFamily: 'Tajawal', color: Ax.ink);

/// A pulsing finger at [at] (fractions of the screen), pressing at the top
/// of the loop.
class _Finger extends StatelessWidget {
  const _Finger({required this.t, required this.at});
  final double t;
  final Alignment at;

  @override
  Widget build(BuildContext context) {
    final press = (math.sin(t * 2 * math.pi) + 1) / 2; // 0…1
    return Align(
      alignment: at,
      child: Transform.scale(
        scale: 0.9 + 0.12 * press,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 34 + 14 * press,
              height: 34 + 14 * press,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Ax.orange.withValues(alpha: 0.22 * (1 - press) + 0.08),
              ),
            ),
            const Icon(Icons.touch_app_rounded, size: 26, color: Ax.ink),
          ],
        ),
      ),
    );
  }
}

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

Widget _title(String s) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(s,
            style: _ts.copyWith(fontSize: 15, fontWeight: FontWeight.w900)),
      ),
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

class _Plan extends StatelessWidget {
  const _Plan({required this.t});
  final double t;

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          Column(
            children: [
              _title(L.t('What are you training today?', 'شو بدك تلعب اليوم؟')),
              for (final (en, ar, sets, first) in [
                ('Push', 'صدر وأكتاف', 18, true),
                ('Pull', 'ظهر وبايسبس', 16, false),
                ('Legs', 'أرجل', 17, false),
              ])
                _card(
                  color: first ? Ax.orangeBg : null,
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: first ? Ax.orange : Ax.fill,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(Icons.fitness_center_rounded,
                            size: 16, color: first ? Ax.onOrange : Ax.muted),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(L.t(en, ar),
                                style: _ts.copyWith(
                                    fontSize: 13, fontWeight: FontWeight.w900)),
                            Text(L.t('$sets sets', '$sets جولة'),
                                style: _ts.copyWith(
                                    fontSize: 10.5, color: Ax.muted)),
                          ],
                        ),
                      ),
                      Icon(Icons.play_circle_fill_rounded,
                          size: 22, color: first ? Ax.orange : Ax.line),
                    ],
                  ),
                ),
              _card(
                color: Ax.fill,
                child: Text(
                  L.t('3 workouts · 5 days left', '3 تمارين · 5 أيام متبقية'),
                  style: _ts.copyWith(
                      fontSize: 11, fontWeight: FontWeight.w700, color: Ax.muted),
                ),
              ),
            ],
          ),
          _Finger(t: t, at: const AlignmentDirectional(0.7, -0.42).resolve(Directionality.of(context))),
        ],
      );
}

class _Session extends StatelessWidget {
  const _Session({required this.t, required this.scan});
  final double t;
  final bool scan;

  @override
  Widget build(BuildContext context) {
    final ticked = t > 0.5;
    return Stack(
      children: [
        Column(
          children: [
            _card(
              color: Ax.ink,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(L.t('Bench press', 'ضغط صدر'),
                            style: _ts.copyWith(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w900)),
                      ),
                      if (scan)
                        const Icon(Icons.qr_code_scanner_rounded,
                            color: Colors.white, size: 16),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(L.t('Not for me', 'ما بناسبني'),
                              style: _ts.copyWith(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(L.t('3 × 8–12 · 2 left in the tank', '3 × 8–12 · خلّي 2 بالخزان'),
                      style: _ts.copyWith(
                          color: Colors.white70, fontSize: 10)),
                ],
              ),
            ),
            for (final (i, kg) in [(1, 40), (2, 40), (3, 42.5)])
              _card(
                pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                color: i == 1 || (i == 2 && ticked) ? Ax.goodBg : null,
                child: Row(
                  children: [
                    Text('$i',
                        style: _ts.copyWith(
                            fontSize: 12, fontWeight: FontWeight.w900)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(L.t('$kg kg × 10', '$kg كغ × 10'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _ts.copyWith(fontSize: 12)),
                    ),
                    Icon(
                      i == 1 || (i == 2 && ticked)
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: i == 1 || (i == 2 && ticked) ? Ax.good : Ax.line,
                    ),
                  ],
                ),
              ),
            _card(
              color: Ax.orangeBg,
              child: Row(
                children: [
                  const Icon(Icons.timer_outlined, size: 16, color: Ax.orangeText),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(L.t('Rest 01:30', 'راحة 01:30'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _ts.copyWith(
                            fontSize: 12, fontWeight: FontWeight.w900)),
                  ),
                ],
              ),
            ),
          ],
        ),
        _Finger(
          t: t,
          at: const AlignmentDirectional(0.8, -0.18).resolve(Directionality.of(context)),
        ),
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.t});
  final double t;

  @override
  Widget build(BuildContext context) {
    final grow = 0.4 + 0.5 * ((math.sin(t * 2 * math.pi) + 1) / 2);
    Widget tile(String emoji, String n, String label) => Expanded(
          child: _card(
            pad: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Column(
              children: [
                Text(emoji, style: const TextStyle(fontSize: 18)),
                Text(n,
                    style: _ts.copyWith(
                        fontSize: 15, fontWeight: FontWeight.w900)),
                Text(label,
                    style: _ts.copyWith(fontSize: 9.5, color: Ax.muted)),
              ],
            ),
          ),
        );
    return Column(
      children: [
        _title(L.t('Your progress', 'تقدّمك')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              tile('🔥', '5', L.t('day streak', 'أيام ورا بعض')),
              tile('🏆', '120', L.t('trophies', 'كأس')),
            ],
          ),
        ),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(L.t('Bench press record', 'رقمك بضغط الصدر'),
                  style: _ts.copyWith(
                      fontSize: 11.5, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              SizedBox(
                height: 54,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final f in [0.35, 0.45, 0.5, 0.62, grow])
                      Expanded(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          height: 54 * f,
                          decoration: BoxDecoration(
                            color: f == grow ? Ax.orange : Ax.line,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _card(
          color: Ax.ink,
          child: Row(
            children: [
              const Text('🏋️', style: TextStyle(fontSize: 16)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(L.t('Share an achievement card', 'شارك بطاقة إنجاز'),
                    style: _ts.copyWith(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800)),
              ),
              const Icon(Icons.ios_share_rounded, color: Ax.orange, size: 16),
            ],
          ),
        ),
      ],
    );
  }
}

class _Food extends StatelessWidget {
  const _Food({required this.t});
  final double t;

  @override
  Widget build(BuildContext context) {
    final eaten = 0.45 + 0.2 * ((math.sin(t * 2 * math.pi) + 1) / 2);
    Widget macro(String l, double v, Color c) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              SizedBox(
                width: 54,
                child: Text(l, style: _ts.copyWith(fontSize: 10.5)),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                      value: v, minHeight: 7, color: c, backgroundColor: Ax.fill),
                ),
              ),
            ],
          ),
        );
    return Column(
      children: [
        _title(L.t('Today\'s food', 'أكل اليوم')),
        _card(
          child: Row(
            children: [
              SizedBox(
                width: 62,
                height: 62,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: eaten,
                      strokeWidth: 7,
                      color: Ax.orange,
                      backgroundColor: Ax.fill,
                    ),
                    Text('${(eaten * 2200).round()}',
                        style: _ts.copyWith(
                            fontSize: 11, fontWeight: FontWeight.w900)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  children: [
                    macro(L.t('Protein', 'بروتين'), 0.6, Ax.orange),
                    macro(L.t('Carbs', 'كارب'), 0.45, Ax.blueText),
                    macro(L.t('Fat', 'دهون'), 0.35, Ax.goodText),
                  ],
                ),
              ),
            ],
          ),
        ),
        for (final (en, ar, kcal) in [
          ('Breakfast', 'فطور', 520),
          ('Lunch', 'غدا', 740),
        ])
          _card(
            pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.restaurant_rounded, size: 16, color: Ax.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(L.t(en, ar),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _ts.copyWith(fontSize: 12)),
                ),
                Text(L.t('$kcal kcal', '$kcal سعرة'),
                    style: _ts.copyWith(
                        fontSize: 11, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
      ],
    );
  }
}

class _People extends StatelessWidget {
  const _People({required this.t, required this.coach});
  final double t;
  final bool coach;

  @override
  Widget build(BuildContext context) {
    final shown = t > 0.35;
    Widget bubble(String s, {required bool mine}) => Align(
          alignment:
              mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: mine ? Ax.orange : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: mine ? null : Border.all(color: Ax.line),
            ),
            child: Text(s,
                style: _ts.copyWith(
                    fontSize: 11,
                    color: mine ? Ax.onOrange : Ax.ink,
                    fontWeight: FontWeight.w700)),
          ),
        );
    return Column(
      children: [
        _title(coach ? L.t('Your coach', 'مدربك') : L.t('Community', 'المجتمع')),
        if (coach) ...[
          bubble(L.t('How did legs go?', 'كيف كان تمرين الأرجل؟'), mine: false),
          if (shown) bubble(L.t('Great — a new record! 💪', 'ممتاز — رقم جديد! 💪'), mine: true),
        ] else ...[
          _card(
            child: Row(
              children: [
                const CircleAvatar(radius: 12, backgroundColor: Ax.fill,
                    child: Icon(Icons.person, size: 14, color: Ax.muted)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(L.t('Omar trained today 💪', 'عمر تمرّن اليوم 💪'),
                      style: _ts.copyWith(fontSize: 11.5)),
                ),
                Icon(Icons.favorite_rounded,
                    size: 15, color: shown ? Ax.danger : Ax.line),
              ],
            ),
          ),
        ],
        const SizedBox(height: 4),
        _card(
          color: Ax.orangeBg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.handshake_rounded,
                      size: 16, color: Ax.orangeText),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(L.t('Workout buddy', 'رفيق الالتزام'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _ts.copyWith(
                            fontSize: 12, fontWeight: FontWeight.w900)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(L.t('You 2/3 · Ahmad 3/3 🎉', 'إنت 2/3 · أحمد 3/3 🎉'),
                  style: _ts.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ],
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
