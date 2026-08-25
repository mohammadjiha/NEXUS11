import 'package:cached_network_image/cached_network_image.dart';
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

/// A remote image that is kept ON DISK after the first download.
///
/// WHY THIS EXISTS
/// ───────────────
/// `Image.network` and `NetworkImage` have no disk cache at all. Flutter's
/// ImageCache is memory-only, capped (~100 MB / 1000 entries), and emptied
/// when the process dies. So every avatar, post photo, product shot and chat
/// thumbnail was re-downloaded:
///
///   • every time the app was launched,
///   • whenever it scrolled far enough to be evicted from memory,
///   • and on every low-memory reclaim while backgrounded.
///
/// That is slow on a phone connection, and it is billed: these files live in
/// Firebase Storage, so the same photo was paid for again on every launch.
///
/// A PROVIDER, NOT A WIDGET
/// ────────────────────────
/// This returns an ImageProvider rather than wrapping CachedNetworkImage the
/// widget, so it drops into both places the app already draws remote images:
/// `Image(image: ...)` — which keeps every existing errorBuilder,
/// loadingBuilder and frameBuilder exactly as written — and
/// `DecorationImage(image: ...)`, which the widget cannot serve at all.
///
/// [cacheWidth] / [cacheHeight] behave exactly like the `Image.network`
/// parameters of the same name: physical pixels, capping how large the bitmap
/// is DECODED, which is separate from how large the file is. Passing neither
/// returns the provider unwrapped.
ImageProvider netImage(String url, {int? cacheWidth, int? cacheHeight}) {
  return ResizeImage.resizeIfNeeded(
    cacheWidth,
    cacheHeight,
    CachedNetworkImageProvider(url),
  );
}
