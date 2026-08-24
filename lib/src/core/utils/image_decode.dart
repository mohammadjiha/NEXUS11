import 'package:flutter/widgets.dart';

/// How many PHYSICAL pixels an image should be decoded at, given the width it
/// will actually be drawn at in logical points.
///
/// `Image.asset`'s `cacheWidth` is in device pixels, not logical points, and
/// leaving it off is not "no limit on quality" — it is "decode the file at its
/// full size, forever". A 512×512 PNG becomes 512 × 512 × 4 bytes = **1 MB of
/// RAM** the moment it is decoded, whether it is painted into a 40-point
/// avatar or a full-screen hero. Compressing the file on disk changes none of
/// that: the bitmap is uncompressed by definition.
///
/// Fifteen members on a roster screen is fifteen megabytes for artwork that
/// needs about one. That is what drops frames while scrolling, and what makes
/// the OS reclaim the app while it is in the background.
///
/// Multiplying by the real device pixel ratio rather than a hard-coded 3 keeps
/// the image sharp on a 3x phone without decoding 2.25× more pixels than a 2x
/// phone can ever show.
int decodePx(BuildContext context, double logicalWidth) =>
    (logicalWidth * MediaQuery.devicePixelRatioOf(context)).round();

/// For the few call sites with no BuildContext in reach.
///
/// 3 is the highest ratio any shipping iPhone uses, so this never under-decodes
/// — it just leaves a little on the table on a 2x screen.
int decodePxNoContext(double logicalWidth) => (logicalWidth * 3).round();
