import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../data/resources_repository.dart';
import '../../domain/models/resource_model.dart';
import 'resource_detail_screen.dart';

/// The Resources half of the community screen.
///
/// A body, not a Scaffold: it is swapped in beside the existing feed inside
/// CommunityScreen, so it must not bring its own app bar or background.
class ResourcesTab extends ConsumerWidget {
  const ResourcesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(resourcesProvider);

    return async.when(
      loading: () => const SkeletonListPage(count: 4),
      // Shows the reason. A silent empty list here would be indistinguishable
      // from "nothing published yet", and the two need different fixes.
      error: (e, _) => _Message(
        icon: PhosphorIconsDuotone.cloudSlash,
        title: L.t("Couldn't load resources", 'تعذّر تحميل المواد'),
        body: '$e',
      ),
      data: (all) {
        if (all.isEmpty) {
          return _Message(
            icon: PhosphorIconsDuotone.bookOpen,
            title: L.t('Nothing published yet', 'لا توجد مواد منشورة بعد'),
            body: L.t(
              'Articles and workshops will appear here.',
              'ستظهر هنا المقالات والورش.',
            ),
          );
        }

        final featured = ref.watch(featuredResourceProvider);
        final filter = ref.watch(resourceFilterProvider);
        final list = ref.watch(filteredResourcesProvider);

        // The featured item already has the whole width at the top, so it is
        // dropped from the list below rather than shown twice.
        final rest = list.where((r) => r.id != featured?.id).toList();
        final articles =
            rest.where((r) => r.type == ResourceType.article).toList();
        final others =
            rest.where((r) => r.type != ResourceType.article).toList();

        return ListView(
          padding: EdgeInsets.only(top: 1.h, bottom: 14.h),
          children: [
            _sectionHead(L.t('Browse by', 'تصفّح حسب')),
            SizedBox(height: 1.2.h),
            _categoryStrip(ref, filter),

            if (featured != null) ...[
              SizedBox(height: 3.h),
              _sectionHead(L.t('Featured', 'المميّزة')),
              SizedBox(height: 1.2.h),
              _FeaturedCard(item: featured),
            ],

            if (articles.isNotEmpty) ...[
              SizedBox(height: 3.h),
              _sectionHead(L.t('Articles', 'مقالات')),
              SizedBox(height: 1.2.h),
              // Horizontal, like the reference. A fixed height is required:
              // a ListView inside a ListView has no height of its own.
              SizedBox(
                height: 30.h,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: 5.w),
                  itemCount: articles.length,
                  separatorBuilder: (_, _) => SizedBox(width: 3.w),
                  itemBuilder: (_, i) => _ArticleCard(item: articles[i]),
                ),
              ),
            ],

            if (others.isNotEmpty) ...[
              SizedBox(height: 3.h),
              _sectionHead(L.t('Workshops & more', 'ورش وأكثر')),
              SizedBox(height: 1.2.h),
              ...others.map((r) => _RowCard(item: r)),
            ],

            if (rest.isEmpty && featured == null)
              Padding(
                padding: EdgeInsets.only(top: 6.h),
                child: _Message(
                  icon: PhosphorIconsDuotone.funnelSimple,
                  title: L.t('Nothing in this category', 'لا شيء في هذا القسم'),
                  body: L.t('Try another one.', 'جرّب قسماً آخر.'),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _sectionHead(String text) => Padding(
    padding: EdgeInsetsDirectional.only(start: 5.w, end: 5.w),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 19.sp,
        fontWeight: FontWeight.w900,
        color: Hp.ink,
        letterSpacing: -0.5,
      ),
    ),
  );

  Widget _categoryStrip(WidgetRef ref, ResourceType? active) {
    return SizedBox(
      height: 5.h,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 5.w),
        itemCount: ResourceType.values.length,
        separatorBuilder: (_, _) => SizedBox(width: 2.w),
        itemBuilder: (context, i) {
          final type = ResourceType.values[i];
          final on = active == type;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () =>
                ref.read(resourceFilterProvider.notifier).toggle(type),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.symmetric(horizontal: 4.w),
              decoration: BoxDecoration(
                // Navy for the chosen category, like the feed filters.
                color: on ? Hp.ink : Colors.white,
                border: Border.all(color: on ? Hp.ink : Hp.line),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                children: [
                  AppGlyph(
                    _iconFor(type),
                    size: 15.sp,
                    color: on ? Colors.white : Hp.inkSoft,
                  ),
                  SizedBox(width: 1.6.w),
                  Text(
                    _labelFor(type, context),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: on ? Colors.white : Hp.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

DuoIcon _iconFor(ResourceType t) => switch (t) {
  ResourceType.article => PhosphorIconsDuotone.article,
  ResourceType.workshop => PhosphorIconsDuotone.usersThree,
  ResourceType.tip => PhosphorIconsDuotone.lightbulb,
  ResourceType.video => PhosphorIconsDuotone.playCircle,
  ResourceType.course => PhosphorIconsDuotone.graduationCap,
};

String _labelFor(ResourceType t, BuildContext context) => switch (t) {
  ResourceType.article => L.t('Articles', 'مقالات'),
  ResourceType.workshop => L.t('Workshops', 'ورش'),
  ResourceType.tip => L.t('Tips', 'نصائح'),
  ResourceType.video => L.t('Video', 'فيديو'),
  ResourceType.course => L.t('Courses', 'دورات'),
};

void _open(BuildContext context, ResourceItem item) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => ResourceDetailScreen(id: item.id)),
  );
}

/// Cover image with a graceful degradation to a tinted panel.
///
/// coverUrl is entered by hand when publishing, so a typo or a deleted file is
/// a normal state, not an exception. A bare Image.network would leave a grey
/// box with a broken-image glyph.
class ResourceCover extends StatelessWidget {
  const ResourceCover({
    super.key,
    required this.item,
    required this.height,
    this.radius,
  });

  final ResourceItem item;
  final double height;
  final BorderRadius? radius;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      height: height,
      width: double.infinity,
      color: Hp.orange.withValues(alpha: 0.10),
      alignment: Alignment.center,
      child: AppGlyph(
        _iconFor(item.type),
        size: 26.sp,
        color: Hp.orange.withValues(alpha: 0.55),
      ),
    );

    return ClipRRect(
      borderRadius: radius ?? BorderRadius.zero,
      child: item.coverUrl.isEmpty
          ? fallback
          : Image(
              // Caps decoded pixels. Without it a 4000px photo is decoded at
              // full size into memory for a 200px slot, several times over in
              // a scrolling list.
              image: netImage(item.coverUrl,
                  cacheHeight: (height * 3).round()),
              height: height,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : fallback,
            ),
    );
  }
}

class _FeaturedCard extends StatelessWidget {
  const _FeaturedCard({required this.item});
  final ResourceItem item;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _open(context, item),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 5.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5.w),
          boxShadow: Hp.cardShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                ResourceCover(item: item, height: 22.h),
                if (item.tags.isNotEmpty)
                  PositionedDirectional(
                    top: 3.w,
                    start: 3.w,
                    child: Row(
                      children: item.tags
                          .take(2)
                          .map((t) => Padding(
                                padding: EdgeInsetsDirectional.only(end: 1.5.w),
                                child: _Tag(t),
                              ))
                          .toList(),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: EdgeInsets.all(4.w),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                        letterSpacing: -0.4,
                        height: 1.3,
                      ),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: const BoxDecoration(
                      color: Hp.orange,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(
                      // Mirrors itself under an RTL Directionality.
                      PhosphorIconsDuotone.arrowRight, matchTextDirection: true,
                      // White on indigo (6.3:1).
                      color: Hp.onOrange,
                      size: 16.sp,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArticleCard extends StatelessWidget {
  const _ArticleCard({required this.item});
  final ResourceItem item;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _open(context, item),
      child: SizedBox(
        width: 62.w,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(5.w),
            boxShadow: Hp.cardShadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ResourceCover(item: item, height: 13.h),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.all(3.5.w),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item.tags.isNotEmpty) ...[
                        _Tag(item.tags.first, onFill: true),
                        SizedBox(height: 1.h),
                      ],
                      Expanded(
                        child: Text(
                          item.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w900,
                            color: Hp.ink,
                            height: 1.35,
                          ),
                        ),
                      ),
                      SizedBox(height: 0.8.h),
                      _MetaRow(item: item),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RowCard extends StatelessWidget {
  const _RowCard({required this.item});
  final ResourceItem item;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _open(context, item),
      child: Container(
        margin: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.2.h),
        padding: EdgeInsets.all(3.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5.w),
          boxShadow: Hp.cardShadow,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20.w,
              child: ResourceCover(
                item: item,
                height: 10.h,
                radius: BorderRadius.circular(3.5.w),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                      height: 1.3,
                    ),
                  ),
                  SizedBox(height: 0.4.h),
                  if (item.authorName.isNotEmpty)
                    Text(
                      item.authorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.muted,
                      ),
                    ),
                  SizedBox(height: 0.8.h),
                  _MetaRow(item: item),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Read time and likes.
///
/// The reference shows a star rating and a view count beside these. Neither
/// exists in the data, so neither is drawn — see the note on ResourceItem.
class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.item});
  final ResourceItem item;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (item.readMinutes > 0) ...[
          AppGlyph(PhosphorIconsDuotone.clock, size: 12.sp, color: Hp.muted),
          SizedBox(width: 1.2.w),
          Text(
            L.t('${item.readMinutes} min', '${item.readMinutes} د'),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: Hp.muted,
            ),
          ),
          SizedBox(width: 3.w),
        ],
        AppGlyph(PhosphorIconsDuotone.heart, size: 12.sp, color: Hp.danger),
        SizedBox(width: 1.2.w),
        Text(
          '${item.likesCount}',
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w700,
            color: Hp.muted,
          ),
        ),
      ],
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.onFill = false});
  final String text;

  /// true when the chip sits on the card fill rather than on an image.
  final bool onFill;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.4.h),
      decoration: BoxDecoration(
        color: onFill
            ? Hp.fill
            : Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5.sp,
          fontWeight: FontWeight.w800,
          color: onFill ? Hp.ink : Colors.white,
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.body});
  final DuoIcon icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(9.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 20.w,
              height: 20.w,
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(6.w),
              ),
              alignment: Alignment.center,
              child: AppGlyph(icon, size: 28.sp, color: Hp.faint),
            ),
            SizedBox(height: 2.5.h),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
                letterSpacing: -0.4,
              ),
            ),
            SizedBox(height: 1.h),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
                color: Hp.muted,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
