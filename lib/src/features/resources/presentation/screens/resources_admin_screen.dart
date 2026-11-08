import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../data/resources_repository.dart';
import '../../domain/models/resource_model.dart';
import 'resource_editor_screen.dart';
import 'resources_tab.dart' show ResourceCover;

/// Manage the global Resources library. Super admin only.
///
/// Lists EVERYTHING including drafts — that's the whole point of a management
/// view, and it reads [allResourcesAdminProvider] rather than the player-facing
/// [resourcesProvider] so a draft can never leak the other way.
class ResourcesAdminScreen extends ConsumerWidget {
  const ResourcesAdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(allResourcesAdminProvider);

    return Scaffold(
      backgroundColor: Colors.white,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kBrandOrange,
        elevation: 0,
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const ResourceEditorScreen()),
        ),
        icon: const AppGlyph(PhosphorIconsDuotone.plus, color: Colors.white),
        label: Text(
          L.t('New', 'جديدة'),
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w900,
            color: Colors.white,
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 1.5.h),
              child: Row(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 11.w,
                      height: 11.w,
                      decoration: const BoxDecoration(
                        color: NexusPalette.fill,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: AppGlyph(
                        PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                        size: 15.sp,
                        color: NexusPalette.ink,
                      ),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Text(
                      L.t('Manage library', 'إدارة المكتبة'),
                      style: TextStyle(
                        fontSize: 19.sp,
                        fontWeight: FontWeight.w900,
                        color: NexusPalette.ink,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: async.when(
                loading: () => const SkeletonListPage(count: 5),
                error: (e, _) => Center(
                  child: Padding(
                    padding: EdgeInsets.all(9.w),
                    child: Text(
                      '$e',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: NexusPalette.muted,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
                data: (items) {
                  if (items.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: EdgeInsets.all(9.w),
                        child: Text(
                          L.t(
                            'Nothing here yet — tap New to write the first one.',
                            'لا شيء بعد — اضغط «جديدة» لكتابة أوّل مادة.',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w600,
                            color: NexusPalette.muted,
                            height: 1.6,
                          ),
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: EdgeInsets.fromLTRB(5.w, 0, 5.w, 14.h),
                    itemCount: items.length,
                    itemBuilder: (_, i) => _row(context, ref, items[i]),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, ResourceItem item) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ResourceEditorScreen(existing: item),
        ),
      ),
      child: Container(
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.all(3.w),
        decoration: BoxDecoration(
          color: NexusPalette.fill,
          borderRadius: BorderRadius.circular(5.w),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 18.w,
              child: ResourceCover(
                item: item,
                height: 9.h,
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
                      color: NexusPalette.ink,
                      height: 1.3,
                    ),
                  ),
                  SizedBox(height: 0.6.h),
                  Row(
                    children: [
                      _chip(item.type.name, NexusPalette.muted),
                      SizedBox(width: 1.5.w),
                      if (item.isFeatured) ...[
                        _chip(L.t('Featured', 'مميّزة'), kBrandOrange),
                        SizedBox(width: 1.5.w),
                      ],
                      if (!item.isPublished)
                        _chip(L.t('Draft', 'مسوّدة'), NexusPalette.bad),
                    ],
                  ),
                ],
              ),
            ),
            // Delete is a menu item, not a swipe: a swipe on a list where the
            // row itself opens an editor is too easy to trigger by accident.
            PopupMenuButton<String>(
              icon: AppGlyph(
                PhosphorIconsDuotone.dotsThree,
                color: NexusPalette.muted,
                size: 18.sp,
              ),
              onSelected: (v) async {
                if (v != 'delete') return;
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5.w),
                    ),
                    title: Text(
                      L.t('Delete this resource?', 'حذف هذه المادة؟'),
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    content: Text(
                      L.t(
                        'This cannot be undone.',
                        'لا يمكن التراجع عن هذا.',
                      ),
                      style: TextStyle(fontSize: 13.sp),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(L.t('Cancel', 'إلغاء')),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(
                          L.t('Delete', 'حذف'),
                          style: const TextStyle(color: NexusPalette.bad),
                        ),
                      ),
                    ],
                  ),
                );
                if (ok ?? false) {
                  await ref
                      .read(resourcesRepositoryProvider)
                      .delete(item.id);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    L.t('Delete', 'حذف'),
                    style: const TextStyle(color: NexusPalette.bad),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String text, Color color) => Container(
    padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.3.h),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 10.sp,
        fontWeight: FontWeight.w900,
        color: color,
      ),
    ),
  );
}
