import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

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

/// Colours by what they are FOR, not what they look like.
class NxColor {
  const NxColor._();

  // A WARM PALETTE, ON PURPOSE
  // ──────────────────────────
  // The first pass borrowed the app's cool greys (#F5F5F7, #6E6E73 — Apple's
  // system neutrals) and a near-black header. Correct, and cold: food on a
  // grey hospital ground. Every neutral here is pulled a few degrees toward
  // orange — cream instead of grey, espresso instead of black — so the
  // orange reads as the heat of the page rather than a sticker on it.
  //
  // Contrast, measured: ink on ground 15.9:1 · muted on white 5.2:1 ·
  // brandInk on white 5.2:1 · white on the hero's dark end 5.2:1 · white on
  // the brand button 4.4–5.8:1.

  // Surfaces
  /// The page behind the cards — warm cream, not grey.
  static const ground = Color(0xFFFBF6F1);

  /// Cards, sheets, anything that floats on [ground].
  static const surface = Colors.white;

  /// A well inside a card (customer details, a locked field).
  static const inset = Color(0xFFF7EFE7);

  // Text & icons
  /// Espresso. Pure black on cream looks printed; this looks inked.
  static const ink = Color(0xFF231A15);
  static const muted = Color(0xFF7A6A5F);
  static const faint = Color(0xFFD6C8BC);
  static const line = Color(0xFFEBDFD4);

  /// Text or icon on a dark ([ink]/[night]) fill or on the hero gradient.
  static const onInk = Colors.white;
  static const onInkMuted = Color(0xB3FFFFFF); // white 70%

  /// The floating tab bar — the one dark thing on the screen.
  static const night = Color(0xFF231A15);

  // Brand
  /// Tangerine. Fills and large surfaces — too light for small text on white.
  static const brand = Color(0xFFF26A1B);

  /// The brand for icons and text on white. Orange-700, 5.18:1.
  static const brandInk = Color(0xFFC2410C);

  /// Text or icon on a flat [brand] fill: espresso, 5.7:1.
  static const onBrand = ink;

  // Status
  /// Green-700 — 5.0:1 on white, so it works as chip text, not only as a dot.
  static const good = Color(0xFF15803D);
  static const bad = Color(0xFFC7433F);

  /// A status that is neither good nor bad nor new — "in progress".
  static const neutral = Color(0xFF5B4B41);

  // Macros — one family. Rose, saffron and herb sit with tangerine the way
  // tomato, turmeric and parsley sit on a plate; the old teal/amber/brick set
  // came from the nutrition screens and argued with the orange.
  static const kcal = brand;
  static const protein = Color(0xFFE5484D);
  static const carbs = Color(0xFFF5A524);
  static const fat = Color(0xFF46A758);

  // The hero — the header at the top of a working screen.
  //
  // A gradient from tangerine to burnt orange, lit from the top corner. It
  // carries the kitchen's name and its live numbers in white; the numbers
  // sit on the darker half, where white clears 4:1 and more.
  static const heroTop = Color(0xFFF26A1B);
  static const heroMid = Color(0xFFD9500E);
  static const heroBottom = Color(0xFFB83A08);
  static const onPanel = Colors.white;
  static const onPanelMuted = Color(0xD9FFFFFF); // white 85%
  static const panelLine = Color(0x38FFFFFF); // white 22%
  static const panelRaised = Color(0x29FFFFFF); // white 16%

  /// A highlight that reads on orange: warm butter. For the "something is
  /// waiting" dot on the hero, where orange-on-orange would vanish.
  static const signal = Color(0xFFFFE08A);

  /// The pale ground behind a coloured icon or chip. One alpha everywhere.
  static Color tint(Color c) => c.withValues(alpha: 0.11);

  /// A border that marks a tinted block as urgent (a dispute, an allergy).
  static Color edge(Color c) => c.withValues(alpha: 0.40);
}

/// Gradients, named. Two — the hero and the brand button. A third would be
/// decoration.
class NxGradient {
  const NxGradient._();

