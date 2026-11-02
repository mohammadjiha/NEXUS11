import 'package:flutter/material.dart';

import 'home_palette.dart';

/// One icon style for the whole player app: Phosphor duotone, tinted in the
/// brand indigo. Replaces the emojis that used to stand in for icons (⚡ 🔥 🏆 …),
/// which rendered differently on every phone and clashed with the palette.
///
/// ```dart
/// AppGlyph(PhosphorIconsDuotone.lightning)          // bare icon
/// AppGlyph(PhosphorIconsDuotone.fire, badge: true)  // icon in a tinted circle
/// AppGlyph.emoji('🏆')                              // legacy data that stores an emoji
/// ```
class AppGlyph extends StatelessWidget {
  const AppGlyph(
    this.icon, {
    super.key,
    this.size = 22,
    this.color,
    this.badge = false,
    this.badgeSize,
    this.badgeColor,
  }) : _fallback = null;

  const AppGlyph._fallback(
    String this._fallback, {
    super.key,
    this.size = 22,
    this.badge = false,
    this.badgeSize,
    this.badgeColor,
  })  : icon = null,
        color = null;

  /// Shows the Phosphor icon that stands for [emoji]. Set [onDark] when it
  /// sits on navy. Emojis that have no
  /// mapping (food photos fallback, user-typed text) are drawn as before.
  factory AppGlyph.emoji(
    String emoji, {
    Key? key,
    double size = 22,
    Color? color,
    bool badge = false,
    double? badgeSize,
    Color? badgeColor,
    bool onDark = false,
  }) {
    final g = AppGlyphs.of(emoji);
    if (g == null) {
      return AppGlyph._fallback(
        emoji,
        key: key,
        size: size,
        badge: badge,
        badgeSize: badgeSize,
        badgeColor: badgeColor,
      );
    }
    return AppGlyph(
      g.icon,
      key: key,
      size: size,
      // On the navy surfaces the brand indigo sinks; use its light tint.
      color: color ??
          (onDark && g.color == Hp.orange ? Hp.onHeroAccent : g.color),
      badge: badge,
      badgeSize: badgeSize,
      badgeColor: badgeColor,
    );
  }

  final DuoIcon? icon;
  final String? _fallback;
  final double size;

  /// Icon colour. Defaults to the brand indigo.
  final Color? color;

  /// Wraps the icon in a soft circle of its own colour.
  final bool badge;

  /// Diameter of the circle; defaults to twice the icon size.
  final double? badgeSize;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Hp.orange;
    final Widget glyph = icon == null
        ? Text(_fallback!, style: TextStyle(fontSize: size * 0.9, height: 1))
        : SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // The duotone fill: the same shape at low opacity.
                Icon(icon!.fill, size: size, color: c.withValues(alpha: 0.22)),
                Icon(icon!.line, size: size, color: c),
              ],
            ),
          );
    if (!badge) return glyph;
    final d = badgeSize ?? size * 2;
    return Container(
      width: d,
      height: d,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: badgeColor ?? c.withValues(alpha: 0.10),
        shape: BoxShape.circle,
      ),
      child: glyph,
    );
  }
}

/// An icon and the colour it is drawn in.
typedef Glyph = ({DuoIcon icon, Color color});

/// Emoji → icon table, so data that still stores an emoji (achievements,
/// AI plans, onboarding goals) renders in the app's icon style.
class AppGlyphs {
  const AppGlyphs._();

  static const bronze = Color(0xFFB4693C);
  static const silver = Color(0xFF8A94A6);
  static const gold = Color(0xFFD99A06);
  static const diamond = Color(0xFF0EA5E9);

