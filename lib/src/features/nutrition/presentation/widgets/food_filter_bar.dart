import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../domain/food_categories.dart';
import '../../domain/models/food_model.dart';

/// The category strip over a food list: a "Filters" button, "All", the 16
/// main categories and, once a category is open, its shelves (rice, bulgur,
/// oats...) taken from the foods already loaded.
class FoodFilterBar extends StatelessWidget {
  final FoodFilter filter;
  final ValueChanged<FoodFilter> onChanged;

  /// The foods on screen, used only to list the open category's shelves.
  final List<FoodModel> loaded;

  const FoodFilterBar({
    super.key,
    required this.filter,
    required this.onChanged,
    this.loaded = const [],
  });

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).languageCode;
    final shelves = <String, String>{};
    if (filter.category != null) {
      for (final f in loaded) {
        final key = f.subcategory;
        if (key != null && f.category == filter.category) {
          shelves[key] = f.localizedSubcategory(locale) ?? key;
        }
      }
    }
    final tagCount = filter.tags.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 5.8.h,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: 5.w),
            children: [
              _pill(
                icon: PhosphorIconsDuotone.slidersHorizontal,
                label: tagCount == 0
                    ? L.t('Filters', 'فلاتر')
                    : '${L.t('Filters', 'فلاتر')} · $tagCount',
                selected: tagCount > 0,
                onTap: () async {
                  final next = await showFoodFilterSheet(context, filter.tags);
                  if (next != null) onChanged(filter.withTags(next));
                },
              ),
              _pill(
                label: L.t('All', 'الكل'),
                selected: filter.category == null,
                onTap: () => onChanged(filter.withCategory(null)),
              ),
              for (final c in FoodCategories.all)
                _pill(
                  icon: c.icon,
                  label: c.label,
                  selected: filter.category == c.key,
                  onTap: () => onChanged(
                    filter.withCategory(
                      filter.category == c.key ? null : c.key,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (shelves.length > 1) ...[
          SizedBox(height: 0.8.h),
          SizedBox(
            height: 5.h,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: 5.w),
              children: [
                for (final e in shelves.entries)
                  _pill(
                    label: e.value,
                    small: true,
                    selected: filter.subcategory == e.key,
                    onTap: () => onChanged(
                      filter.withSubcategory(
                        filter.subcategory == e.key ? null : e.key,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _pill({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    DuoIcon? icon,
    bool small = false,
  }) {
    final fg = selected ? Hp.orangeText : Hp.inkSoft;
    return Padding(
      padding: EdgeInsetsDirectional.only(end: 2.w),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(horizontal: small ? 3.5.w : 4.w),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? Hp.orangeBg : Hp.fill,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: selected ? Hp.orange : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                AppGlyph(icon, size: 16.sp, color: fg),
                SizedBox(width: 1.5.w),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: small ? 14.sp : 15.sp,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Meal time, preparation, properties, allergies and source, many at once.
/// Returns the new tag set, or null if dismissed.
Future<Set<String>?> showFoodFilterSheet(
  BuildContext context,
  Set<String> current,
) {
  return showModalBottomSheet<Set<String>>(
    context: context,
    useSafeArea: true,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
    ),
    builder: (_) => _FilterSheet(initial: current),
  );
}

class _FilterSheet extends StatefulWidget {
  final Set<String> initial;
  const _FilterSheet({required this.initial});

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final Set<String> _tags = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        5.w,
        2.5.h,
        5.w,
        MediaQuery.of(context).viewPadding.bottom + 2.h,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  L.t('Filter foods', 'فلترة الأكل'),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
              ),
              if (_tags.isNotEmpty)
                TextButton(
                  onPressed: () => setState(_tags.clear),
                  child: Text(
                    L.t('Clear', 'مسح'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.orangeText,
                    ),
                  ),
                ),
            ],
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final g in FoodCategories.groups) ...[
                    SizedBox(height: 1.8.h),
                    Text(
                      g.label,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    if (g.exclude) ...[
                      SizedBox(height: 0.3.h),
                      Text(
                        L.t(
                          'Estimated from the recipe — always check the label.',
                          'تقديري حسب الوصفة، تأكد دايمًا من الملصق.',
                        ),
                        style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                      ),
                    ],
                    SizedBox(height: 1.h),
                    Wrap(
                      spacing: 2.w,
                      runSpacing: 1.h,
                      children: [
                        for (final o in g.options) _option(o, g.exclude),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          SizedBox(height: 2.2.h),
          GestureDetector(
            onTap: () => Navigator.pop(context, _tags),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: 1.8.h),
              decoration: BoxDecoration(
                color: Hp.orange,
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              alignment: Alignment.center,
              child: Text(
                L.t('Show foods', 'اعرض الأكل'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.onOrange,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _option(FoodFilterOption o, bool exclude) {
    final on = _tags.contains(o.tag);
    // An exclusion reads as "no milk", so it is red when on, not orange.
    final fg = on ? (exclude ? Hp.danger : Hp.orangeText) : Hp.inkSoft;
    return GestureDetector(
      onTap: () => setState(() => on ? _tags.remove(o.tag) : _tags.add(o.tag)),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: on ? (exclude ? Hp.dangerBg : Hp.orangeBg) : Hp.fill,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: on ? (exclude ? Hp.danger : Hp.orange) : Colors.transparent,
            width: 1.2,
          ),
        ),
        child: Text(
          exclude && on ? '${L.t('No', 'بدون')} ${o.label}' : o.label,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w800,
            color: fg,
          ),
        ),
      ),
    );
  }
}
