import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../library_submissions/data/library_submissions_repository.dart';
import '../../../library_submissions/presentation/suggest_exercise_screen.dart';
import '../../../smart_workout/providers/exercise_media_provider.dart';
import '../../controllers/exercises_screen_provider.dart';
import '../../data/exercises_repository.dart';
import '../../models/exercise_model.dart';

/// A muscle-group name from the exercise library, in the reader's language.
///
/// The library stores English names; shared so every screen that lists
/// exercises by muscle (the library, favourites) says them the same way.
String localizeMuscleGroup(String raw, String locale) {
  if (!locale.toLowerCase().startsWith('ar')) return raw;
  const ar = {
    'chest': 'صدر',
    'back': 'ظهر',
    'lats': 'ظهر عريض',
    'lower back': 'أسفل الظهر',
    'shoulders': 'أكتاف',
    'legs': 'أرجل',
    'quads': 'أمامية الفخذ',
    'quadriceps': 'أمامية الفخذ',
    'hamstrings': 'خلفية الفخذ',
    'glutes': 'أرداف',
    'calves': 'سمانة',
    'arms': 'ذراعين',
    'biceps': 'بايسبس',
    'triceps': 'ترايسبس',
    'forearms': 'ساعد',
    'abs': 'بطن',
    'abdominals': 'بطن',
    'core': 'بطن',
    'obliques': 'جوانب البطن',
    'traps': 'ترابيس',
    'neck': 'رقبة',
    'hips': 'ورك',
    'adductors': 'مقرّبات الفخذ',
    'abductors': 'مبعّدات الفخذ',
    'full body': 'جسم كامل',
    'cardio': 'كارديو',
  };
  return ar[raw.trim().toLowerCase()] ?? raw;
}

class ExercisesScreen extends ConsumerStatefulWidget {
  /// When true, tapping an exercise returns it via `Navigator.pop` instead of
  /// opening the read-only details screen — used by the "Build My Own"
  /// workout builder so a player can search and add any exercise.
  final bool selectionMode;

  /// Pre-selects this muscle-group category filter when the screen opens
  /// (still changeable afterwards via the category chips or search).
  final String? initialMuscleGroup;

  const ExercisesScreen({
    super.key,
    this.selectionMode = false,
    this.initialMuscleGroup,
  });

  @override
  ConsumerState<ExercisesScreen> createState() => _ExercisesScreenState();
}

class _ExercisesScreenState extends ConsumerState<ExercisesScreen> {
  // ── Type scale ────────────────────────────────────────────────────────────
  // Written out rather than sprinkled inline, so the relationships between
  // sizes are visible in one place instead of having to be reverse-engineered
  // from thirty call sites.
  static const double _kTitle = 23.0; // "Exercises"
  static const double _kField = 14.0; // search input + hint
  static const double _kSectionTitle = 15.0; // "87 results"
  static const double _kCardTitle = 16.5; // exercise name
  static const double _kMeta = 11.5; // level / type rows
  static const double _kChip = 12.0; // muscle-group tag on the card (was 10.5)
  static const double _kFilterChip = 12.5; // category strip

  /// One notch darker than the panel it sits on, so the field reads as a well
  /// cut into the header rather than a box floating on it.
  static const _kFieldFill = Hp.heroRaised;
  static const _kPanelButton = Hp.heroRaised;

  @override
  void initState() {
    super.initState();
    if (widget.initialMuscleGroup != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(selectedCategoryProvider.notifier).state =
            widget.initialMuscleGroup!;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredExercisesAsync = ref.watch(filteredExercisesProvider);
    final locale = Localizations.localeOf(context).languageCode;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The header is near-black and runs behind the status bar, so the clock
      // and battery have to be light or they vanish into it.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: Column(
          children: [
            _header(context),
            SizedBox(height: 2.2.h),
            _resultsBar(context, filteredExercisesAsync),
            SizedBox(height: 1.6.h),
            _categoryStrip(context, locale),
            SizedBox(height: 1.8.h),
            Expanded(child: _resultsList(context, filteredExercisesAsync, locale)),
          ],
        ),
      ),
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────