  static const Map<String, Glyph> _map = {
    '⚡': (icon: PhosphorIconsDuotone.lightning, color: Hp.orange),
    '🔥': (icon: PhosphorIconsDuotone.fire, color: Hp.orange),
    '💪': (icon: PhosphorIconsDuotone.barbell, color: Hp.orange),
    '🏋': (icon: PhosphorIconsDuotone.barbell, color: Hp.orange),
    '👋': (icon: PhosphorIconsDuotone.handWaving, color: Hp.orange),
    '🏅': (icon: PhosphorIconsDuotone.medal, color: Hp.orange),
    '🎖': (icon: PhosphorIconsDuotone.medalMilitary, color: Hp.orange),
    '🩹': (icon: PhosphorIconsDuotone.bandaids, color: Hp.danger),
    '📅': (icon: PhosphorIconsDuotone.calendarCheck, color: Hp.orange),
    '🗓': (icon: PhosphorIconsDuotone.calendarBlank, color: Hp.orange),
    '🏆': (icon: PhosphorIconsDuotone.trophy, color: gold),
    '🤝': (icon: PhosphorIconsDuotone.handshake, color: Hp.orange),
    '🥉': (icon: PhosphorIconsDuotone.medal, color: bronze),
    '🥈': (icon: PhosphorIconsDuotone.medal, color: silver),
    '🥇': (icon: PhosphorIconsDuotone.medal, color: gold),
    '💎': (icon: PhosphorIconsDuotone.diamond, color: diamond),
    '🎯': (icon: PhosphorIconsDuotone.target, color: Hp.orange),
    '🌙': (icon: PhosphorIconsDuotone.moonStars, color: Hp.orange),
    '🚀': (icon: PhosphorIconsDuotone.rocketLaunch, color: Hp.orange),
    '⚖': (icon: PhosphorIconsDuotone.scales, color: Hp.orange),
    '😌': (icon: PhosphorIconsDuotone.smiley, color: Hp.good),
    '😤': (icon: PhosphorIconsDuotone.smileyNervous, color: Hp.warn),
    '🥵': (icon: PhosphorIconsDuotone.smileyXEyes, color: Hp.danger),
    '🪫': (icon: PhosphorIconsDuotone.batteryLow, color: Hp.orange),
    '🔋': (icon: PhosphorIconsDuotone.batteryMedium, color: Hp.orange),
    '💀': (icon: PhosphorIconsDuotone.skull, color: Hp.orange),
    '🧑‍🏫': (icon: PhosphorIconsDuotone.chalkboardTeacher, color: Hp.orange),
    '💡': (icon: PhosphorIconsDuotone.lightbulb, color: Hp.orange),
    '⚠': (icon: PhosphorIconsDuotone.warning, color: Hp.warn),
    '⏳': (icon: PhosphorIconsDuotone.hourglassMedium, color: Hp.warn),
    '⌚': (icon: PhosphorIconsDuotone.timer, color: Hp.orange),
    '⏰': (icon: PhosphorIconsDuotone.alarm, color: Hp.orange),
    '📍': (icon: PhosphorIconsDuotone.mapPin, color: Hp.orange),
    '⭐': (icon: PhosphorIconsDuotone.star, color: gold),
    '💳': (icon: PhosphorIconsDuotone.creditCard, color: Hp.orange),
    '💵': (icon: PhosphorIconsDuotone.money, color: Hp.orange),
    '🏦': (icon: PhosphorIconsDuotone.bank, color: Hp.orange),
    '🤖': (icon: PhosphorIconsDuotone.robot, color: Hp.orange),
    '🍗': (icon: PhosphorIconsDuotone.forkKnife, color: Hp.orange),
    '🍽': (icon: PhosphorIconsDuotone.forkKnife, color: Hp.orange),
    '🍱': (icon: PhosphorIconsDuotone.bowlFood, color: Hp.orange),
    '📊': (icon: PhosphorIconsDuotone.chartBar, color: Hp.orange),
    '📋': (icon: PhosphorIconsDuotone.clipboardText, color: Hp.orange),
    '🎉': (icon: PhosphorIconsDuotone.confetti, color: Hp.orange),
    '🧘': (icon: PhosphorIconsDuotone.flowerLotus, color: Hp.orange),
    '🔁': (icon: PhosphorIconsDuotone.arrowsClockwise, color: Hp.orange),
    '👍': (icon: PhosphorIconsDuotone.thumbsUp, color: Hp.orange),
    '👏': (icon: PhosphorIconsDuotone.handsClapping, color: Hp.orange),
    '🙏': (icon: PhosphorIconsDuotone.handHeart, color: Hp.orange),
    '✨': (icon: PhosphorIconsDuotone.sparkle, color: Hp.orange),
    '✅': (icon: PhosphorIconsDuotone.checkCircle, color: Hp.good),
    '💧': (icon: PhosphorIconsDuotone.drop, color: Hp.orange),
    '💊': (icon: PhosphorIconsDuotone.pill, color: Hp.orange),
  };

  /// The icon for [emoji], ignoring variation selectors (⚖️ == ⚖).
  static Glyph? of(String emoji) =>
      _map[emoji.replaceAll('️', '').trim()];

