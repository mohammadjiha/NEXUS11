import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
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
            L.t('Plain background, logo centred',
                'خلفية سادة والشعار بالنص'),
            L.t('Leave a margin — the corners are rounded',
                'اترك مسافة حول الشعار، الزوايا بتنقص لأنها مدوّرة'),
          ],
        VendorImageKind.cover => [
            L.t('Keep the food in the middle — edges crop on some phones',
                'خلّي الأكل بالنص، الأطراف بتنقص على بعض الشاشات'),
            L.t('No text on the picture — your name is shown under it',
                'بلا كتابة على الصورة، اسم المطبخ بيظهر تحتها'),
          ],
        VendorImageKind.dish => [
            L.t('A real photo of THIS dish, not a stock image',
                'صورة حقيقية لنفس الصنف، مش صورة من النت'),
            L.t('Daylight, close up, the plate in the middle',
                'ضوء نهار، من قريب، والصحن بالنص'),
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
  final go = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _GuideSheet(kind: kind),
  );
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
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4.w),
        ),
        title: Text(
          L.t('This picture is small', 'الصورة دقّتها قليلة'),
          style: TextStyle(
            fontSize: 15.5.sp,
            fontWeight: FontWeight.w800,
            color: NexusPalette.ink,
          ),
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
          style: TextStyle(
            fontSize: 14.sp,
            color: NexusPalette.ink,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(
              L.t('Choose another', 'اختار غيرها'),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: NexusPalette.ink,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              L.t('Use it anyway', 'استعملها هيك'),
              style: TextStyle(fontSize: 14.sp, color: NexusPalette.muted),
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
  } catch (_) {
    return null;
  }
}

class _GuideSheet extends StatelessWidget {
  const _GuideSheet({required this.kind});

  final VendorImageKind kind;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(5.w, 1.2.h, 5.w, 3.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 0.6.h,
                decoration: BoxDecoration(
                  color: NexusPalette.line,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              kind.title,
              style: TextStyle(
                fontSize: 20.sp,
                fontWeight: FontWeight.w800,
                color: NexusPalette.ink,
              ),
            ),
            SizedBox(height: 0.4.h),
            Text(
              L.t('For a sharp picture on every phone',
                  'عشان تطلع واضحة على كل الشاشات'),
              style: TextStyle(fontSize: 14.sp, color: NexusPalette.muted),
            ),
            SizedBox(height: 2.h),

            // The two numbers, big — the thing they came here to read.
            Row(
              children: [
                _spec(Icons.aspect_ratio_rounded, L.t('Shape', 'الشكل'),
                    kind.ratio),
                SizedBox(width: 2.5.w),
                _spec(Icons.photo_size_select_large_rounded,
                    L.t('Best size', 'أفضل مقاس'), kind.size),
              ],
            ),
            SizedBox(height: 2.h),

            for (final t in [
              ...kind.tips,
              L.t('JPG or PNG, under 5 MB',
                  'JPG أو PNG، وأقل من 5 ميجا'),
              L.t('Not a screenshot, not forwarded from WhatsApp',
                  'مش سكرين شوت، ومش منقولة من واتساب'),
            ])
              Padding(
                padding: EdgeInsets.only(bottom: 1.h),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_circle_rounded,
                        size: 15.sp, color: NexusPalette.good),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Text(
                        t,
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: NexusPalette.ink,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            SizedBox(height: 1.5.h),
            SizedBox(
              width: double.infinity,
              height: 13.w,
              child: ElevatedButton.icon(
                onPressed: () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: NexusPalette.ink,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                ),
                icon: Icon(Icons.photo_library_rounded, size: 16.sp),
                label: Text(
                  L.t('Choose a picture', 'اختار صورة'),
                  style: TextStyle(
                    fontSize: 15.5.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _spec(IconData icon, String label, String value) => Expanded(
        child: Container(
          padding: EdgeInsets.all(3.5.w),
          decoration: BoxDecoration(
            color: NexusPalette.fill,
            borderRadius: BorderRadius.circular(3.5.w),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 16.sp, color: NexusPalette.brand),
              SizedBox(height: 0.8.h),
              Text(
                label,
                style: TextStyle(fontSize: 12.5.sp, color: NexusPalette.muted),
              ),
              Text(
                value,
                // Digits stay left-to-right inside Arabic text.
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontSize: 15.5.sp,
                  fontWeight: FontWeight.w800,
                  color: NexusPalette.ink,
                ),
              ),
            ],
          ),
        ),
      );
}