  static const hero = LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [NxColor.heroTop, NxColor.heroMid, NxColor.heroBottom],
    stops: [0, 0.55, 1],
  );

  /// The main action. Deep enough at both ends for white text (4.4–5.8:1).
  static const brand = LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [Color(0xFFD24A0B), Color(0xFFB53C08)],
  );
}

// ── Type ────────────────────────────────────────────────────────────────────

/// A major-third scale (×1.2–1.4), two weights.
///
///   numeral  34  the live counts on the pass — read from across a counter
///   display  24  screen & sheet titles
///   title    19  a ticket's headline (its time, its total), dialog titles
///   heading  16  card titles, section headers, button labels
///   body     14  everything you read
///   caption 12.5 metadata, labels under numbers, chips
///
/// The first version of this scale topped out at 20 with body at 14 — a
/// 1.4× spread from top to bottom, which is why everything read at the same
/// volume. This one spreads 2.7×: the number that matters is unmistakably
/// the number that matters. Tracking tightens as size grows.
///
/// Tajawal is already applied app-wide by AppTheme, so no fontFamily here.
class NxType {
  const NxType._();

  static const strong = FontWeight.w800;
  static const emphasis = FontWeight.w700;
  static const _tabular = [FontFeature.tabularFigures()];

  static TextStyle get numeral => TextStyle(
    fontSize: 34.sp,
    fontWeight: strong,
    color: NxColor.ink,
    letterSpacing: -1.2,
    height: 1,
    fontFeatures: _tabular,
  );

  static TextStyle get display => TextStyle(
    fontSize: 24.sp,
    fontWeight: strong,
    color: NxColor.ink,
    letterSpacing: -0.6,
    height: 1.15,
  );

  static TextStyle get title => TextStyle(
    fontSize: 19.sp,
    fontWeight: strong,
    color: NxColor.ink,
    letterSpacing: -0.3,
    height: 1.2,
    fontFeatures: _tabular,
  );

  static TextStyle get heading => TextStyle(
    fontSize: 16.sp,
    fontWeight: strong,
    color: NxColor.ink,
    height: 1.3,
  );

  static TextStyle get body =>
      TextStyle(fontSize: 14.sp, color: NxColor.ink, height: 1.5);

  static TextStyle get caption =>
      TextStyle(fontSize: 12.5.sp, color: NxColor.muted, height: 1.35);

  /// A small label that names a group ("النوع", "لليوم الواحد").
  static TextStyle get overline => caption.copyWith(
    fontWeight: strong,
    color: NxColor.muted,
    letterSpacing: 0.4,
  );

  /// Counters that animate — tabular so 9 → 10 does not shift the layout.
  static TextStyle get figure => numeral;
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

  // Two layers each — a tight contact shadow plus a soft ambient one — in a
  // warm near-black (stone-900) rather than pure black. One flat black blur
  // is the default every template ships; the pair reads as an object
  // resting on a surface.
  static const _warm = Color(0xFF1C1917);

  static final List<BoxShadow> card = [
    BoxShadow(
      color: _warm.withValues(alpha: 0.04),
      blurRadius: 2,
      offset: const Offset(0, 1),
    ),
    BoxShadow(
      color: _warm.withValues(alpha: 0.06),
      blurRadius: 16,
      offset: const Offset(0, 6),
    ),
  ];

  static final List<BoxShadow> floating = [
    BoxShadow(
      color: _warm.withValues(alpha: 0.10),
      blurRadius: 4,
      offset: const Offset(0, 2),
    ),
    BoxShadow(
      color: _warm.withValues(alpha: 0.22),
      blurRadius: 28,
      offset: const Offset(0, 12),
    ),
  ];

  /// Under the brand-orange action — the glow of the colour, not a grey.
  static final List<BoxShadow> brand = [
    BoxShadow(
      color: NxColor.brand.withValues(alpha: 0.35),
      blurRadius: 20,
      offset: const Offset(0, 8),
    ),
  ];
}

// ── Icons ───────────────────────────────────────────────────────────────────

class NxIconSize {
  const NxIconSize._();

  static double get xs => 15.sp; // inline with caption text, badges
  static double get sm => 17.sp; // inline with body text
  static double get md => 20.sp; // in a tile or button
  static double get lg => 24.sp; // empty-state medallion
  static double get hero => 46.sp;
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