  /// Removes every emoji that has an icon from [text], for strings that used
  /// to carry decoration (`'💡 Plan suggestions'` → `'Plan suggestions'`).
  static String strip(String text) {
    var out = text.replaceAll('️', '');
    for (final e in _map.keys) {
      out = out.replaceAll(e, '');
    }
    return out.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }
}

/// A line of text led by an icon — the replacement for `'📍 $text'`.
/// Wraps like normal text; the icon takes the text colour unless [color] is set.
class GlyphLabel extends StatelessWidget {
  const GlyphLabel(
    this.icon,
    this.text, {
    super.key,
    this.style,
    this.color,
    this.textAlign,
  });

  final DuoIcon icon;
  final String text;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final fontSize =
        style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 14;
    return Text.rich(
      TextSpan(children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: AppGlyph(
              icon,
              size: fontSize * 1.15,
              color: color ?? style?.color,
            ),
          ),
        ),
        TextSpan(text: text),
      ]),
      style: style,
      textAlign: textAlign,
    );
  }
}

/// A Phosphor duotone icon: an outline glyph drawn over a soft fill glyph.
class DuoIcon {
  const DuoIcon(this.line, this.fill);

  final IconData line;
  final IconData fill;
}

/// The Phosphor duotone icons the app uses, from the bundled
/// `PhosphorDuotone` font (assets/fonts/Phosphor-Duotone.ttf, MIT).
/// Names and code points match phosphoricons.com; to add one, copy its pair
/// from the phosphor_flutter source (`PhosphorIconsDuotone.<name>`).
class PhosphorIconsDuotone {
  const PhosphorIconsDuotone._();

  static const _f = 'PhosphorDuotone';

