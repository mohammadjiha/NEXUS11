import 'package:flutter/material.dart';

import 'nexus_tokens.dart';

/// The player's palette — "clean athletic".
///
/// The kitchen has its own warm palette in [NxColor]; players get this one:
/// an ice ground, white cards, deep navy for text and for the single dark
/// "hero" surface on a screen, NEXUS orange for actions and food, blue for
/// the body.
///
/// Sizes, spacing, radii and motion are shared with the kitchen through
/// nexus_tokens.dart — only colour, shadow and the text colour differ.
///
/// Measured contrast on white: ink 16:1 · muted 5.4:1 · blueText 5.7:1 ·
/// orangeText 5.2:1 · good 4.5:1 · danger 6.1:1. On the orange: navy 6.0:1
/// (white is 2.8:1 — never put white text on [orange]).
class Ax {
  const Ax._();

  // Surfaces
  static const ground = Color(0xFFF3F6FB);
  static const surface = Colors.white;
  static const fill = Color(0xFFEEF2F8);
  static const line = Color(0xFFE3E9F3);
  static const faint = Color(0xFFB9C4D8);

  // Ink
  static const ink = Color(0xFF0B1B3F);
  static const inkSoft = Color(0xFF33456B);
  static const muted = Color(0xFF5B6B8C);

  // The hero — the one dark surface on a screen.
  static const hero = ink;
  static const heroRaised = Color(0xFF1A2D57);
  static const onHeroMuted = Color(0xFF9FB0D6);

  // Accents
  static const orange = Color(0xFFF97316);
  static const orangeText = Color(0xFFC2410C);
  static const orangeBg = Color(0xFFFFF1E6);
  static const onOrange = ink;
  static const blue = Color(0xFF2F6BFF);
  static const blueText = Color(0xFF1F5AE6);
  static const blueBg = Color(0xFFE8EFFF);

  // Status
  static const good = Color(0xFF12A150);
  static const goodText = Color(0xFF067647);
  static const goodBg = Color(0xFFE6F6EC);
  static const warn = Color(0xFFB54708);
  static const warnBg = Color(0xFFFFF4E5);
  static const danger = Color(0xFFB42318);
  static const dangerBg = Color(0xFFFEECEB);

  /// Green that still reads on the navy hero (rest day, done).
  static const goodOnHero = Color(0xFF6EE7A0);

  // Shadows — navy-tinted, two layers.
  static final List<BoxShadow> cardShadow = [
    BoxShadow(
      color: ink.withValues(alpha: 0.04),
      blurRadius: 2,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: ink.withValues(alpha: 0.06),
      blurRadius: 18,
      offset: const Offset(0, 8),
    ),
  ];
  static final List<BoxShadow> heroShadow = [
    BoxShadow(
      color: ink.withValues(alpha: 0.25),
      blurRadius: 24,
      offset: const Offset(0, 10),
    ),
  ];
  static final List<BoxShadow> orangeShadow = [
    BoxShadow(
      color: orange.withValues(alpha: 0.35),
      blurRadius: 18,
      offset: const Offset(0, 8),
    ),
  ];

  static BoxDecoration get card => BoxDecoration(
    color: surface,
    borderRadius: NxRadius.lgAll,
    boxShadow: cardShadow,
  );

  // Text in the player's navy, sizes from the shared scale.
  static TextStyle get numeral => NxType.numeral.copyWith(color: ink);
  static TextStyle get display => NxType.display.copyWith(color: ink);
  static TextStyle get title => NxType.title.copyWith(color: ink);
  static TextStyle get heading => NxType.heading.copyWith(color: ink);
  static TextStyle get body => NxType.body.copyWith(color: ink);
  static TextStyle get caption => NxType.caption.copyWith(color: muted);
}
