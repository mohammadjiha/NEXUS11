import 'package:flutter/material.dart';

import 'home_palette.dart';
import 'phosphor_duotone.dart';

export 'phosphor_duotone.dart';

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
    this.size,
    this.color,
    this.badge = false,
    this.badgeSize,
    this.badgeColor,
    this.filled = false,
    this.matchTextDirection,
  }) : _fallback = null;

  const AppGlyph._fallback(
    String this._fallback, {
    super.key,
    this.size,
    this.badge = false,
    this.badgeSize,
    this.badgeColor,
  })  : icon = null,
        color = null,
        filled = false,
        matchTextDirection = false;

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
  /// Defaults to the ambient [IconTheme] size, as [Icon] does.
  final double? size;

  /// Icon colour. Defaults to the ambient [IconTheme] colour, as [Icon] does.
  final Color? color;

  /// Wraps the icon in a soft circle of its own colour.
  final bool badge;

  /// Diameter of the circle; defaults to twice the icon size.
  final double? badgeSize;
  final Color? badgeColor;

  static final _bare = {
    PhosphorIconsDuotone.plus.line.codePoint,
    PhosphorIconsDuotone.minus.line.codePoint,
    PhosphorIconsDuotone.x.line.codePoint,
    // A tick reads as a box when its square fill is drawn behind it.
    PhosphorIconsDuotone.check.line.codePoint,
    PhosphorIconsDuotone.checks.line.codePoint,
  };

  /// Solid fill instead of the soft duotone one — for a selected tab.
  final bool filled;

  /// Mirror in right-to-left text, as Material's arrow_forward does.
  ///
  /// Left unset, directional glyphs (arrows, carets, send, sign out — see
  /// [_directional]) mirror on their own, so a back arrow points right in
  /// Arabic without every call site remembering to ask. Pass `false` to keep
  /// a directional glyph as drawn.
  final bool? matchTextDirection;

  /// Glyphs whose meaning depends on reading direction (back/forward, next,
  /// send, exit). Material mirrors its equivalents in RTL; the bundled
  /// Phosphor font does not, so [AppGlyph] does it.
  static final _directional = {
    for (final i in const [
      PhosphorIconsDuotone.arrowLeft,
      PhosphorIconsDuotone.arrowRight,
      PhosphorIconsDuotone.arrowLineLeft,
      PhosphorIconsDuotone.arrowLineRight,
      PhosphorIconsDuotone.arrowCircleLeft,
      PhosphorIconsDuotone.arrowCircleRight,
      PhosphorIconsDuotone.arrowFatLeft,
      PhosphorIconsDuotone.arrowFatRight,
      PhosphorIconsDuotone.arrowSquareLeft,
      PhosphorIconsDuotone.arrowSquareRight,
      PhosphorIconsDuotone.arrowBendUpLeft,
      PhosphorIconsDuotone.arrowBendUpRight,
      PhosphorIconsDuotone.arrowElbowDownLeft,
      PhosphorIconsDuotone.arrowElbowDownRight,
      PhosphorIconsDuotone.caretLeft,
      PhosphorIconsDuotone.caretRight,
      PhosphorIconsDuotone.caretDoubleLeft,
      PhosphorIconsDuotone.caretDoubleRight,
      PhosphorIconsDuotone.caretCircleLeft,
      PhosphorIconsDuotone.caretCircleRight,
      PhosphorIconsDuotone.caretLineLeft,
      PhosphorIconsDuotone.caretLineRight,
      PhosphorIconsDuotone.paperPlaneRight,
      PhosphorIconsDuotone.signIn,
      PhosphorIconsDuotone.signOut,
    ])
      i.line.codePoint,
  };

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final size = this.size ?? theme.size ?? 24;
    final c = color ?? theme.color ?? Hp.ink;
    final Widget glyph = icon == null
        ? Text(_fallback!, style: TextStyle(fontSize: size * 0.9, height: 1))
        : SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // The duotone fill: the same shape at low opacity. Skipped
                // for the bare marks (+, ×, −, ✓), whose fill is a square.
                if (!_bare.contains(icon!.line.codePoint))
                  Icon(icon!.fill,
                    size: size,
                    color: filled ? c : c.withValues(alpha: 0.22)),
                Icon(icon!.line, size: size, color: c),
              ],
            ),
          );
    final mirror = matchTextDirection ??
        (icon != null && _directional.contains(icon!.line.codePoint));
    final shown = mirror &&
            Directionality.maybeOf(context) == TextDirection.rtl
        ? Transform.flip(flipX: true, child: glyph)
        : glyph;
    if (!badge) return shown;
    final d = badgeSize ?? size * 2;
    return Container(
      width: d,
      height: d,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: badgeColor ?? c.withValues(alpha: 0.10),
        shape: BoxShape.circle,
      ),
      child: shown,
    );
  }
}

/// An icon and the colour it is drawn in.
typedef Glyph = ({DuoIcon icon, Color color});

/// Emoji → icon table, so data that still stores an emoji (achievements,
/// AI plans, onboarding goals) renders in the app's icon style.
class AppGlyphs {
  const AppGlyphs._();