  static const alarm = DuoIcon(
    IconData(0xe007, fontFamily: _f),
    IconData(0xe006, fontFamily: _f),
  );
  static const arrowsClockwise = DuoIcon(
    IconData(0xe095, fontFamily: _f),
    IconData(0xe094, fontFamily: _f),
  );
  static const bandaids = DuoIcon(
    IconData(0xe0b3, fontFamily: _f),
    IconData(0xe0b2, fontFamily: _f),
  );
  static const bank = DuoIcon(
    IconData(0xe0b5, fontFamily: _f),
    IconData(0xe0b4, fontFamily: _f),
  );
  static const barbell = DuoIcon(
    IconData(0xe0b7, fontFamily: _f),
    IconData(0xe0b6, fontFamily: _f),
  );
  static const batteryLow = DuoIcon(
    IconData(0xe0c5, fontFamily: _f),
    IconData(0xe0c4, fontFamily: _f),
  );
  static const batteryMedium = DuoIcon(
    IconData(0xe0c7, fontFamily: _f),
    IconData(0xe0c6, fontFamily: _f),
  );
  static const bowlFood = DuoIcon(
    IconData(0xeaa5, fontFamily: _f),
    IconData(0xeaa4, fontFamily: _f),
  );
  static const calendarBlank = DuoIcon(
    IconData(0xe10b, fontFamily: _f),
    IconData(0xe10a, fontFamily: _f),
  );
  static const calendarCheck = DuoIcon(
    IconData(0xe713, fontFamily: _f),
    IconData(0xe712, fontFamily: _f),
  );
  static const chalkboardTeacher = DuoIcon(
    IconData(0xe601, fontFamily: _f),
    IconData(0xe600, fontFamily: _f),
  );
  static const chartBar = DuoIcon(
    IconData(0xe151, fontFamily: _f),
    IconData(0xe150, fontFamily: _f),
  );
  static const checkCircle = DuoIcon(
    IconData(0xe185, fontFamily: _f),
    IconData(0xe184, fontFamily: _f),
  );
  static const clipboardText = DuoIcon(
    IconData(0xe199, fontFamily: _f),
    IconData(0xe198, fontFamily: _f),
  );
  static const confetti = DuoIcon(
    IconData(0xe81b, fontFamily: _f),
    IconData(0xe81a, fontFamily: _f),
  );
  static const creditCard = DuoIcon(
    IconData(0xe1d3, fontFamily: _f),
    IconData(0xe1d2, fontFamily: _f),
  );
  static const diamond = DuoIcon(
    IconData(0xe1ed, fontFamily: _f),
    IconData(0xe1ec, fontFamily: _f),
  );
  static const drop = DuoIcon(
    IconData(0xe211, fontFamily: _f),
    IconData(0xe210, fontFamily: _f),
  );
  static const fire = DuoIcon(
    IconData(0xe243, fontFamily: _f),
    IconData(0xe242, fontFamily: _f),
  );
  static const flowerLotus = DuoIcon(
    IconData(0xe6cd, fontFamily: _f),
    IconData(0xe6cc, fontFamily: _f),
  );
  static const forkKnife = DuoIcon(
    IconData(0xe263, fontFamily: _f),
    IconData(0xe262, fontFamily: _f),
  );
  static const handHeart = DuoIcon(
    IconData(0xe811, fontFamily: _f),
    IconData(0xe810, fontFamily: _f),
  );
  static const handWaving = DuoIcon(
    IconData(0xe581, fontFamily: _f),
    IconData(0xe580, fontFamily: _f),
  );
  static const handsClapping = DuoIcon(
    IconData(0xe6a1, fontFamily: _f),
    IconData(0xe6a0, fontFamily: _f),
  );
  static const handshake = DuoIcon(
    IconData(0xe583, fontFamily: _f),
    IconData(0xe582, fontFamily: _f),
  );
  static const hourglassMedium = DuoIcon(
    IconData(0xe2b9, fontFamily: _f),
    IconData(0xe2b8, fontFamily: _f),
  );
  static const lightbulb = DuoIcon(
    IconData(0xe2dd, fontFamily: _f),
    IconData(0xe2dc, fontFamily: _f),
  );
  static const lightning = DuoIcon(
    IconData(0xe2df, fontFamily: _f),
    IconData(0xe2de, fontFamily: _f),
  );
  static const mapPin = DuoIcon(
    IconData(0xe317, fontFamily: _f),
    IconData(0xe316, fontFamily: _f),
  );
  static const medal = DuoIcon(
    IconData(0xe321, fontFamily: _f),
    IconData(0xe320, fontFamily: _f),
  );
  static const medalMilitary = DuoIcon(
    IconData(0xecfd, fontFamily: _f),
    IconData(0xecfc, fontFamily: _f),
  );
  static const money = DuoIcon(
    IconData(0xe589, fontFamily: _f),
    IconData(0xe588, fontFamily: _f),
  );
  static const moonStars = DuoIcon(
    IconData(0xe58f, fontFamily: _f),
    IconData(0xe58e, fontFamily: _f),
  );
  static const pill = DuoIcon(
    IconData(0xe701, fontFamily: _f),
    IconData(0xe700, fontFamily: _f),
  );
  static const robot = DuoIcon(
    IconData(0xe763, fontFamily: _f),
    IconData(0xe762, fontFamily: _f),
  );
  static const rocketLaunch = DuoIcon(
    IconData(0xe401, fontFamily: _f),
    IconData(0xe3fe, fontFamily: _f),
  );
  static const scales = DuoIcon(
    IconData(0xe751, fontFamily: _f),
    IconData(0xe750, fontFamily: _f),
  );
  static const skull = DuoIcon(
    IconData(0xe917, fontFamily: _f),
    IconData(0xe916, fontFamily: _f),
  );
  static const smiley = DuoIcon(
    IconData(0xe437, fontFamily: _f),
    IconData(0xe436, fontFamily: _f),
  );
  static const smileyNervous = DuoIcon(
    IconData(0xe43d, fontFamily: _f),
    IconData(0xe43c, fontFamily: _f),
  );
  static const smileyXEyes = DuoIcon(
    IconData(0xe443, fontFamily: _f),
    IconData(0xe442, fontFamily: _f),
  );
  static const sparkle = DuoIcon(
    IconData(0xe6a3, fontFamily: _f),
    IconData(0xe6a2, fontFamily: _f),
  );
  static const star = DuoIcon(
    IconData(0xe46b, fontFamily: _f),
    IconData(0xe46a, fontFamily: _f),
  );
  static const target = DuoIcon(
    IconData(0xe47d, fontFamily: _f),
    IconData(0xe47c, fontFamily: _f),
  );
  static const thumbsUp = DuoIcon(
    IconData(0xe48f, fontFamily: _f),
    IconData(0xe48e, fontFamily: _f),
  );
  static const timer = DuoIcon(
    IconData(0xe493, fontFamily: _f),
    IconData(0xe492, fontFamily: _f),
  );
  static const trophy = DuoIcon(
    IconData(0xe67f, fontFamily: _f),
    IconData(0xe67e, fontFamily: _f),
  );
  static const warning = DuoIcon(
    IconData(0xe4e1, fontFamily: _f),
    IconData(0xe4e0, fontFamily: _f),
  );
}
