import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../gym/data/exercises_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../providers/exercise_media_provider.dart';
import '../../providers/exercise_meta_provider.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/gym_training_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../services/exercise_alternatives.dart';
import 'exercise_video_sheet.dart';
import '../../../../core/utils/debounce.dart';

/// "Swap this exercise" — picked from inside a running session.
///
/// Opens on alternatives for the same muscle, the same movement first (a
/// press for a press, a row for a row), then anything else for that muscle.
/// Typing searches the whole library with the same search the coach uses.
///
/// Returns the chosen library exercise, or null.
class ExerciseSwapSheet extends ConsumerStatefulWidget {
  const ExerciseSwapSheet({
    super.key,
    required this.currentName,
    this.reason = NotForMe.today,
  });

  /// The library name of the exercise being replaced.
  final String currentName;

  /// Why — «ما بناسبني»: decides which alternatives come first (an easier
  /// one for "too hard", a different movement for "it hurts").
  final NotForMe reason;

  static Future<ExerciseModel?> show(
    BuildContext context,
    String currentName, {
    NotForMe reason = NotForMe.today,
  }) {
    return showModalBottomSheet<ExerciseModel>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) =>
          ExerciseSwapSheet(currentName: currentName, reason: reason),
    );
  }

  @override
  ConsumerState<ExerciseSwapSheet> createState() => _ExerciseSwapSheetState();
}

class _ExerciseSwapSheetState extends ConsumerState<ExerciseSwapSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(allExercisesProvider).asData?.value;
    final current = ref.watch(exerciseByNameProvider(widget.currentName));
    final lang = Localizations.localeOf(context).languageCode;

    final all = [
      if (groups != null)
        for (final g in groups) ...g.exercises,
    ];
    final searching = _query.trim().isNotEmpty;
    final gymPicks = current == null
        ? const <String>[]
        : (ref.watch(gymAlternativesProvider).asData?.value ??
                const <String, List<String>>{})[current.name.toLowerCase()] ??
            const <String>[];
    final libraryPicks = current == null
        ? const <String>[]
        : ref.watch(reviewedExerciseMetaProvider).value?[current.name]
                ?.alternatives ??
            const <String>[];
    final gymSet = {for (final n in gymPicks) n.toLowerCase()};
    final librarySet = {for (final n in libraryPicks) n.toLowerCase()};
    final List<ExerciseModel> list;
    if (searching) {
      final scored = <(int, ExerciseModel)>[
        for (final e in all)
          if (e.name != current?.name)
            if (e.searchScore(_query) case final s when s > 0) (s, e),
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      list = [for (final r in scored.take(40)) r.$2];
    } else {
      // What the plan keeps away (an injury, a sore area) stays away in a
      // swap too — see alternativesFor.
      final profile = ref.watch(trainingProfileProvider);
      list = current == null
          ? const []
          : alternativesFor(
              all,
              current,
              reason: widget.reason,
              excluded: ref.watch(exercisePrefsProvider).asData?.value
                      .excludedNames ??
                  const <String>{},
              avoidPatterns: profile.avoidPatterns,
              avoidTokens: profile.avoidTokens,
              // The gym's coach first, then the reviewed library facts.
              picks: [...gymPicks, ...libraryPicks],
              // Only what can be done here: the gym's equipment, the home kit.
              fits: profile.fitsPlace,
            );
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => Padding(
        padding: EdgeInsets.fromLTRB(4.w, 1.2.h, 4.w, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 0.6.h,
                decoration: BoxDecoration(
                  color: Hp.line,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            SizedBox(height: 1.6.h),
            Text(
              L.t('Swap exercise', 'بدّل التمرين'),
              style: TextStyle(
                fontSize: 18.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 0.3.h),
            Text(
              current?.localizedName(lang) ?? cleanExerciseName(widget.currentName),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.sp, color: Hp.muted),
            ),
            SizedBox(height: 1.4.h),
            TextField(
              onChanged: (v) => debounceSetState(this, () => setState(() => _query = v)),
              style: TextStyle(fontSize: 14.sp, color: Hp.ink),
              decoration: InputDecoration(
                hintText: L.t('Search any exercise…', 'دوّر على أي تمرين…'),
                hintStyle: TextStyle(fontSize: 13.sp, color: Hp.faint),
                prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted),
                filled: true,
                fillColor: Hp.fill,
                contentPadding: EdgeInsets.symmetric(vertical: 1.2.h),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.w),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 1.2.h),
            Text(
              searching
                  ? (list.isEmpty
                      ? L.t('Nothing found — try another word',
                          'ما لقينا شي — جرّب كلمة ثانية')
                      : L.t('Results', 'النتائج'))
                  : switch (widget.reason) {
                      NotForMe.hard => L.t('Same muscle — easier first',
                          'لنفس العضلة — الأسهل أول'),
                      NotForMe.pain => L.t(
                          'Same muscle — a different movement, steadier first',
                          'لنفس العضلة — حركة ثانية، والأثبت أول'),
                      _ => L.t('Same muscle — same movement first',
                          'لنفس العضلة — الحركة الأقرب أول'),
                    },
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w800,
                color: Hp.muted,
              ),
            ),
            SizedBox(height: 0.6.h),
            Expanded(
              child: groups == null
                  ? const Center(
                      child: CircularProgressIndicator(color: Hp.orange),
                    )
                  : ListView.separated(
                      controller: scroll,
                      padding: EdgeInsets.only(bottom: 4.h),
                      itemCount: list.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, color: Hp.line),
                      itemBuilder: (c, i) {
                        final e = list[i];
                        return InkWell(
                          onTap: () => Navigator.pop(context, e),
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 1.3.h),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        e.localizedName(lang),
                                        style: TextStyle(
                                          fontSize: 14.5.sp,
                                          fontWeight: FontWeight.w800,
                                          color: Hp.ink,
                                        ),
                                      ),
                                      if (!searching &&
                                          (gymSet.contains(e.name.toLowerCase()) ||
                                              librarySet
                                                  .contains(e.name.toLowerCase())))
                                        Padding(
                                          padding: EdgeInsets.only(top: 0.3.h),
                                          child: Text(
                                            gymSet.contains(e.name.toLowerCase())
                                                ? L.t("Your gym coach's pick",
                                                    'بديل مدرب النادي')
                                                : L.t('Coach-reviewed alternative',
                                                    'بديل معتمد من المدربين'),
                                            style: TextStyle(
                                              fontSize: 11.5.sp,
                                              fontWeight: FontWeight.w800,
                                              color: Hp.orangeText,
                                            ),
                                          ),
                                        ),
                                      SizedBox(height: 0.2.h),
                                      Text(
                                        '${e.localizedTargetMuscleGroup(lang)} · ${e.localizedEquipmentRequired(lang)}',
                                        style: TextStyle(
                                          fontSize: 12.sp,
                                          color: Hp.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: L.t('Watch', 'شوف التمرين'),
                                  icon: AppGlyph(
                                    PhosphorIconsDuotone.playCircle,
                                    size: 22.sp,
                                    color: Hp.muted,
                                  ),
                                  onPressed: () =>
                                      ExerciseVideoSheet.show(context, e.name),
                                ),
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 3.w,
                                    vertical: 0.7.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Hp.orange,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    L.t('Use', 'اختار'),
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w900,
                                      color: Hp.onOrange,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
