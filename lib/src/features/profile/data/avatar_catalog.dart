import 'package:flutter/material.dart';

import '../../../core/theme/nexus_palette.dart';
import '../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../../core/utils/image_decode.dart';

/// The bundled avatar set.
///
/// Ids are the FILE STEMS — `avatar_01` … `avatar_23` — not indices. An id is
/// what gets written to the user's document, so it has to survive this list
/// being reordered or an avatar being retired. An index would silently point
/// at a different face the day the order changes.
class AvatarCatalog {
  const AvatarCatalog._();

  static const count = 23;

  static List<String> get ids => List.generate(
    count,
    (i) => 'avatar_${(i + 1).toString().padLeft(2, '0')}',
  );

  // WebP, not PNG. These are photographs, and PNG stores them losslessly —
  // paying full price for every pixel of a portrait that has no flat colour
  // and no transparency to preserve. The 23 avatars went from 6.99 MB to
  // 0.45 MB with no visible difference at the sizes they are drawn at.
  //
  // This changes the DOWNLOAD size only. Decoded memory is unchanged, because
  // a decoded bitmap is uncompressed either way — that is what cacheWidth is
  // for, and it is already applied below.
  static String pathFor(String id) => 'assets/images/avatars/$id.webp';

  /// True when [id] names an avatar that actually ships.
  ///
  /// Guards against a document written by an older or newer build: an id we
  /// don't have must fall back, not throw at paint time.
  static bool isKnown(String? id) =>
      id != null && id.isNotEmpty && ids.contains(id);
}

/// One string that names whatever picture a user has — an uploaded photo's
/// URL, or a bundled avatar's asset path.
///
/// This is what lets a chosen avatar appear OUTSIDE the profile screen.
/// Posts, comments and member lists don't hold a live reference to the author;
/// they hold a denormalised `userAvatar` STRING copied at write time. It has
/// always been a photo URL, and an avatar id is not a URL — so an avatar had
/// nowhere to go.
///
/// Rather than add a parallel `userAvatarId` to every one of those models (and
/// backfill them), the avatar travels as its own asset path. [UserAvatar] then
/// decides how to load it from the prefix: `assets/` means bundled, anything
/// else means network. Old documents keep working untouched — they hold a URL,
/// which is exactly what the `else` branch handles.
String avatarRef({String? photoUrl, String? avatarId}) {
  if ((photoUrl ?? '').isNotEmpty) return photoUrl!;
  if (AvatarCatalog.isKnown(avatarId)) return AvatarCatalog.pathFor(avatarId!);
  return '';
}

/// Draws whatever the user has, in priority order:
///
///   1. an uploaded photo   (photoUrl)
///   2. a chosen avatar     (avatarId)
///   3. their initials
///
/// The upload wins because it's a picture of the actual person, and because
/// choosing an avatar must not silently discard a photo they already took the
/// trouble to crop and upload.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.size,
    this.imageRef,
    this.photoUrl,
    this.avatarId,
    this.initials = '',
    this.borderColor,
    this.borderWidth = 0,
    this.shape = BoxShape.circle,
  });

  final double size;

  /// A single ref from [avatarRef] — used by callers that only have the
  /// denormalised string (a post's author, a comment's author, a member row).
  /// Takes priority over [photoUrl] / [avatarId] when supplied.
  final String? imageRef;

  final String? photoUrl;
  final String? avatarId;
  final String initials;
  final Color? borderColor;
  final double borderWidth;

  /// Circle by default. Pass `rectangle` when a caller supplies its own clip
  /// — a circle inside another clip is clipped twice and ends up smaller than
  /// the space it was given.
  final BoxShape shape;

  @override
  Widget build(BuildContext context) {
    // Resolve to ONE string, then load it. Callers may pass a ready ref, or
    // the two source fields, or neither.
    final ref = (imageRef ?? '').isNotEmpty
        ? imageRef!
        : avatarRef(photoUrl: photoUrl, avatarId: avatarId);

    Widget inner;
    if (ref.isEmpty) {
      inner = _initialsBox();
    } else if (ref.startsWith('assets/')) {
      inner = Image.asset(
        ref,
        fit: BoxFit.cover,
        width: size,
        height: size,
        // The SAME cap the network branch below already had. Both halves of
        // this widget draw at identical sizes, but only one of them was
        // capped — so a bundled 512x512 avatar decoded in full while an
        // uploaded photo did not. A roster of fifteen members paid about a
        // megabyte each for the difference.
        cacheWidth: decodePx(context, size),
        errorBuilder: (_, _, _) => _initialsBox(),
      );
    } else {
      inner = Image.network(
        ref,
        fit: BoxFit.cover,
        width: size,
        height: size,
        // Caps decoded pixels — a 3000px upload decoded at full size for a
        // 60pt circle is megabytes of memory per avatar on screen.
        cacheWidth: (size * 3).round(),
        errorBuilder: (_, _, _) => _initialsBox(),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        shape: shape,
        border: borderWidth > 0
            ? Border.all(
                color: borderColor ?? kBrandOrange,
                width: borderWidth,
              )
            : null,
      ),
      // Only clip when this widget owns the shape. A rectangle needs no clip,
      // and clipping one costs a saveLayer for nothing.
      clipBehavior: shape == BoxShape.circle ? Clip.antiAlias : Clip.none,
      child: inner,
    );
  }

  Widget _initialsBox() => Container(
    width: size,
    height: size,
    color: NexusPalette.fill,
    alignment: Alignment.center,
    child: Text(
      initials.isEmpty ? '?' : initials,
      style: TextStyle(
        // Scaled off the circle rather than a fixed sp, so the same widget
        // works at 10.w in a list row and 20.w on the profile header.
        fontSize: size * 0.36,
        fontWeight: FontWeight.w900,
        color: kBrandOrange,
      ),
    ),
  );
}
