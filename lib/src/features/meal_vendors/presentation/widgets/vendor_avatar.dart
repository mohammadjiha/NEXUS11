import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:nexus/core/localization/app_localizations.dart';

import '../../../../core/theme/nexus_palette.dart';

/// A kitchen's logo, or its first letter when it has none.
///
/// WHY THERE IS A FALLBACK AT ALL
/// ──────────────────────────────
/// Every kitchen has no logo on its first day, and some will never upload
/// one. An empty box, a broken-image glyph or a generic restaurant icon all
/// say the same unhelpful thing — and the generic icon says it worst, because
/// then every kitchen in the market looks identical.
///
/// A letter on a colour tells them apart at a glance and never looks like a
/// failure. The colour comes from the kitchen's id, so it is the same on the
/// market card, the detail screen and the kitchen's own dashboard — a kitchen
/// that changes colour between screens reads as two kitchens.
class VendorAvatar extends StatelessWidget {
  const VendorAvatar({
    super.key,
    required this.name,
    required this.vendorId,
    this.logoUrl = '',
    required this.size,
    this.radiusFactor = 0.28,
    this.color,
    this.letterColor,
  });

  /// Overrides the per-kitchen colour of the letter fallback — for a place
  /// where the kitchen's hashed colour would fight its surroundings (the
  /// kitchen's own orange header). Players still see the hashed colour.
  final Color? color;
  final Color? letterColor;

  final String name;
  final String vendorId;
  final String logoUrl;

  /// Side length in logical pixels. The caller decides, because this is drawn
  /// at four sizes across three screens.
  final double size;

  /// Corner radius as a fraction of [size], so a 40px and a 96px avatar are
  /// the same shape rather than the same number of pixels rounded.
  final double radiusFactor;

  /// Palette for the fallback. Drawn from the app's own tokens rather than
  /// random hues: a colour that appears nowhere else would read as a bug.
  static const _colours = [
    NexusPalette.brand,
    NexusPalette.protein,
    NexusPalette.carbs,
    NexusPalette.water,
    NexusPalette.good,
    NexusPalette.fiber,
  ];

  /// The colour this kitchen is drawn in, wherever it appears.
  ///
  /// Public and static because the storefront paints its cover fallback with
  /// it. A kitchen whose banner is one colour and whose logo tile is another
  /// looks like two kitchens on the same page.
  static Color colourFor(String vendorId) {
    if (vendorId.isEmpty) return NexusPalette.brand;
    // Sum of code units, not hashCode. Dart's String.hashCode is not
    // guaranteed stable across runs or platforms, so the same kitchen could
    // come out a different colour on a different phone — or after an upgrade.
    var sum = 0;
    for (final c in vendorId.codeUnits) {
      sum += c;
    }
    return _colours[sum % _colours.length];
  }

  Color get _colour => color ?? colourFor(vendorId);

  /// First character of the name, or '؟' when there is nothing to show.
  ///
  /// characters-aware via runes: an Arabic name's first letter is one rune but
  /// `name[0]` on an emoji or a combining mark would slice a code unit in half
  /// and render a replacement box.
  String get _initial {
    final t = name.trim();
    if (t.isEmpty) return L.t('?', '؟');
    return String.fromCharCode(t.runes.first).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * radiusFactor);

    if (logoUrl.trim().isNotEmpty) {
      return ClipRRect(
        borderRadius: radius,
        child: CachedNetworkImage(
          imageUrl: logoUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          // Both fall back to the letter rather than to a spinner or a broken
          // glyph: a logo that is slow or gone should still leave a kitchen
          // looking like itself.
          placeholder: (_, _) => _letter(radius),
          errorWidget: (_, _, _) => _letter(radius),
        ),
      );
    }
    return _letter(radius);
  }

  /// Whichever of ink or white reads better on [bg].
  ///
  /// WHY THIS IS COMPUTED AND NOT A LOOKUP
  /// ─────────────────────────────────────
  /// The first version of this said "brand gets ink, the other five get
  /// white", reasoning that only the orange was light. Measuring the six
  /// against the 4.5:1 floor for text this size proved that wrong twice:
  /// carbs came out 3.82:1 and good 3.41:1 with white on them — both
  /// failures, both invisible to a reading of the code.
  ///
  /// So the choice is made from the actual luminance, which cannot be wrong
  /// about a colour and cannot go stale if the palette is retuned. All six
  /// tokens clear 4.5:1 under this rule: 6.93, 4.89, 5.08, 4.67, 5.69, 6.01.
  static Color _textOn(Color bg) {
    final l = bg.computeLuminance();
    final whiteOnIt = 1.05 / (l + 0.05);
    final inkOnIt = (l + 0.05) / (NexusPalette.ink.computeLuminance() + 0.05);
    return inkOnIt >= whiteOnIt ? NexusPalette.ink : Colors.white;
  }

  Widget _letter(BorderRadius radius) {
    final colour = _colour;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: colour, borderRadius: radius),
      alignment: Alignment.center,
      child: Text(
        _initial,
        style: TextStyle(
          color: letterColor ?? _textOn(colour),
          fontSize: size * 0.42,
          fontWeight: FontWeight.w900,
          height: 1,
        ),
      ),
    );
  }
}