  /// The brand indigo icons are drawn in.
  static const brand = Hp.orange;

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
    // Coach and admin screens
    '👨‍💼': (icon: PhosphorIconsDuotone.chalkboardTeacher, color: Hp.orange),
    '🧑': (icon: PhosphorIconsDuotone.user, color: Hp.orange),
    '👤': (icon: PhosphorIconsDuotone.user, color: Hp.orange),
    '👥': (icon: PhosphorIconsDuotone.users, color: Hp.orange),
    '📢': (icon: PhosphorIconsDuotone.megaphone, color: Hp.orange),
    '📣': (icon: PhosphorIconsDuotone.megaphone, color: Hp.orange),
    '📬': (icon: PhosphorIconsDuotone.envelopeOpen, color: Hp.orange),
    '🛡': (icon: PhosphorIconsDuotone.shieldCheck, color: Hp.orange),
    '📄': (icon: PhosphorIconsDuotone.fileText, color: Hp.orange),
    '📂': (icon: PhosphorIconsDuotone.folderOpen, color: Hp.orange),
    '📝': (icon: PhosphorIconsDuotone.notePencil, color: Hp.orange),
    '😴': (icon: PhosphorIconsDuotone.bed, color: Hp.orange),
    '🔑': (icon: PhosphorIconsDuotone.key, color: Hp.orange),
    '🔐': (icon: PhosphorIconsDuotone.lockKey, color: Hp.orange),
    '🧾': (icon: PhosphorIconsDuotone.receipt, color: Hp.orange),
    '💼': (icon: PhosphorIconsDuotone.briefcase, color: Hp.orange),
    '🏢': (icon: PhosphorIconsDuotone.buildings, color: Hp.orange),
    '🔧': (icon: PhosphorIconsDuotone.wrench, color: Hp.orange),
    '💸': (icon: PhosphorIconsDuotone.moneyWavy, color: Hp.orange),
    '💰': (icon: PhosphorIconsDuotone.coins, color: Hp.orange),
    '📈': (icon: PhosphorIconsDuotone.trendUp, color: Hp.orange),
    '🔄': (icon: PhosphorIconsDuotone.arrowsClockwise, color: Hp.orange),
    '🏃': (icon: PhosphorIconsDuotone.personSimpleRun, color: Hp.orange),
    '🍚': (icon: PhosphorIconsDuotone.bowlFood, color: Hp.orange),
    '🥗': (icon: PhosphorIconsDuotone.bowlFood, color: Hp.good),
    '🥑': (icon: PhosphorIconsDuotone.avocado, color: Hp.good),
    '❤': (icon: PhosphorIconsDuotone.heart, color: Hp.danger),
    '💬': (icon: PhosphorIconsDuotone.chatCircle, color: Hp.orange),
    '❌': (icon: PhosphorIconsDuotone.xCircle, color: Hp.danger),
    '🗑': (icon: PhosphorIconsDuotone.trash, color: Hp.danger),
    '✏': (icon: PhosphorIconsDuotone.pencilSimple, color: Hp.orange),
    '🔍': (icon: PhosphorIconsDuotone.magnifyingGlass, color: Hp.orange),
    '⛔': (icon: PhosphorIconsDuotone.prohibit, color: Hp.danger),
    '🚫': (icon: PhosphorIconsDuotone.prohibit, color: Hp.danger),
    '🕐': (icon: PhosphorIconsDuotone.clock, color: Hp.orange),
    '📲': (icon: PhosphorIconsDuotone.deviceMobile, color: Hp.orange),
    '🔴': (icon: PhosphorIconsDuotone.circle, color: Hp.danger),
    '🟠': (icon: PhosphorIconsDuotone.circle, color: Hp.warn),
    '🟢': (icon: PhosphorIconsDuotone.circle, color: Hp.good),
    '👌': (icon: PhosphorIconsDuotone.thumbsUp, color: Hp.good),
  };

  /// The icon for [emoji], ignoring variation selectors (⚖️ == ⚖).
  /// Skin tones are ignored too (🏋🏻 == 🏋).
  static Glyph? of(String emoji) => _map[emoji
      .replaceAll('️', '')
      .replaceAll(_skinTone, '')
      .trim()];

  static final _skinTone = RegExp('[\u{1F3FB}-\u{1F3FF}]', unicode: true);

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


/// Text that used to start with an emoji (`'✅ Fully paid'`), drawn as the
/// matching icon followed by the rest of the text. Emojis elsewhere in the
/// string are removed; a trailing emoji moves to the front. Text without a known emoji is shown unchanged.
class EmojiLabel extends StatelessWidget {
  const EmojiLabel(
    this.text, {
    super.key,
    this.style,
    this.color,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle? style;

  /// Icon colour; defaults to the emoji's own (✅ green, 🔴 red …).
  final Color? color;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final clean = text.replaceAll('️', '').trimLeft();
    Glyph? lead;
    var rest = clean;
    for (final e in AppGlyphs._map.keys) {
      if (clean.startsWith(e)) {
        lead = AppGlyphs._map[e];
        rest = clean.substring(e.length);
        break;
      }
      if (clean.trimRight().endsWith(e)) {
        lead = AppGlyphs._map[e];
        final t = clean.trimRight();
        rest = t.substring(0, t.length - e.length);
        break;
      }
    }
    rest = AppGlyphs.strip(rest);
    if (lead == null) {
      return Text(
        rest,
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
    final fontSize =
        style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 14;
    return Text.rich(
      TextSpan(children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: AppGlyph(
              lead.icon,
              size: fontSize * 1.15,
              color: color ?? lead.color,
            ),
          ),
        ),
        TextSpan(text: rest),
      ]),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
