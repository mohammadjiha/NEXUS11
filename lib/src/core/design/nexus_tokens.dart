import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../theme/nexus_palette.dart';

/// NEXUS design tokens — the only numbers a screen is allowed to use.
///
/// WHY THIS FILE EXISTS
/// ────────────────────
/// An audit of lib/ (293 Dart files) before this was written found:
///
///   61 different font sizes      (2,619 uses)
///   28 different corner radii    (1,250 uses)
///  191 different hand-typed hex colours (3,149 uses — three times as many
///      as the 964 uses of NexusPalette that were meant to replace them)
///   33 different all-round paddings, 9 different shadow blurs
///
/// No one of those is wrong. Together they are why the app reads as
/// "assembled": a 13 next to a 13.5 next to a 14 is not a hierarchy, it is
/// noise the eye notices without being able to name.
///
/// THE RULE
/// ────────
/// A screen built on the design system uses ONLY what is in this file and in
/// nexus_components.dart. If a value is missing, it is added here — once, with
/// a name — not typed into the screen. The kitchen dashboard is the first
/// screen held to this; the rest follow it.
///
/// Tokens are getters, not constants, because Sizer's `.w`/`.sp` resolve
/// against the device at runtime.

// ── Colour roles ─────────────────────────────────────────────────────────────

/// Colours by what they are FOR, not what they look like. Built on
/// NexusPalette — this does not add a second palette, it names the jobs.
class NxColor {
  const NxColor._();

  // Surfaces
  /// The page behind the cards.
  static const ground = NexusPalette.fill;

  /// Cards, sheets, anything that floats on [ground].
  static const surface = Colors.white;

  /// A well inside a card (customer details, a locked field).
  static const inset = NexusPalette.fill;

  // Text & icons
  static const ink = NexusPalette.ink;
  static const muted = NexusPalette.muted;
  static const faint = NexusPalette.faint;
  static const line = NexusPalette.line;

  /// Text or icon on a dark ([ink]) or [brand] fill.
  static const onInk = Colors.white;

  /// Secondary text on an [ink] fill.
  static const onInkMuted = Colors.white70;

  // Brand
  /// Fills and large surfaces only — 2.80:1 on white, too light for text.
  static const brand = NexusPalette.brand;

  /// The brand, for icons and text on white. Orange-700, 5.18:1 — clears the
  /// WCAG 2.2 bars (3:1 for meaningful icons, 4.5:1 for text) and still reads
  /// as the brand. Was declared privately as `_iconOrange` in two files.
  static const brandInk = Color(0xFFC2410C);

  /// Text or icon on a [brand] fill: ink, 6.93:1. White on brand is 2.80:1.
  static const onBrand = NexusPalette.ink;

  // Status
  static const good = NexusPalette.good;
  static const bad = NexusPalette.bad;

  /// A status that is neither good nor bad nor new — "in progress".
  static const neutral = Color(0xFF3A3A3C);

  /// The pale ground behind a coloured icon or chip. One alpha everywhere —
  /// the audit found .10, .12 and .35 used for the same job.
  static Color tint(Color c) => c.withValues(alpha: 0.11);

  /// A border that marks a tinted block as urgent (a dispute, an allergy).
  static Color edge(Color c) => c.withValues(alpha: 0.40);
}

// ── Type ────────────────────────────────────────────────────────────────────

/// Five sizes, two weights. That is the whole scale.
///
///   display  20  screen & sheet titles, the big numbers
///   title    17  a card's headline figure, a dialog title
///   heading 15.5 section headers, card titles, button labels
///   body     14  everything you read
///   caption 12.5 metadata, labels under numbers, chips
///
/// Each step is ≥ 1.1× the one below — enough to be SEEN as a different
/// level, which 13 → 13.5 → 14 is not. Weights: w800 for anything that is a
/// label or a title, regular for anything that is read. w700 is kept for
/// emphasis inside body text only.
///
/// Tajawal is already applied app-wide by AppTheme, so no fontFamily here.
class NxType {
  const NxType._();

  static const strong = FontWeight.w800;
  static const emphasis = FontWeight.w700;

  static TextStyle get display => TextStyle(
        fontSize: 20.sp,
        fontWeight: strong,
        color: NxColor.ink,
        letterSpacing: -0.4,
        height: 1.2,
      );

