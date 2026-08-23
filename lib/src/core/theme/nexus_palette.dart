import 'package:flutter/material.dart';

/// The redesign's colour tokens, in one place.
///
/// Until now every redesigned screen declared its own `_kInk`, `_kMuted`,
/// `_kFill` at the top of the file. Those three always agreed, but the
/// ACCENT colours did not: protein was iOS blue on one screen and a different
/// blue on another, "good" was `#1A7A30` here and `#34C759` there, and a
/// warning was `#FF3B30`, `#C0392B` or `#E53935` depending on who wrote it.
///
/// The result is what you see on the nutrition tab: a warm orange brand sat
/// next to a handful of stock iOS system colours, each at full saturation.
/// They don't clash with each other so much as they clash with belonging to
/// anything — they look like defaults, because they are.
///
/// Everything below is built the same way instead: one tonal step, one level
/// of saturation, anchored on the brand orange. They still tell things apart;
/// they just look chosen.
class NexusPalette {
  const NexusPalette._();

  // ── Brand ──────────────────────────────────────────────────────────────────
  /// Also exported from splash_screen.dart as kBrandOrange, which is where the
  /// rest of the app imports it from. Repeated here so a screen can pull its
  /// whole palette from one import.
  static const brand = Color(0xFFF97316);

  // ── Neutrals ───────────────────────────────────────────────────────────────
  /// Body text and headings.
  static const ink = Color(0xFF0D0D0F);

  /// Secondary text, captions, inactive icons.
  static const muted = Color(0xFF6E6E73);

  /// Card and control fill on a white page.
  static const fill = Color(0xFFF5F5F7);

  /// Hairlines and unchecked control outlines.
  static const line = Color(0xFFD1D1D6);

  /// Placeholder text and empty-state artwork.
  static const faint = Color(0xFFC7C7CC);

  // ── Status ─────────────────────────────────────────────────────────────────
  /// "Done": a completed meal, a taken supplement, a finished day.
  ///
  /// Deliberately NOT the brand orange. Orange means "this is the app talking";
  /// green means "you did this". Collapsing the two would leave nothing to
  /// mark completion with.
  static const good = Color(0xFF2E9E5B);

  /// Over target, blocked, destructive.
  static const bad = Color(0xFFC7433F);

  // ── Macros ─────────────────────────────────────────────────────────────────
  // The hue mapping is unchanged — protein cool, carbs warm, fat red — so
  // nobody has to relearn which bar is which. Only the values moved, from
  // saturated iOS system colours to a deeper, quieter set that sits beside
  // orange instead of shouting over it.
  //
  //   protein  #007AFF → #147C8C   iOS blue → deep teal
  //   carbs    #FF9500 → #B8730E   iOS orange → amber
  //                                (also stops carbs colliding with the brand)
  //   fat      #FF3B30 → #C7433F   iOS red → brick, same value as `bad`
  static const protein = Color(0xFF147C8C);
  static const carbs = Color(0xFFB8730E);
  static const fat = Color(0xFFC7433F);

  /// Fibre was already a muted brown and needed no change.
  static const fiber = Color(0xFF8B572A);

  /// Drinking water. Was `#5AC8FA`, a pale iOS cyan that washed out on white.
  static const water = Color(0xFF2E7C9E);

  // ── Food quality score ─────────────────────────────────────────────────────
  // Three bands, previously three unrelated colours from three different
  // palettes (#1A7A30 custom green, #007AFF iOS blue, #C0392B flat-ui red).
  // Now: good / brand / bad, the same three the rest of the app uses.
  static const scoreHigh = good;
  static const scoreMid = brand;
  static const scoreLow = bad;

  /// Pale grounds for the score badges, at a matched lightness.
  static const scoreHighBg = Color(0xFFE7F5EC);
  static const scoreMidBg = Color(0xFFFDF0E4);
  static const scoreLowBg = Color(0xFFFAEBEA);
}
