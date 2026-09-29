import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/pinned_header.dart';
import '../../../gym/models/exercise_model.dart';
import '../../../gym/presentation/screens/exercises_screen.dart'
    show localizeMuscleGroup;
import '../../providers/my_plan_provider.dart';

/// The player's saved exercises, grouped by muscle.
///
/// Restyled only: the same provider, the same grouping, the same tap to open
/// an exercise and the same heart to remove one.
class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(myPlanProvider);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The navy header runs under the status bar: light icons.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Ax.ground,
        // The header is pinned; the list scrolls beneath it, under its
        // rounded corners.
        body: PinnedHeader(
          overlap: 7.w,
          header: _header(context, saved.length),
          body: _buildFavoritesTab(context, ref, saved),
        ),
      ),
    );
  }

  /// Navy panel under the status bar, like the other player screens.
  Widget _header(BuildContext context, int count) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Ax.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(7.w)),
        boxShadow: Ax.heroShadow,
      ),
      padding: EdgeInsets.fromLTRB(
        4.8.w,
        MediaQuery.paddingOf(context).top + 1.5.h,
        4.8.w,
        2.8.h,
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => context.pop(),
            child: Container(
              width: 11.w,
              height: 11.w,
              decoration: const BoxDecoration(
                color: Ax.heroRaised,
                shape: BoxShape.circle,
              ),
              // arrow_back_rounded mirrors under RTL; the old
              // arrow_back_ios_new pointed forward in Arabic.
              child: Icon(
                Icons.arrow_back_rounded,
                size: 16.sp,
                color: Colors.white,
              ),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'favorites'.tr(context),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 19.sp,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  count == 0
                      ? L.t('Exercises you save live here',
                          'التمارين اللي بتحفظها بتكون هون')
                      : L.t('$count saved exercises', '$count تمرين محفوظ'),
                  style: TextStyle(
                    color: Ax.onHeroMuted,
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 11.w,
            height: 11.w,
            decoration: BoxDecoration(
              color: Ax.orange,
              borderRadius: BorderRadius.circular(3.5.w),
            ),
            child: Icon(
              Icons.favorite_rounded,
              size: 17.sp,
              color: Ax.onOrange,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFavoritesTab(
    BuildContext context,
    WidgetRef ref,
    List<ExerciseModel> savedExercises,
  ) {
    final locale = Localizations.localeOf(context).languageCode;

    if (savedExercises.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 10.w),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 22.w,
                height: 22.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: Ax.cardShadow,
                ),
                child: Icon(
                  Icons.favorite_border_rounded,
                  size: 30.sp,
                  color: Ax.orangeText,
                ),
              ),
              SizedBox(height: 2.4.h),
              Text(
                'no_favorites_yet'.tr(context),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.ink,
                ),
              ),
              SizedBox(height: 1.h),
              // Inline, not the translation key: its Arabic entry held the
              // English sentence with a literal "\n" in it.
              Text(
                L.t(
                  'Tap the heart on any exercise to keep it here.',
                  'اضغط على القلب بأي تمرين عشان تحفظه هون.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w500,
                  color: Ax.muted,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Group exercises by Muscle Group
    final grouped = <String, List<ExerciseModel>>{};
    for (var ex in savedExercises) {
      grouped.putIfAbsent(ex.targetMuscleGroup, () => []).add(ex);
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(4.8.w, 7.w + 2.4.h, 4.8.w, 4.h),
      itemCount: grouped.keys.length,
      itemBuilder: (context, index) {
        final muscleGroup = grouped.keys.elementAt(index);
        final exercises = grouped[muscleGroup]!;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: 1.4.h, top: index == 0 ? 0 : 2.6.h),
              child: Row(
                children: [
                  Container(
                    width: 9.w,
                    height: 9.w,
                    decoration: BoxDecoration(
                      color: Ax.blueBg,
                      borderRadius: BorderRadius.circular(2.8.w),
                    ),
                    child: Icon(
                      Icons.accessibility_new_rounded,
                      color: Ax.blueText,
                      size: 16.sp,
                    ),
                  ),
                  SizedBox(width: 2.8.w),
                  Expanded(
                    child: Text(
                      // The library stores English muscle names.
                      localizeMuscleGroup(muscleGroup, locale),
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w900,
                        color: Ax.ink,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  Container(
                    height: 6.w,
                    constraints: BoxConstraints(minWidth: 6.w),
                    padding: EdgeInsets.symmetric(horizontal: 2.w),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: Ax.cardShadow,
                    ),
                    child: Text(
                      '${exercises.length}',
                      strutStyle: StrutStyle(
                        fontSize: 12.5.sp,
                        height: 1,
                        forceStrutHeight: true,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w900,
                        color: Ax.ink,
                        height: 1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ...exercises.map((ex) => _buildExerciseTile(context, ref, ex, locale)),
          ],
        );
      },
    );
  }

  Widget _buildExerciseTile(
    BuildContext context,
    WidgetRef ref,
    ExerciseModel exercise,
    String locale,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        context.push('/exercise_details', extra: exercise);
      },
      child: Container(
        margin: EdgeInsets.only(bottom: 1.4.h),
        padding: EdgeInsets.all(3.4.w),
        decoration: Ax.card,
        child: Row(
          children: [
            Container(
              width: 13.w,
              height: 13.w,
              decoration: BoxDecoration(
                color: Ax.orangeBg,
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: Icon(
                Icons.fitness_center_rounded,
                color: Ax.orangeText,
                size: 19.sp,
              ),
            ),
            SizedBox(width: 3.4.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    exercise.localizedName(locale),
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.ink,
                      letterSpacing: -0.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: 0.4.h),
                  Text(
                    exercise.localizedEquipmentRequired(locale),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Ax.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 2.w),
            // Remove from favourites — same toggle as before.
            GestureDetector(
              onTap: () {
                ref.read(myPlanProvider.notifier).toggleFavorite(exercise);
              },
              child: Container(
                width: 10.w,
                height: 10.w,
                decoration: const BoxDecoration(
                  color: Ax.dangerBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.favorite_rounded,
                  color: Ax.danger,
                  size: 17.sp,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