  static TextStyle get title => TextStyle(
        fontSize: 17.sp,
        fontWeight: strong,
        color: NxColor.ink,
        height: 1.25,
      );

  static TextStyle get heading => TextStyle(
        fontSize: 15.5.sp,
        fontWeight: strong,
        color: NxColor.ink,
        height: 1.3,
      );

  static TextStyle get body => TextStyle(
        fontSize: 14.sp,
        color: NxColor.ink,
        height: 1.45,
      );

  static TextStyle get caption => TextStyle(
        fontSize: 12.5.sp,
        color: NxColor.muted,
        height: 1.35,
      );

  /// Counters that animate — tabular so 9 → 10 does not shift the layout.
  static TextStyle get figure => display.copyWith(
        height: 1,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}

// ── Space ───────────────────────────────────────────────────────────────────

/// A 4-point scale, in Sizer width units (1w ≈ 4pt on a 390pt phone).
///
/// Width units for BOTH directions on purpose. The old screens mixed `.h`
/// for vertical gaps and `.w` for horizontal ones; on a tall phone 1.h is
/// 2.2× 1.w, so the "same" gap was a different size depending on which way
/// it ran. Square spacing keeps the rhythm.
class NxSpace {
  const NxSpace._();

  static double get xxs => 1.w; //  4
  static double get xs => 2.w; //  8
  static double get sm => 3.w; // 12
  static double get md => 4.w; // 16
  static double get lg => 5.w; // 20
  static double get xl => 6.w; // 24
  static double get xxl => 8.w; // 32

  /// Page gutter — the distance from the screen edge to a card.
  static double get gutter => md;

  static Widget get gapXxs => SizedBox.square(dimension: xxs);
  static Widget get gapXs => SizedBox.square(dimension: xs);
  static Widget get gapSm => SizedBox.square(dimension: sm);
  static Widget get gapMd => SizedBox.square(dimension: md);
  static Widget get gapLg => SizedBox.square(dimension: lg);
  static Widget get gapXl => SizedBox.square(dimension: xl);
}

// ── Shape ───────────────────────────────────────────────────────────────────

/// Three radii and a pill. Nested corners step DOWN one level (a card's
/// inset uses [md] inside a card's [lg]) so the inner curve sits parallel to
/// the outer one.
class NxRadius {
  const NxRadius._();

  static double get sm => 2.w; //  8 — quantity badges, small tiles
  static double get md => 3.5.w; // 14 — buttons, fields, insets, icon tiles
  static double get lg => 5.w; // 20 — cards, groups
  static double get sheet => 6.w; // 24 — top of a bottom sheet
  static const double pill = 999;

  static BorderRadius get smAll => BorderRadius.circular(sm);
  static BorderRadius get mdAll => BorderRadius.circular(md);
  static BorderRadius get lgAll => BorderRadius.circular(lg);
  static BorderRadius get pillAll => BorderRadius.circular(pill);
}

// ── Elevation ───────────────────────────────────────────────────────────────

/// Two shadows. Cards float a little; the tab bar floats a lot. Anything
/// else sits flat — a shadow on everything is the same as none.
class NxShadow {
  const NxShadow._();

  static const List<BoxShadow> none = [];

  static final List<BoxShadow> card = [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.05),
      blurRadius: 14,
      offset: const Offset(0, 4),
    ),
  ];

  static final List<BoxShadow> floating = [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.18),
      blurRadius: 18,
      offset: const Offset(0, 6),
    ),
  ];
}

// ── Icons ───────────────────────────────────────────────────────────────────

class NxIconSize {
  const NxIconSize._();

  static double get xs => 15.sp; // inline with caption text, badges
  static double get sm => 17.sp; // inline with body text
  static double get md => 20.sp; // in a tile or button
  static double get hero => 46.sp; // empty states
}

// ── Motion ──────────────────────────────────────────────────────────────────

/// Durations by what is moving. Fast for feedback on a touch, base for a
/// view changing, slow for something arriving.
class NxMotion {
  const NxMotion._();

  static const fast = Duration(milliseconds: 180); // selection, press
  static const base = Duration(milliseconds: 260); // tab switch, chip swap
  static const slow = Duration(milliseconds: 360); // a card entering
  static const count = Duration(milliseconds: 650); // a number counting
  static const breathe = Duration(milliseconds: 1100); // attention pulse

  static const Curve enter = Curves.easeOutCubic;
  static const Curve standard = Curves.easeInOut;
}
