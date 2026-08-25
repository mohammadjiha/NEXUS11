import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../data/resources_repository.dart';
import '../../domain/models/resource_model.dart';
import 'resources_tab.dart' show ResourceCover;

/// One article, workshop or tip, read in full.
class ResourceDetailScreen extends ConsumerWidget {
  const ResourceDetailScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(resourceProvider(id));

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The cover runs under the status bar, so its icons flip to white.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: async.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: kBrandOrange),
          ),
          error: (e, _) => _centered(context, '$e'),
          data: (item) {
            if (item == null) {
              return _centered(
                context,
                L.t('This resource is no longer available.',
                    'هذه المادة لم تعد متاحة.'),
              );
            }
            return _body(context, ref, item);
          },
        ),
      ),
    );
  }

  Widget _centered(BuildContext context, String text) {
    return SafeArea(
      child: Column(
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: EdgeInsets.all(4.w),
              child: _RoundButton(
                icon: Icons.arrow_back_rounded,
                onTap: () => Navigator.pop(context),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(9.w),
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                    color: NexusPalette.muted,
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, ResourceItem item) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final liked = item.isLikedBy(uid);
    final topInset = MediaQuery.paddingOf(context).top;

    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: 6.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Cover ──
          // The back button floats ON the cover rather than in an app bar, so
          // the image can run behind the status bar.
          Stack(
            children: [
              ResourceCover(
                item: item,
                height: 34.h,
                radius: BorderRadiusDirectional.only(
                  bottomStart: Radius.circular(8.w),
                  bottomEnd: Radius.circular(8.w),
                ).resolve(Directionality.of(context)),
              ),
              // A scrim under the button. On a pale cover a white glyph on a
              // translucent white disc would vanish.
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.35),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.45],
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                top: topInset + 1.h,
                start: 4.w,
                child: _RoundButton(
                  icon: Icons.arrow_back_rounded,
                  onTap: () => Navigator.pop(context),
                  onImage: true,
                ),
              ),
            ],
          ),

          Padding(
            padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (item.tags.isNotEmpty) ...[
                  Wrap(
                    spacing: 2.w,
                    runSpacing: 1.h,
                    children: item.tags.map(_chip).toList(),
                  ),
                  SizedBox(height: 1.6.h),
                ],

                Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 24.sp,
                    fontWeight: FontWeight.w900,
                    color: NexusPalette.ink,
                    letterSpacing: -0.8,
                    height: 1.25,
                  ),
                ),
                SizedBox(height: 1.6.h),

                _metaRow(context, item, liked, () {
                  ref
                      .read(resourcesRepositoryProvider)
                      .toggleLike(item.id, !liked);
                }),

                if (item.authorName.isNotEmpty) ...[
                  SizedBox(height: 2.5.h),
                  _author(item),
                ],

                SizedBox(height: 3.h),
                // Plain text with blank-line paragraph breaks. NOT markdown:
                // rendering markdown needs a package, and rendering HTML needs
                // a sanitiser — neither is in the app, and an unsanitised
                // renderer on user-facing content is a real hazard.
                ...item.body
                    .split(RegExp(r'\n\s*\n'))
                    .map((p) => p.trim())
                    .where((p) => p.isNotEmpty)
                    .map(
                      (p) => Padding(
                        padding: EdgeInsets.only(bottom: 2.h),
                        child: Text(
                          p,
                          style: TextStyle(
                            fontSize: 14.5.sp,
                            fontWeight: FontWeight.w500,
                            color: NexusPalette.ink,
                            height: 1.85,
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String text) => Container(
    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.6.h),
    decoration: BoxDecoration(
      color: NexusPalette.fill,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11.5.sp,
        fontWeight: FontWeight.w800,
        color: NexusPalette.ink,
      ),
    ),
  );

  Widget _metaRow(
    BuildContext context,
    ResourceItem item,
    bool liked,
    VoidCallback onLike,
  ) {
    // Locale-aware, and the app already calls initializeDateFormatting.
    final date = DateFormat.yMMMd(
      Localizations.localeOf(context).languageCode,
    ).format(item.createdAt);

    return Row(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onLike,
          child: Row(
            children: [
              Icon(
                liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                size: 15.sp,
                color: liked ? NexusPalette.bad : NexusPalette.muted,
              ),
              SizedBox(width: 1.4.w),
              Text(
                '${item.likesCount}',
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w800,
                  color: liked ? NexusPalette.bad : NexusPalette.muted,
                ),
              ),
            ],
          ),
        ),
        if (item.readMinutes > 0) ...[
          SizedBox(width: 4.w),
          Icon(Icons.schedule_rounded, size: 14.sp, color: NexusPalette.muted),
          SizedBox(width: 1.4.w),
          Text(
            L.t('${item.readMinutes} min read', 'قراءة ${item.readMinutes} د'),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: NexusPalette.muted,
            ),
          ),
        ],
        const Spacer(),
        Flexible(
          child: Text(
            date,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w600,
              color: NexusPalette.muted,
            ),
          ),
        ),
      ],
    );
  }

  Widget _author(ResourceItem item) {
    // No "Follow +" button, unlike the reference: following needs a
    // relationship collection, a counter, and a notion of what a follow DOES.
    // A button that changes a label and nothing else is worse than no button.
    return Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Row(
        children: [
          Container(
            width: 12.w,
            height: 12.w,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            clipBehavior: Clip.antiAlias,
            alignment: Alignment.center,
            child: item.authorPhotoUrl.isEmpty
                ? Icon(
                    Icons.person_rounded,
                    size: 20.sp,
                    color: kBrandOrange,
                  )
                : Image(
                    image: netImage(item.authorPhotoUrl, cacheWidth: 200),
                    fit: BoxFit.cover,
                    width: 12.w,
                    height: 12.w,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.person_rounded,
                      size: 20.sp,
                      color: kBrandOrange,
                    ),
                  ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.authorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w900,
                    color: NexusPalette.ink,
                  ),
                ),
                if (item.authorTitle.isNotEmpty) ...[
                  SizedBox(height: 0.2.h),
                  Text(
                    item.authorTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: NexusPalette.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    this.onImage = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool onImage;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: onImage
              ? Colors.black.withValues(alpha: 0.35)
              : NexusPalette.fill,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          size: 17.sp,
          color: onImage ? Colors.white : NexusPalette.ink,
        ),
      ),
    );
  }
}
