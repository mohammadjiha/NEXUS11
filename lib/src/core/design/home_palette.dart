import 'package:flutter/material.dart';

import 'nexus_athletic.dart';
import 'nexus_tokens.dart';

/// The home screen's palette, for screens that should look like home.
///
/// Same names as [Ax], so a screen moves over by swapping `Ax.` for `Hp.`.
/// Deep navy #252B5C for the header and text, indigo #4F46E5 for buttons,
/// today and anything you press, #F8F9FC for the page — the colours of
/// player_dashboard_screen.dart.
///
/// Contrast on white: ink 13:1 · muted 4.8:1 · indigo 6.3:1. White on indigo
/// is 6.3:1, so text on an indigo button is white (not navy, as on orange).
class Hp {
  const Hp._();

  // Surfaces
  static const ground = Color(0xFFF8F9FC);
  static const surface = Colors.white;
  static const fill = Color(0xFFF1F3F8);
  static const line = Color(0xFFE5E7EB);
  static const faint = Color(0xFFC7CBD6);

  // Ink
  static const ink = Color(0xFF252B5C);
  static const inkSoft = Color(0xFF3F4675);
  static const muted = Color(0xFF6B7280);

  // The header
  static const hero = ink;
  static const heroRaised = Color(0xFF353C72);
  static const onHeroMuted = Color(0xFFB4B9DA);

  /// Indigo for text and icons ON the navy header, where [orange] (#4F46E5)
  /// would sink into the navy. 6.7:1 on [hero].
  static const onHeroAccent = Color(0xFFA5B4FC);

  // The accent — indigo where the player palette had orange.
  static const orange = Color(0xFF4F46E5);
  static const orangeText = Color(0xFF4F46E5);
  static const orangeBg = Color(0xFFEEF0FF);
  static const onOrange = Colors.white;
  static const blue = Color(0xFF4F46E5);
  static const blueText = Color(0xFF4F46E5);
  static const blueBg = Color(0xFFEEF0FF);

  // Status
  static const good = Color(0xFF10B981);
  static const goodText = Ax.goodText;
  static const goodBg = Ax.goodBg;
  static const warn = Color(0xFFB45309);
  static const warnBg = Color(0xFFFFF7E6);
  static const danger = Ax.danger;
  static const dangerBg = Ax.dangerBg;

  /// Green that still reads on the navy header (rest day, done).
  static const goodOnHero = Ax.goodOnHero;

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
      color: orange.withValues(alpha: 0.30),
      blurRadius: 18,
      offset: const Offset(0, 8),
    ),
  ];

  static BoxDecoration get card => BoxDecoration(
    color: surface,
    borderRadius: NxRadius.lgAll,
    boxShadow: cardShadow,
  );

  static TextStyle get numeral => NxType.numeral.copyWith(color: ink);
  static TextStyle get display => NxType.display.copyWith(color: ink);
  static TextStyle get title => NxType.title.copyWith(color: ink);
  static TextStyle get heading => NxType.heading.copyWith(color: ink);
  static TextStyle get body => NxType.body.copyWith(color: ink);
  static TextStyle get caption => NxType.caption.copyWith(color: muted);
}