  Widget _header(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;

    return Container(
      width: double.infinity,
      padding: EdgeInsetsDirectional.only(
        top: topInset + 1.2.h,
        start: 5.5.w,
        end: 5.5.w,
        bottom: 3.h,
      ),
      // Navy, the player's hero colour — every other player tab now opens
      // on the same panel.
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(8.w)),
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Only offered when there is somewhere to go back to. In selection
          // mode this screen is pushed; as a tab destination it is not, and a
          // back arrow that pops nothing is worse than no arrow.
          if (Navigator.of(context).canPop()) ...[
            _circleButton(
              icon: PhosphorIconsDuotone.arrowLeft,
              onTap: () => Navigator.of(context).maybePop(),
            ),
            SizedBox(height: 2.h),
          ],
          Text(
            'exercises'.tr(context),
            style: TextStyle(
              fontSize: _kTitle.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.5,
              height: 1.2,
            ),
            strutStyle: StrutStyle(
              fontSize: _kTitle.sp,
              height: 1.2,
              forceStrutHeight: true,
            ),
          ),
          SizedBox(height: 1.8.h),
          Row(
            children: [
              Expanded(child: _searchField(context)),
              SizedBox(width: 2.5.w),
              // Suggest an exercise the library lacks — reviewed by the super
              // admin before anyone else sees it.
              _circleButton(
                icon: PhosphorIconsDuotone.plus,
                onTap: () => _openSuggest(context),
                size: 12.w,
              ),
              SizedBox(width: 2.5.w),
              _circleButton(
                icon: PhosphorIconsDuotone.slidersHorizontal,
                onTap: () => _showFilterBottomSheet(context, ref),
                size: 12.w,
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _openSuggest(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SuggestExerciseScreen(
          initialName: ref.read(searchQueryProvider).trim(),
        ),
      ),
    );
  }

  Widget _circleButton({
    required DuoIcon icon,
    required VoidCallback onTap,
    double? size,
  }) {
    final side = size ?? 10.w;
    return Pressable(
      onTap: onTap,
      child: Container(
        width: side,
        height: side,
        decoration: const BoxDecoration(
          color: _kPanelButton,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, color: Colors.white, size: 18.sp),
      ),
    );
  }

  Widget _searchField(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _kFieldFill,
        borderRadius: BorderRadius.circular(4.w),
        // A quiet edge at rest. The permanent orange outline read as a field
        // that was already focused.
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: TextField(
        onChanged: (value) =>
            ref.read(searchQueryProvider.notifier).state = value,
        cursorColor: Hp.orange,
        style: TextStyle(
          fontSize: _kField.sp,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
        decoration: InputDecoration(
          hintText: 'search_exercises'.tr(context),
          hintStyle: TextStyle(
            color: Hp.onHeroMuted,
            fontSize: _kField.sp,
            fontWeight: FontWeight.w500,
          ),
          // AppTheme's global inputDecorationTheme sets filled:true with a
          // WHITE fillColor, which would paint a white slab over the dark
          // field. Turned off here so the Container's own colour shows.
          filled: false,
          suffixIcon: AppGlyph(
            PhosphorIconsDuotone.magnifyingGlass,
            color: Colors.white,
            size: 19.sp,
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsetsDirectional.only(
            start: 4.w,
            top: 1.6.h,
            bottom: 1.6.h,
          ),
        ),
      ),
    );
  }

  // ── Results count + sort ──────────────────────────────────────────────────

  Widget _resultsBar(
    BuildContext context,
    AsyncValue<List<ExerciseModel>> async,
  ) {
    final count = async.asData?.value.length;
    final sort = ref.watch(exerciseSortProvider);

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 5.5.w),
      child: Row(
        children: [
          Expanded(
            child: Text(
              // Nothing is claimed while the library is still parsing — an
              // empty string, not a "0 results" that is about to be wrong.
              count == null
                  ? ''
                  : count == 1
                  ? 'exercise_result_found'.tr(context)
                  : '$count ${'exercises_results_found'.tr(context)}',
              style: TextStyle(
                fontSize: _kSectionTitle.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
                letterSpacing: -0.2,
              ),
            ),
          ),
          _sortButton(context, sort),
        ],
      ),
    );
  }

  Widget _sortButton(BuildContext context, ExerciseSort sort) {
    return PopupMenuButton<ExerciseSort>(
      onSelected: (value) =>
          ref.read(exerciseSortProvider.notifier).state = value,
      initialValue: sort,
      color: Colors.white,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4.w),
      ),
      position: PopupMenuPosition.under,
      // Without this the menu is as wide as its widest label allows, which
      // for "المجموعة العضلية" is most of the screen.
      constraints: BoxConstraints(minWidth: 42.w, maxWidth: 60.w),
      itemBuilder: (context) => [
        for (final option in ExerciseSort.values)
          PopupMenuItem<ExerciseSort>(
            value: option,
            height: 5.h,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _sortLabel(context, option),
                    style: TextStyle(
                      fontSize: 13.sp,
                      // The chosen row carries its weight and colour; the
                      // others stay quiet. A list where every row is bold has
                      // no selected row.
                      fontWeight: option == sort
                          ? FontWeight.w800
                          : FontWeight.w600,
                      color: option == sort
                          ? Hp.ink
                          : Hp.muted,
                    ),
                  ),
                ),
                // A tick on the chosen row only. Three radio circles made the
                // menu look like a form to fill in rather than a choice
                // already made.
                if (option == sort)
                  AppGlyph(
                    PhosphorIconsDuotone.check,
                    size: 16.sp,
                    color: Hp.orangeText,
                  ),
              ],
            ),
          ),
      ],
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.9.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: Hp.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppGlyph(
              PhosphorIconsDuotone.sortAscending,
              size: 15.sp,
              color: Hp.ink,
            ),
            SizedBox(width: 1.8.w),
            Text(
              _sortLabel(context, sort),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: Hp.ink,
              ),
            ),
            SizedBox(width: 1.w),
            AppGlyph(
              PhosphorIconsDuotone.caretDown,
              size: 16.sp,
              color: Hp.muted,
            ),
          ],
        ),
      ),
    );
  }

  String _sortLabel(BuildContext context, ExerciseSort sort) {
    switch (sort) {
      case ExerciseSort.name:
        return 'sort_name'.tr(context);
      case ExerciseSort.level:
        return 'sort_level'.tr(context);
      case ExerciseSort.muscle:
        return 'sort_muscle'.tr(context);
    }
  }

  // ── Category strip ────────────────────────────────────────────────────────

  Widget _categoryStrip(BuildContext context, String locale) {
    final allGroupsAsync = ref.watch(allExercisesProvider);
    final selectedCategory = ref.watch(selectedCategoryProvider);

    return allGroupsAsync.when(
      data: (groups) {
        final categories = ['All', ...groups.map((g) => g.muscleGroup)];
        return SizedBox(
          height: 4.4.h,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: 5.5.w),
            itemCount: categories.length,
            itemBuilder: (context, index) {
              final category = categories[index];
              final isSelected = selectedCategory == category;
              final categoryLabel = category == 'All'
                  ? 'all'.tr(context)
                  : _muscleLabel(
                      groups
                          .firstWhere((g) => g.muscleGroup == category)
                          .localizedMuscleGroup(locale),
                      locale,
                    );
              return Pressable(
                onTap: () => ref
                        .read(selectedCategoryProvider.notifier)
                        .state =
                    category,
                child: Container(
                  margin: EdgeInsetsDirectional.only(end: 2.w),
                  padding: EdgeInsets.symmetric(horizontal: 4.5.w),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected ? Hp.ink : Colors.white,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: isSelected ? Hp.ink : Hp.line,
                    ),
                  ),
                  child: Text(
                    categoryLabel,
                    style: TextStyle(
                      fontSize: _kFilterChip.sp,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? Colors.white : Hp.inkSoft,
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
      loading: () => const SizedBox(),
      error: (err, stack) => const SizedBox(),
    );
  }

  // ── List ──────────────────────────────────────────────────────────────────

  Widget _resultsList(
    BuildContext context,
    AsyncValue<List<ExerciseModel>> async,
    String locale,
  ) {
    return async.when(
      data: (exercises) {
        if (exercises.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppGlyph(
                  PhosphorIconsDuotone.magnifyingGlass,
                  size: 40.sp,
                  color: Hp.faint,
                ),
                SizedBox(height: 1.5.h),
                Text(
                  'no_exercises_found'.tr(context),
                  style: TextStyle(
                    color: Hp.muted,
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 2.h),
                TextButton.icon(
                  onPressed: () => _openSuggest(context),
                  icon: AppGlyph(PhosphorIconsDuotone.plusCircle,
                      size: 16.sp, color: Hp.orangeText),
                  label: Text(
                    L.t('Suggest this exercise', 'اقترح هالتمرين'),
                    style: TextStyle(
                      color: Hp.orangeText,
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: EdgeInsetsDirectional.only(
            start: 5.5.w,
            end: 5.5.w,
            bottom: 12.h,
          ),
          itemCount: exercises.length,
          itemBuilder: (context, index) =>
              _exerciseCard(context, exercises[index], locale),
        );
      },
      loading: () => const SkeletonListPage(count: 5),
      error: (err, stack) =>
          Center(child: Text('${'error'.tr(context)}: $err')),
    );
  }

  Widget _exerciseCard(
    BuildContext context,
    ExerciseModel exercise,
    String locale,
  ) {
    final name = exercise.localizedName(locale);
    final muscle = exercise.localizedTargetMuscleGroup(locale);
    final equipment = exercise.localizedEquipmentRequired(locale);
    final level = exercise.localizedExperienceLevel(locale);
    final type = exercise.localizedExerciseType(locale);

    // Nine images cover the whole 1,189-entry library, keyed by muscle group —
    // the same mapping the workout session header already uses, so a card and
    // the screen it opens show the same picture.
    final image = 'assets/images/muscles/${exerciseImageFor(exercise)}.webp';

    return Pressable(
      onTap: () {
        if (widget.selectionMode) {
          Navigator.of(context).pop(exercise);
        } else {
          context.push('/exercise_details', extra: exercise);
        }
      },
      child: Container(
        margin: EdgeInsets.only(bottom: 1.6.h),
        // Tall enough for the photo to be the point. Below about 18.h the
        // subject is cropped to a band and the card reads as a strip with a
        // texture on it rather than a picture.
        height: 21.h,
        decoration: BoxDecoration(
          color: Hp.ink,
          borderRadius: BorderRadius.circular(5.w),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              image,
              fit: BoxFit.cover,
              // The card spans the list width less its 5.5.w gutters. Without
              // this, a list of 1,189 exercises decodes a full-size photo for
              // every visible row.
              cacheWidth: decodePx(context, 89.w),
              // A missing muscle image must not take the whole row down with
              // it — the ink card underneath still reads fine on its own.
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
            // The photo is now the card, so the text has to carry its own
            // legibility rather than borrow it from a light background. Opaque
            // at the bottom where the words are, clearing by the top so the
            // picture is still a picture.
            //
            // No fade on the inner edge anywhere: that was the milky band. A
            // scrim that runs the full width and varies only vertically has no
            // edge to show.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Color(0xEB0A0A0C),
                    Color(0x8C0A0A0C),
                    Color(0x000A0A0C),
                  ],
                  stops: [0.0, 0.34, 0.78],
                ),
              ),
            ),
            PositionedDirectional(
              top: 1.8.h,
              start: 4.w,
              child: _muscleTag(_muscleLabel(muscle, locale)),
            ),
            // The player's own suggestion, visible only to them until a super
            // admin approves it.
            if (ref
                .watch(myCustomExerciseNamesProvider)
                .contains(exercise.name.toLowerCase().trim()))
              PositionedDirectional(
                top: 1.8.h,
                end: 4.w,
                child: _muscleTag(
                  L.t('Awaiting approval', 'بانتظار الموافقة'),
                ),
              ),
            PositionedDirectional(
              start: 4.w,
              end: 4.w,
              bottom: 2.h,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: _kCardTitle.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.2,
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  // One line, not three stacked rows. Over a photo every extra
                  // line is another thing competing with the image; separated
                  // by middots they read as one caption.
                  Row(
                    children: [
                      _metaChip(PhosphorIconsDuotone.barbell, equipment),
                      _metaDot(),
                      _metaChip(PhosphorIconsDuotone.cellSignalFull, level),
                      _metaDot(),
                      Flexible(
                        child: _metaChip(PhosphorIconsDuotone.lightning, type),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metaDot() => Padding(
    padding: EdgeInsets.symmetric(horizontal: 1.6.w),
    child: Container(
      width: 0.8.w,
      height: 0.8.w,
      decoration: const BoxDecoration(
        color: Color(0x99FFFFFF),
        shape: BoxShape.circle,
      ),
    ),
  );

  Widget _metaChip(DuoIcon icon, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppGlyph(icon, size: 12.sp, color: const Color(0xCCFFFFFF)),
        SizedBox(width: 1.2.w),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _kMeta.sp,
              fontWeight: FontWeight.w600,
              color: const Color(0xCCFFFFFF),
              height: 1.2,
            ),
          ),
        ),
      ],
    );
  }

  Widget _muscleTag(String muscle) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.4.h),
      decoration: BoxDecoration(
        // Translucent white rather than a solid pill: it takes the colour of
        // whatever muscle photo is behind it, so nine different backgrounds
        // don't need nine different tag colours.
        color: const Color(0x3DFFFFFF),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        muscle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: _kChip.sp,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }

  /// Arabic for the muscle groups the library ships untranslated.
  ///
  /// The data carries an Arabic field, but for most groups it is empty, so
  /// the strip and the card tags read "Chest", "Back", "Shoulders" on an
  /// Arabic screen. Display only: the filter still matches on the English
  /// key.
  static String _muscleLabel(String raw, String locale) =>
      localizeMuscleGroup(raw, locale);

  void _showFilterBottomSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      useSafeArea: true,
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(7.w)),
      ),
      builder: (context) => _FilterBottomSheet(),
    );
  }
}

class _FilterBottomSheet extends ConsumerWidget {
  String _filterOptionLabel(BuildContext context, String value) {
    switch (value.toLowerCase()) {
      case 'all':
        return 'all'.tr(context);
      // Inline, not .tr: the Arabic table carries the English words for
      // these five, so the sheet read "Dumbbell", "Cable"… in Arabic.
      case 'dumbbell':
        return L.t('Dumbbell', 'دمبل');
      case 'barbell':
        return L.t('Barbell', 'بار');
      case 'cable':
        return L.t('Cable', 'كيبل');
      case 'machine':
        return L.t('Machine', 'جهاز');
      case 'bodyweight':
        return L.t('Bodyweight', 'وزن الجسم');
      case 'beginner':
        return 'beginner'.tr(context);
      case 'intermediate':
        return 'intermediate'.tr(context);
      case 'advanced':
        return 'advanced'.tr(context);
      default:
        return value;
    }
  }

  Widget _optionChip({
    required BuildContext context,
    required String value,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 1.1.h),
        decoration: BoxDecoration(
          color: isSelected ? Hp.ink : Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: isSelected ? Hp.ink : Hp.line),
        ),
        child: Text(
          _filterOptionLabel(context, value),
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : Hp.inkSoft,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = ref.watch(filtersProvider);

    return Container(
      padding: EdgeInsetsDirectional.only(
        start: 5.5.w,
        end: 5.5.w,
        bottom: MediaQuery.of(context).padding.bottom + 3.h,
        top: 2.h,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 11.w,
              height: 0.55.h,
              decoration: BoxDecoration(
                color: Hp.line,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          SizedBox(height: 3.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'filters'.tr(context),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                  letterSpacing: -0.3,
                ),
              ),
              TextButton(
                onPressed: () {
                  ref.read(filtersProvider.notifier).state = ExerciseFilters();
                  context.pop();
                },
                child: Text(
                  'reset'.tr(context),
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.orangeText,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 2.5.h),
          Text(
            'equipment'.tr(context),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w700,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 1.5.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.2.h,
            children:
                [
                  'All',
                  'Dumbbell',
                  'Barbell',
                  'Cable',
                  'Machine',
                  'Bodyweight',
                ].map((eq) {
                  return _optionChip(
                    context: context,
                    value: eq,
                    isSelected:
                        filters.equipment.toLowerCase() == eq.toLowerCase(),
                    onTap: () => ref.read(filtersProvider.notifier).state =
                        filters.copyWith(equipment: eq),
                  );
                }).toList(),
          ),
          SizedBox(height: 3.h),
          Text(
            'experience_level'.tr(context),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w700,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 1.5.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.2.h,
            children: ['All', 'Beginner', 'Intermediate', 'Advanced'].map((
              lvl,
            ) {
              return _optionChip(
                context: context,
                value: lvl,
                isSelected: filters.level.toLowerCase() == lvl.toLowerCase(),
                onTap: () => ref.read(filtersProvider.notifier).state =
                    filters.copyWith(level: lvl),
              );
            }).toList(),
          ),
          SizedBox(height: 4.h),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => context.pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: Hp.ink,
                elevation: 0,
                padding: EdgeInsets.symmetric(vertical: 2.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              child: Text(
                'apply_filters'.tr(context),
                style: TextStyle(
                  fontSize: 14.5.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
