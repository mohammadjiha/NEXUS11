part of '../coach_workout_builder_screen.dart';

/// Bottom sheet: pick a muscle group, then tap an exercise to add it.
class _ExercisePickerSheet extends StatefulWidget {
  final Map<String, List<ExerciseModel>> catalog;
  final bool isAr;
  const _ExercisePickerSheet({required this.catalog, required this.isAr});

  @override
  State<_ExercisePickerSheet> createState() => _ExercisePickerSheetState();
}

class _ExercisePickerSheetState extends State<_ExercisePickerSheet> {
  late String _muscle;
  String _query = '';
  // Same filter dimensions as the player's Exercises screen (equipment +
  // experience level), so coaches search the exact same way players do.
  String _equipment = 'All';
  String _level = 'All';

  @override
  void initState() {
    super.initState();
    _muscle = widget.catalog.keys.first;
  }

  bool get _hasActiveFilters => _equipment != 'All' || _level != 'All';

  Future<void> _showFilterSheet() async {
    final result = await showModalBottomSheet<Map<String, String>>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (ctx) => _ExerciseFilterSheet(
        isAr: widget.isAr,
        initialEquipment: _equipment,
        initialLevel: _level,
      ),
    );
    if (result != null) {
      setState(() {
        _equipment = result['equipment'] ?? 'All';
        _level = result['level'] ?? 'All';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final muscles = widget.catalog.keys.toList();
    // Typing searches the WHOLE library, not just the selected muscle: a
    // coach who knows the exercise as "سحب ضيق" has no way to know which
    // muscle group the library filed it under. Results come closest first.
    final searching = _query.trim().isNotEmpty;
    var exercises = searching
        ? () {
            final scored = <(int, ExerciseModel)>[
              for (final list in widget.catalog.values)
                for (final e in list)
                  if (e.searchScore(_query) case final s when s > 0) (s, e),
            ]..sort((a, b) => b.$1.compareTo(a.$1));
            return [for (final r in scored) r.$2];
          }()
        : (widget.catalog[_muscle] ?? const <ExerciseModel>[]);
    if (_equipment != 'All') {
      exercises = exercises
          .where((e) =>
              e.equipmentRequired.toLowerCase() == _equipment.toLowerCase())
          .toList();
    }
    if (_level != 'All') {
      exercises = exercises
          .where((e) => e.experienceLevel.toLowerCase() == _level.toLowerCase())
          .toList();
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (ctx, scroll) => Padding(
        padding: EdgeInsets.all(4.w),
        child: Column(
          children: [
            Text(widget.isAr ? 'اختر تمرين' : 'Pick an exercise',
                style: TextStyle(
                    fontSize: 16.sp, fontWeight: FontWeight.w800)),
            SizedBox(height: 1.h),
            SizedBox(
              height: 5.h,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: muscles.map((m) {
                  final sel = m == _muscle;
                  return GestureDetector(
                    onTap: () => setState(() => _muscle = m),
                    child: Container(
                      margin: EdgeInsets.only(right: 2.w),
                      padding:
                          EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
                      decoration: BoxDecoration(
                        color: sel ? Hp.ink : Colors.white,
                        borderRadius: BorderRadius.circular(5.w),
                        border: Border.all(color: Hp.line),
                      ),
                      child: Text(m,
                          style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                              color: sel
                                  ? Colors.white
                                  : Hp.inkSoft)),
                    ),
                  );
                }).toList(),
              ),
            ),
            SizedBox(height: 1.h),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    onChanged: (v) => debounceSetState(this, () => setState(() => _query = v)),
                    decoration: InputDecoration(
                      hintText: widget.isAr
                          ? 'ابحث بأي اسم: سحب ضيق، بنش مائل، DB…'
                          : 'Any name: close grip pulldown, DB bench…',
                      prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(3.w)),
                    ),
                  ),
                ),
                SizedBox(width: 2.w),
                GestureDetector(
                  onTap: _showFilterSheet,
                  child: Container(
                    padding: EdgeInsets.all(3.2.w),
                    decoration: BoxDecoration(
                      color: _hasActiveFilters
                          ? Hp.ink
                          : Hp.fill,
                      borderRadius: BorderRadius.circular(3.w),
                      border: Border.all(color: Hp.line),
                    ),
                    child: AppGlyph(PhosphorIconsDuotone.slidersHorizontal,
                        size: 20.sp,
                        color: _hasActiveFilters
                            ? Colors.white
                            : Hp.ink),
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.h),
            if (searching)
              Padding(
                padding: EdgeInsets.only(bottom: 0.6.h),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    exercises.isEmpty
                        ? (widget.isAr
                            ? 'ما لقينا شي — جرّب كلمة ثانية أو اختار العضلة وتصفّح'
                            : 'Nothing found — try another word or browse by muscle')
                        : (widget.isAr
                            ? '${exercises.length} نتيجة من كل التمارين'
                            : '${exercises.length} results across all muscles'),
                    style: TextStyle(
                        fontSize: 12.sp, color: Hp.muted),
                  ),
                ),
              ),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                itemCount: exercises.length,
                itemBuilder: (c, i) {
                  final ex = exercises[i];
                  return ListTile(
                    // localizedName, not name: it picks the Arabic name when
                    // there is one AND strips the scraped suffix. ex.name
                    // stays the key the exercise is added and matched under.
                    title: Text(
                        ex.localizedName(
                            Localizations.localeOf(c).languageCode),
                        style: TextStyle(
                            fontSize: 16.sp, fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        '${ex.targetMuscleGroup} · ${ex.experienceLevel}',
                        style: TextStyle(
                            fontSize: 13.sp, color: Hp.muted)),
                    // Watch before adding.
                    //
                    // The list gave a coach a name, a muscle and a level —
                    // nothing about what the movement IS. A coach programming
                    // an exercise they have not seen has to either guess or
                    // go and look it up elsewhere, and the library holds a
                    // video for 1,189 of them.
                    //
                    // Separate button, not a tap on the row: the row adds the
                    // exercise, and merging "show me" into "add it" would
                    // make every look cost an undo.
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: AppGlyph(PhosphorIconsDuotone.playCircle,
                              size: 22.sp, color: Hp.muted),
                          tooltip: widget.isAr ? 'شوف التمرين' : 'Watch',
                          onPressed: () =>
                              ExerciseVideoSheet.show(context, ex.name),
                        ),
                        const AppGlyph(PhosphorIconsDuotone.plusCircle),
                      ],
                    ),
                    onTap: () => Navigator.pop(context, ex),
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

/// Equipment + experience-level filter — mirrors the player's Exercises
/// screen filter sheet, so the coach filters exercises the exact same way.
class _ExerciseFilterSheet extends StatefulWidget {
  final bool isAr;
  final String initialEquipment;
  final String initialLevel;

  const _ExerciseFilterSheet({
    required this.isAr,
    required this.initialEquipment,
    required this.initialLevel,
  });

  @override
  State<_ExerciseFilterSheet> createState() => _ExerciseFilterSheetState();
}

class _ExerciseFilterSheetState extends State<_ExerciseFilterSheet> {
  late String _equipment;
  late String _level;

  @override
  void initState() {
    super.initState();
    _equipment = widget.initialEquipment;
    _level = widget.initialLevel;
  }

  static const _equipmentOptions = [
    'All', 'Dumbbell', 'Barbell', 'Cable', 'Machine', 'Bodyweight',
  ];
  static const _levelOptions = ['All', 'Beginner', 'Intermediate', 'Advanced'];

  String _label(String value) {
    if (!widget.isAr) return value;
    const ar = {
      'All': 'الكل',
      'Dumbbell': 'دمبل',
      'Barbell': 'بار',
      'Cable': 'كيبل',
      'Machine': 'جهاز',
      'Bodyweight': 'وزن الجسم',
      'Beginner': 'مبتدئ',
      'Intermediate': 'متوسط',
      'Advanced': 'متقدم',
    };
    return ar[value] ?? value;
  }

  Widget _chip(String value, String selected, ValueChanged<String> onTap) {
    final sel = selected.toLowerCase() == value.toLowerCase();
    return GestureDetector(
      onTap: () => onTap(value),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: sel ? Hp.ink : Hp.fill,
          borderRadius: BorderRadius.circular(4.w),
        ),
        child: Text(
          _label(value),
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: sel ? Colors.white : Hp.muted,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsetsDirectional.only(
        start: 5.w,
        end: 5.w,
        bottom: MediaQuery.of(context).padding.bottom + 3.h,
        top: 2.h,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 12.w,
              height: 0.6.h,
              decoration: BoxDecoration(
                color: Hp.line,
                borderRadius: BorderRadius.circular(1.w),
              ),
            ),
          ),
          SizedBox(height: 3.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(widget.isAr ? 'الفلاتر' : 'Filters',
                  style: TextStyle(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink)),
              TextButton(
                onPressed: () =>
                    setState(() => _equipment = _level = 'All'),
                child: Text(widget.isAr ? 'إعادة تعيين' : 'Reset',
                    style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        color: Hp.blueText)),
              ),
            ],
          ),
          SizedBox(height: 3.h),
          Text(widget.isAr ? 'المعدات' : 'Equipment',
              style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.inkSoft)),
          SizedBox(height: 1.5.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.5.h,
            children: _equipmentOptions
                .map((v) => _chip(
                    v, _equipment, (val) => setState(() => _equipment = val)))
                .toList(),
          ),
          SizedBox(height: 3.h),
          Text(widget.isAr ? 'مستوى الخبرة' : 'Experience level',
              style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.inkSoft)),
          SizedBox(height: 1.5.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.5.h,
            children: _levelOptions
                .map((v) =>
                    _chip(v, _level, (val) => setState(() => _level = val)))
                .toList(),
          ),
          SizedBox(height: 4.h),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(
                  context, {'equipment': _equipment, 'level': _level}),
              style: ElevatedButton.styleFrom(
                backgroundColor: Hp.ink,
                padding: EdgeInsets.symmetric(vertical: 2.h),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w)),
              ),
              child: Text(widget.isAr ? 'تطبيق الفلاتر' : 'Apply filters',
                  style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }
}
