import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_design.dart';
import '../../data/vendor_image_service.dart';

/// The three pictures a kitchen owns, and what each one needs to look sharp.
///
/// The numbers come from how each is DRAWN, not from taste:
///
///   logo   — at most 16% of screen width, rounded square. 1024px square is
///            several times what any phone needs, and leaves room to crop.
///   cover  — full screen width × 24% of screen height, about 2:1. A 430pt
///            iPhone at 3x is 1290 physical pixels across, so 1600 wide.
///   dish   — full-width cards at about 2:1, and a taller header on the dish
///            page. 1600×1000 (16:10) crops cleanly to both.
///
/// [minWidth] is the point below which the picture will visibly soften on a
/// large phone; anything under it gets a warning before it is uploaded.
enum VendorImageKind {
  logo(ceiling: 1024, minWidth: 400, quality: 90),
  cover(ceiling: 1600, minWidth: 1000, quality: 88),
  dish(ceiling: 1600, minWidth: 1000, quality: 88);

  const VendorImageKind({
    required this.ceiling,
    required this.minWidth,
    required this.quality,
  });

  final int ceiling;
  final int minWidth;
  final int quality;

  String get size => switch (this) {
    VendorImageKind.logo => '1024 × 1024',
    VendorImageKind.cover => '1600 × 800',
    VendorImageKind.dish => '1600 × 1000',
  };

  String get ratio => switch (this) {
    VendorImageKind.logo => L.t('Square 1:1', 'مربّعة 1:1'),
    VendorImageKind.cover => L.t('Wide 2:1', 'عريضة 2:1'),
    VendorImageKind.dish => L.t('Wide 16:10', 'عريضة 16:10'),
  };

  String get title => switch (this) {
    VendorImageKind.logo => L.t('Kitchen logo', 'شعار المطبخ'),
    VendorImageKind.cover => L.t('Cover banner', 'صورة الغلاف'),
    VendorImageKind.dish => L.t('Dish photo', 'صورة الصنف'),
  };

  /// What goes wrong with THIS kind of picture, specifically.
  List<String> get tips => switch (this) {
    VendorImageKind.logo => [
      L.t('Plain background, logo centred', 'خلفية سادة والشعار بالنص'),
      L.t(
        'Leave a margin — the corners are rounded',
        'اترك مسافة حول الشعار، الزوايا بتنقص لأنها مدوّرة',
      ),
    ],
    VendorImageKind.cover => [
      L.t(
        'Keep the food in the middle — edges crop on some phones',
        'خلّي الأكل بالنص، الأطراف بتنقص على بعض الشاشات',
      ),
      L.t(
        'No text on the picture — your name is shown under it',
        'بلا كتابة على الصورة، اسم المطبخ بيظهر تحتها',
      ),
    ],
    VendorImageKind.dish => [
      L.t(
        'A real photo of THIS dish, not a stock image',
        'صورة حقيقية لنفس الصنف، مش صورة من النت',
      ),
      L.t(
        'Daylight, close up, the plate in the middle',
        'ضوء نهار، من قريب، والصحن بالنص',
      ),
    ],
  };
}

/// Explains what makes a good picture, lets the kitchen pick one, and warns
/// before uploading one that will look soft.
///
/// Returns the bytes to upload, or null if they backed out at any step. The
/// caller keeps its own upload logic — this only replaces the bare
/// `pickAndShrink()` it used to call.
Future<Uint8List?> pickVendorImage(
  BuildContext context,
  VendorImageKind kind,
) async {
  final go = await showNxSheet<bool>(context, (_) => _GuideSheet(kind: kind));
  if (go != true) return null;

  final bytes = await VendorImageService.pickAndShrink(
    maxWidth: kind.ceiling,
    quality: kind.quality,
  );
  if (bytes == null) return null;

  // The picker only ever shrinks. A picture that comes back narrower than
  // the floor was that small to begin with — usually a screenshot, or a photo
  // forwarded through WhatsApp, which recompresses everything it carries.
  final width = await _widthOf(bytes);
  if (width != null && width < kind.minWidth && context.mounted) {
    final keep = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: NxColor.surface,
        shape: RoundedRectangleBorder(borderRadius: NxRadius.lgAll),
        title: Text(
          L.t('This picture is small', 'الصورة دقّتها قليلة'),
          style: NxType.title,
        ),
        content: Text(
          L.t(
            'It is $width pixels wide; ${kind.size} is recommended. It may look '
                'blurry on large phones. Photos sent through WhatsApp lose '
                'quality — use the original from your camera.',
            'عرضها $width بكسل، والأفضل ${kind.size}. ممكن تطلع مغبّشة على '
                'الشاشات الكبيرة. الصور يلي بتنبعت على واتساب بتخسر جودتها — '
                'استعمل الصورة الأصلية من الكاميرا.',
          ),
          style: NxType.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(
              L.t('Choose another', 'اختار غيرها'),
              style: NxType.body.copyWith(fontWeight: NxType.strong),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              L.t('Use it anyway', 'استعملها هيك'),
              style: NxType.body.copyWith(color: NxColor.muted),
            ),
          ),
        ],
      ),
    );
    if (keep != true) return null;
  }
  return bytes;
}

/// Width in pixels, or null if it could not be decoded — in which case the
/// upload goes ahead unwarned rather than being blocked on a check that failed.
Future<int?> _widthOf(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final w = frame.image.width;
    frame.image.dispose();
    codec.dispose();
    return w;
  } catch (caught) {
    logIgnoredError(caught, 'meal_vendors.vendor_image_guide');
    return null;
  }
}

class _GuideSheet extends StatelessWidget {
  const _GuideSheet({required this.kind});

  final VendorImageKind kind;

  @override
  Widget build(BuildContext context) {
    return NxSheet(
      title: kind.title,
      subtitle: L.t(
        'For a sharp picture on every phone',
        'عشان تطلع واضحة على كل الشاشات',
      ),
      children: [
        // The two numbers, big — the thing they came here to read.
        Row(
          children: [
            _spec(
              Icons.aspect_ratio_rounded,
              L.t('Shape', 'الشكل'),
              kind.ratio,
            ),
            SizedBox(width: NxSpace.xs),
            _spec(
              Icons.photo_size_select_large_rounded,
              L.t('Best size', 'أفضل مقاس'),
              kind.size,
            ),
          ],
        ),
        SizedBox(height: NxSpace.lg),

        for (final t in [
          ...kind.tips,
          L.t('JPG or PNG, under 5 MB', 'JPG أو PNG، وأقل من 5 ميجا'),
          L.t(
            'Not a screenshot, not forwarded from WhatsApp',
            'مش سكرين شوت، ومش منقولة من واتساب',
          ),
        ])
          Padding(
            padding: EdgeInsets.only(bottom: NxSpace.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  size: NxIconSize.sm,
                  color: NxColor.good,
                ),
                SizedBox(width: NxSpace.xs),
                Expanded(child: Text(t, style: NxType.body)),
              ],
            ),
          ),

        SizedBox(height: NxSpace.md),
        NxButton(
          label: L.t('Choose a picture', 'اختار صورة'),
          icon: Icons.photo_library_rounded,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    );
  }

  Widget _spec(IconData icon, String label, String value) => Expanded(
    child: NxInset(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: NxIconSize.md, color: NxColor.brandInk),
          SizedBox(height: NxSpace.xs),
          Text(label, style: NxType.caption),
          Text(
            value,
            // Digits stay left-to-right inside Arabic text.
            textDirection: TextDirection.ltr,
            style: NxType.heading,
          ),
        ],
      ),
    ),
  );
}
