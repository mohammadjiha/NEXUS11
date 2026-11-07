part of '../quick_log_screen.dart';

extension _QuickLogScreenStateIsRestricted on _QuickLogScreenState {
  /// Whether this session is locked to a specific set of muscles (custom day).
  bool get _isRestricted =>
      widget.restrictedMuscles != null && widget.restrictedMuscles!.isNotEmpty;

  /// Restricted muscles the player still hasn't selected.
  List<String> get _remainingMuscles => _isRestricted
      ? widget.restrictedMuscles!
          .where((m) => !_selectedMuscles.contains(m))
          .toList()
      : const [];

  /// The CTA is enabled only when at least one exercise has been picked
  /// (from a recommended routine or added manually) and — in a restricted
  /// session — ALL of the day's muscles have been chosen.
  bool get _canStart =>
      _combinedExercises().isNotEmpty &&
      (!_isRestricted || _remainingMuscles.isEmpty);

  void _toggleMuscle(String name, BuildContext context) {
    // In a restricted (custom-day) session, only the day's muscles are allowed.
    if (_isRestricted && !widget.restrictedMuscles!.contains(name)) {
      final allowed = widget.restrictedMuscles!.join(' + ');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${'restricted_training_message_prefix'.tr(context)} $allowed ${'restricted_training_message_suffix'.tr(context)}',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          backgroundColor: Hp.ink,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
      return;
    }
    _rebuild(() {
      if (_selectedMuscles.contains(name)) {
        _selectedMuscles.remove(name);
        // This muscle is no longer part of the session — drop anything the
        // player had picked for it so Start doesn't silently include it.
        _manualExercises.remove(name);
        _selectedRoutineIds.removeWhere(
          (id) => _routineLookup[id]?.category == name,
        );
      } else {
        _selectedMuscles.add(name);
      }
    });
  }

  void _toggleRoutine(RoutineModel routine, BuildContext context) {
    if (_selectedRoutineIds.contains(routine.id)) {
      _rebuild(() => _selectedRoutineIds.remove(routine.id));
      return;
    }
    // A ready-made routine and manually-added exercises are two different
    // ways to build the same muscle's section — only one method is allowed
    // per muscle. If the player already added manual exercises for this
    // routine's muscle, block picking a whole routine on top of that.
    final manualForCategory = _manualExercises[routine.category];
    if (manualForCategory != null && manualForCategory.isNotEmpty) {
      _showExclusiveMethodMessage(
        context,
        wantsManual: false,
        mg: routine.category,
      );
      return;
    }
    _rebuild(() {
      // Only one recommended routine per muscle group at a time — picking
      // a second full routine for the same muscle (e.g. two whole Chest
      // routines together) is overlapping/duplicate volume, not a real
      // combined session. Deselect any other routine already chosen for
      // this same category before selecting this one. Different muscle
      // groups (Chest + Biceps, etc.) are unaffected — that's the actual
      // combining behavior this screen is meant to support.
      _selectedRoutineIds.removeWhere(
        (id) => _routineLookup[id]?.category == routine.category,
      );
      _selectedRoutineIds.add(routine.id);
    });
  }

