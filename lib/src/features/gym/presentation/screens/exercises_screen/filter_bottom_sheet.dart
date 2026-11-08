part of '../exercises_screen.dart';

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