  /// Tells the player they must pick one method (ready-made routine OR
  /// manual exercises) per muscle group before they can switch to the other.
  void _showExclusiveMethodMessage(
    BuildContext context, {
    required bool wantsManual,
    required String mg,
  }) {
    final label = _isAr ? _muscleLabelAr(mg) : mg;
    final message = wantsManual
        ? (_isAr
              ? 'اخترت روتين جاهز لـ $label — احذفه أولاً لإضافة تمارين يدوية لنفس العضلة.'
              : 'You already picked a ready-made routine for $label — remove it first to add exercises manually for this muscle.')
        : (_isAr
              ? 'أضفت تمارين يدوية لـ $label — احذفها أولاً لاختيار روتين جاهز لنفس العضلة.'
              : 'You already added manual exercises for $label — remove them first to pick a ready-made routine for this muscle.');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: Hp.ink,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  /// Combines every selected recommended routine's exercises + every
  /// manually-added exercise into one ordered list — ordered by the sequence
  /// the player selected muscle groups in (e.g. Chest first, then Biceps).
  List<RoutineExercise> _combinedExercises() {
    final combined = <RoutineExercise>[];
    for (final mg in _selectedMuscles) {
      for (final id in _selectedRoutineIds) {
        final routine = _routineLookup[id];
        if (routine != null && routine.category == mg) {
          combined.addAll(
            routine.exercises.map((e) {
              var x = e.muscleGroup != null ? e : e.copyWith(muscleGroup: mg);
              // A static fallback routine's weight is a model default, not a
              // suggestion: start it from the player's own history instead.
              if (!routine.id.startsWith('ql_')) x = x.copyWith(weight: 0);
              return x;
            }),
          );
        }
      }
      combined.addAll(_manualExercises[mg] ?? const <RoutineExercise>[]);
    }
    return combined;
  }

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  String _muscleLabelAr(String mg) {
    const ar = {
      'Chest': 'صدر',
      'Back': 'ظهر',
      'Shoulders': 'أكتاف',
      'Legs': 'أرجل',
      'Biceps': 'بايسبس',
      'Triceps': 'ترايسبس',
      'Abs': 'بطن',
      'Traps': 'ترابس',
      'Forearms': 'سواعد',
    };
    return ar[mg] ?? mg;
  }

  Future<void> _openExercisePicker(BuildContext context, String mg) async {
    // A ready-made routine and manual exercises are mutually exclusive per
    // muscle. If a routine is already selected for this muscle, block adding
    // exercises manually on top of it.
    final routineSelected = _selectedRoutineIds.any(
      (id) => _routineLookup[id]?.category == mg,
    );
    if (routineSelected) {
      _showExclusiveMethodMessage(context, wantsManual: true, mg: mg);
      return;
    }
    final selected = await Navigator.of(context).push<ExerciseModel>(
      MaterialPageRoute(
        builder: (_) =>
            ExercisesScreen(selectionMode: true, initialMuscleGroup: mg),
      ),
    );
    if (selected == null || !mounted) return;
    final locale = _isAr ? 'ar' : 'en';
    // Start the weight field from what the plan would suggest for this
    // exercise (last session, or a cautious first weight), not a flat 20.
    final suggested = WorkoutPlanEngine.suggestedWeight(
      selected,
      level: ref.read(splitSetupDataProvider).value?.experienceLevel ?? '',
      profile: ref.read(trainingProfileProvider),
    );
    final details = await _promptSetsRepsWeight(
      selected.localizedName(locale),
      suggestedKg: suggested > 0 ? suggested : null,
    );
    if (details == null || !mounted) return;
    _rebuild(() {
      final list = _manualExercises.putIfAbsent(
        mg,
        () => <RoutineExercise>[],
      );
      list.add(
        RoutineExercise(
          // The library name, so the session links to the player's history,
          // their weekly sets and their exclusions; the localized name is
          // what they see.
          name: selected.name,
          displayName: selected.localizedName(locale),
          sets: details.sets,
          reps: details.reps,
          weight: details.weight,
          muscleGroup: mg,
        ),
      );
    });
  }

  Future<void> _editManualExercise(
    String mg,
    int index,
    RoutineExercise ex,
  ) async {
    final details = await _promptSetsRepsWeight(ex.shownName, initial: ex);
    if (details == null || !mounted) return;
    _rebuild(() {
      _manualExercises[mg]![index] = ex.copyWith(
        sets: details.sets,
        reps: details.reps,
        weight: details.weight,
      );
    });
  }

  Future<_ExerciseInput?> _promptSetsRepsWeight(
    String exerciseName, {
    RoutineExercise? initial,
    double? suggestedKg,
  }) {
    final setsCtrl = TextEditingController(text: '${initial?.sets ?? 3}');
    final repsCtrl = TextEditingController(text: initial?.reps ?? '10-12');
    // Typed in the lifter's unit, kept in kg (see weight_unit.dart).
    final unit = ref.read(weightUnitProvider);
    final weightCtrl = TextEditingController(
      text: unit.show(initial?.weight ?? suggestedKg ?? 20.0),
    );

    return showModalBottomSheet<_ExerciseInput>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 5.w,
          right: 5.w,
          top: 3.h,
          bottom: MediaQuery.of(ctx).viewInsets.bottom +
              MediaQuery.of(ctx).viewPadding.bottom +
              2.h,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              exerciseName,
              style: TextStyle(
                fontSize: 17.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 2.5.h),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: setsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: _isAr ? 'الجلسات' : 'Sets',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(2.5.w),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: TextField(
                    controller: repsCtrl,
                    decoration: InputDecoration(
                      labelText: _isAr ? 'التكرارات' : 'Reps',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(2.5.w),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 2.h),
            TextField(
              controller: weightCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _isAr ? 'الوزن (${unit.word})' : 'Weight (${unit.label})',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2.5.w),
                ),
              ),
            ),
            SizedBox(height: 3.h),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  final sets = int.tryParse(setsCtrl.text.trim()) ?? 3;
                  final reps = repsCtrl.text.trim().isEmpty
                      ? '10-12'
                      : repsCtrl.text.trim();
                  final typed = weightCtrl.text.trim();
                  final weight = typed.isEmpty ? 20.0 : unit.parseToKg(typed);
                  Navigator.pop(ctx, _ExerciseInput(sets, reps, weight));
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.ink,
                  padding: EdgeInsets.symmetric(vertical: 2.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
                child: Text(
                  _isAr ? 'إضافة' : 'Add',
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w, vertical: 1.5.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            onTap: () => context.pop(),
            child: Container(
              width: 8.w,
              height: 8.w,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: Hp.line),
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.caretLeft, matchTextDirection: true,
                size: 12.sp,
                color: Hp.ink,
              ),
            ),
          ),
          Text(
            'quick_log'.tr(context),
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
              letterSpacing: -0.3,
            ),
          ),
          GestureDetector(
            onTap: () {},
            child: Container(
              width: 8.w,
              height: 8.w,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: Hp.line),
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.dotsThree,
                size: 14.sp,
                color: Hp.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreadcrumb(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w, vertical: 1.h),
      child: Row(
        children: [
          Text(
            'home'.tr(context),
            style: TextStyle(fontSize: 15.sp, color: Hp.muted),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 1.5.w),
            child: Text(
              '›',
              style: TextStyle(fontSize: 15.sp, color: Hp.faint),
            ),
          ),
          Text(
            'free_session'.tr(context),
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w600,
              color: Hp.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMuscleGrid(BuildContext context) {
    return GridView.builder(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 2.w,
        crossAxisSpacing: 2.w,
        childAspectRatio: 2.5,
      ),
      itemCount: _muscles.length,
      itemBuilder: (context, index) {
        final m = _muscles[index];
        bool isSel = _selectedMuscles.contains(m['name']);

        bool isRestrictedOut =
            _isRestricted &&
            !widget.restrictedMuscles!.contains(m['name'] as String);

        return GestureDetector(
          onTap: () => _toggleMuscle(m['name'] as String, context),
          child: Opacity(
            opacity: isRestrictedOut ? 0.35 : 1.0,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: isSel ? const Color(0xFFFAFAFA) : Colors.white,
                borderRadius: BorderRadius.circular(3.5.w),
                border: Border.all(
                  color: isSel
                      ? Hp.ink
                      : Hp.line,
                  width: isSel ? 1.5 : 0.5,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 9.w,
                    height: 9.w,
                    decoration: BoxDecoration(
                      color: m['bg'] as Color?,
                      borderRadius: BorderRadius.circular(2.5.w),
                    ),
                    child: AppGlyph(
                      m['icon'] as DuoIcon?,
                      color: (m['color'] as Color).withValues(alpha: 0.5),
                      size: 16.sp,
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            m['name'] as String,
                            style: TextStyle(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.ink,
                            ),
                          ),
                        ),
                        Text(
                          '${m['count']} ${'routines_label'.tr(context)}',
                          style: TextStyle(
                            fontSize: 13.sp,
                            color: Hp.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 4.5.w,
                    height: 4.5.w,
                    decoration: BoxDecoration(
                      color: isSel
                          ? Hp.ink
                          : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSel
                            ? Hp.ink
                            : Hp.faint,
                        width: 1.5,
                      ),
                    ),
                    child: isSel
                        ? AppGlyph(
                            PhosphorIconsDuotone.check,
                            color: Colors.white,
                            size: 14.sp,
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRestrictionHint(BuildContext context) {
    final remaining = _remainingMuscles;
    final bool done = remaining.isEmpty;
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.4.w),
      padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.4.h),
      decoration: BoxDecoration(
        color: done ? const Color(0xFFE8FFF0) : const Color(0xFFFFF6E5),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: done ? Hp.good : const Color(0xFFFFB020),
        ),
      ),
      child: Row(
        children: [
          AppGlyph(
            done ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.info,
            size: 16.sp,
            color: done ? const Color(0xFF1A7A30) : const Color(0xFFB37400),
          ),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(
              done
                  ? (_isAr
                      ? 'تمام، اخترت كل عضلات اليوم.'
                      : 'Great — all of today\'s muscles are selected.')
                  : (_isAr
                      ? 'لسا لازم تختار: ${remaining.map(_muscleLabelAr).join(' و ')}'
                      : 'Still need to select: ${remaining.join(', ')}'),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: Hp.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoutinesList(BuildContext context) {
    final level =
        ref.watch(splitSetupDataProvider).value?.experienceLevel ?? '';
    final catalogAsync = ref.watch(firebaseExerciseCatalogProvider);
    final msRoutines = ref.watch(msRoutinesProvider).value ?? const [];
    final catalog = catalogAsync.value;

    // The same profile the player's plan uses: InBody metrics, lifting
    // history (last session + best), the exercises they took out of their
    // plan (pain, not at the gym) and the gym's hidden list.
    final profile = ref.watch(trainingProfileProvider);

    if (_selectedMuscles.isEmpty) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.4.w, vertical: 4.h),
        child: Center(
          child: Text(
            'select_muscle_first'.tr(context),
            style: TextStyle(fontSize: 13.sp, color: Hp.muted),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (catalogAsync.isLoading) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(4.h),
          child: const CircularProgressIndicator(color: Hp.ink),
        ),
      );
    }

    final sections = <Widget>[];
    for (final mg in _selectedMuscles) {
      // Personalized options for every category — including Glutes (from Legs),
      // Cardio (conditioning/plyo) and Full Body Fat Loss.
      final opts = catalog != null
          ? WorkoutPlanEngine.buildCategoryOptions(
              mg,
              level,
              catalog,
              profile: profile,
            )
          : const <RoutineModel>[];
      final routineOptions = opts.isNotEmpty
          ? opts
          : msRoutines.where((r) => r.category == mg).toList();

      for (final r in routineOptions) {
        _routineLookup[r.id] = r;
      }

      sections.add(_buildMuscleSection(context, mg, routineOptions));
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w),
      child: Column(children: sections),
    );
  }
}
