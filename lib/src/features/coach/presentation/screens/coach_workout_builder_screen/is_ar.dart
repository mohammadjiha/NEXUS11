part of '../coach_workout_builder_screen.dart';

extension _CoachWorkoutBuilderScreenStateIsAr on _CoachWorkoutBuilderScreenState {
  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  // Seed the editable list once, from the coach plan (if any) else the auto
  // plan. Waits for the streams to emit before seeding (so it never seeds an
  // empty list prematurely).
  void _seedIfNeeded() {
    if (_exercises != null) return;

    // Template mode: seed straight from the passed routine — no player streams.
    if (widget.onSaveRoutine != null) {
      final r = widget.initialRoutine;
      _exercises = List<RoutineExercise>.from(r?.exercises ?? const []);
      const genericNames = {'خطة المدرّب', "Coach's Workout"};
      if (r != null &&
          r.routineName.trim().isNotEmpty &&
          !genericNames.contains(r.routineName)) {
        _nameCtrl.text = r.routineName;
      }
      return;
    }

    final coachAsync = ref.watch(playerCoachPlanProvider(widget.player!.uid));
    if (!coachAsync.hasValue) return; // still loading → build shows a loader

    final coachRoutine = coachAsync.value?.routineFor(widget.dayName);
    if (coachRoutine != null) {
      _exercises = List<RoutineExercise>.from(coachRoutine.exercises);
      // Don't prefill with the generic fallback name — leave the field
      // empty so the placeholder shows, unless the coach set a real name.
      const genericNames = {'خطة المدرّب', "Coach's Workout"};
      if (!genericNames.contains(coachRoutine.routineName)) {
        _nameCtrl.text = coachRoutine.routineName;
      }
      return;
    }

    // No coach routine yet → start from the player's auto plan for this weekday.
    final planAsync = ref.watch(playerGeneratedPlanProvider(widget.player!.uid));
    if (!planAsync.hasValue) return; // wait for the auto plan to load
    final generated =
        ref.watch(playerGeneratedRoutinesProvider(widget.player!.uid));
    for (final d in planAsync.value ?? const <WorkoutDay>[]) {
      if (d.dayName == widget.dayName && d.assignedRoutineId != null) {
        final r = generated[d.assignedRoutineId];
        if (r != null) {
          _exercises = List<RoutineExercise>.from(r.exercises);
          return;
        }
      }
    }
    _exercises = <RoutineExercise>[]; // loaded, no auto routine for this day
  }

  Future<void> _save() async {
    final list = _exercises ?? [];
    if (list.isEmpty) {
      _toast(_isAr ? 'أضِف تمرين واحد على الأقل.' : 'Add at least one exercise.');
      return;
    }
    if (!await _checkMachines()) return;
    _rebuild(() => _saving = true);
    final coachId = ref.read(authStateProvider).asData?.value?.uid;
    final customName = _nameCtrl.text.trim();
    final gymId = _gymId;
    var routine = RoutineModel(
      id: 'coach_${widget.dayName.toLowerCase()}',
      category: list.first.muscleGroup ?? 'Coach',
      routineName: customName.isNotEmpty
          ? customName
          : (_isAr ? 'خطة المدرّب' : "Coach's Workout"),
      description: _isAr ? 'من مدرّبك' : 'Assigned by your coach',
      exercises: list,
    );
    // Machine info written in another club (a copied template) never goes
    // out with this one.
    if (gymId != null) routine = routine.forGym(gymId);
    try {
      if (widget.onSaveRoutine != null) {
        // Template mode — the callback updates the template and propagates.
        await widget.onSaveRoutine!(routine);
      } else {
        await ref.read(coachPlanRepositoryProvider).setDayRoutine(
              playerId: widget.player!.uid,
              dayName: widget.dayName,
              routine: routine,
              coachId: coachId,
            );
      }
      if (mounted) {
        _toast(_isAr ? 'تم الحفظ' : 'Saved');
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) _toast('${_isAr ? 'خطأ' : 'Error'}: $e');
    } finally {
      if (mounted) _rebuild(() => _saving = false);
    }
  }

  /// NEXUS Scan: before the plan goes out, what the gym can't do with the
  /// machines it registered (none there, or all under maintenance) — with an
  /// alternative it can, from the coach's own allowed ones. Returns whether
  /// to go on saving.
  Future<bool> _checkMachines() async {
    final list = _exercises ?? [];
    final machines = ref.read(gymMachinesProvider).asData?.value ?? const [];
    final types = ref.read(machineTypesProvider).asData?.value ?? const [];
    final gaps = planMachineGaps(
      [
        for (final e in list)
          (name: e.name, machineType: e.machineType, alternatives: e.alternatives),
      ],
      machines,
      types,
      gymAlternatives:
          ref.read(gymAlternativesProvider).asData?.value ?? const {},
    );
    if (gaps.isEmpty) return true;
    final fixable = gaps.where((g) => g.suggestion != null).toList();
    final answer = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_isAr ? 'أجهزة مش متوفرة بالنادي' : "Machines the gym can't offer"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final g in gaps)
                Padding(
                  padding: EdgeInsets.only(bottom: 1.2.h),
                  child: Text(
                    '• ${cleanExerciseName(g.exercise)}: '
                    '${g.down ? (_isAr ? 'الجهاز تحت الصيانة' : 'machine under maintenance') : (_isAr ? 'الجهاز مش موجود' : 'no such machine')}'
                    '${g.types.isEmpty ? '' : ' (${g.types.map((t) => machineTypeName(machineTypeOf(types, t))).join(_isAr ? '، ' : ', ')})'}'
                    '${g.suggestion == null ? (_isAr ? ' — ما في بديل معتمد متوفر' : ' — no allowed alternative available') : (_isAr ? ' → اقتراح: ${cleanExerciseName(g.suggestion!)}' : ' → suggested: ${cleanExerciseName(g.suggestion!)}')}',
                    style: TextStyle(fontSize: 13.sp, height: 1.4),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'back'),
              child: Text(_isAr ? 'رجوع' : 'Back')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'keep'),
              child: Text(_isAr ? 'احفظ هيك' : 'Save as is')),
          if (fixable.isNotEmpty)
            TextButton(
                onPressed: () => Navigator.pop(ctx, 'fix'),
                child: Text(_isAr ? 'استبدل بالمقترح' : 'Use the suggestions')),
        ],
      ),
    );
    if (!mounted || answer == null || answer == 'back') return false;
    if (answer == 'fix') {
      final catalog =
          ref.read(firebaseExerciseCatalogProvider).asData?.value ?? const {};
      final byName = {
        for (final g in catalog.values)
          for (final e in g) e.name: e,
      };
      _rebuild(() {
        for (final g in fixable) {
          final old = _exercises![g.index];
          _exercises![g.index] = RoutineExercise(
            name: g.suggestion!,
            sets: old.sets,
            reps: old.reps,
            weight: 0,
            restTime: old.restTime,
            note: old.note,
            muscleGroup: byName[g.suggestion!]?.targetMuscleGroup ?? old.muscleGroup,
            targetRir: old.targetRir,
            // The one it replaced stays allowed, for when its machine is back.
            alternatives: [
              old.name,
              ...old.alternatives.where((a) => a != g.suggestion),
            ].take(6).toList(),
          );
        }
      });
    }
    return true;
  }

  /// «الجهاز والبدائل»: the machine type this exercise needs, and the
  /// alternatives the player may switch to when it is taken or down — what
  /// a NEXUS Scan offers in the session.
  Future<void> _editMachine(int i) async {
    final ex = _exercises![i];
    final types = [
      ...?ref.read(machineTypesProvider).asData?.value,
    ];
    final suggested = [
      for (final t in types)
        if (t.suits(ex.name)) t,
    ];
    String? type = ex.machineType;
    var alts = [...ex.alternatives];
    final catalog =
        ref.read(firebaseExerciseCatalogProvider).asData?.value ?? const {};
    final all = [for (final g in catalog.values) ...g];
    final current = all.where((e) => e.name == ex.name).firstOrNull;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(ex.shownName, style: Hp.title),
                SizedBox(height: 1.6.h),
                Text(_isAr ? 'الجهاز المطلوب' : 'Machine it needs',
                    style: Hp.heading),
                SizedBox(height: 0.8.h),
                Wrap(
                  spacing: 2.w,
                  runSpacing: 0.8.h,
                  children: [
                    ChoiceChip(
                      label: Text(_isAr ? 'أي جهاز مناسب' : 'Any that fits'),
                      selected: type == null,
                      onSelected: (_) => setS(() => type = null),
                    ),
                    for (final t in {
                      ...suggested,
                      if (type != null) ?machineTypeOf(types, type!),
                    })
                      ChoiceChip(
                        label: Text(machineTypeName(t)),
                        selected: type == t.id,
                        onSelected: (_) => setS(() => type = t.id),
                      ),
                    ActionChip(
                      label: Text(_isAr ? 'نوع تاني…' : 'Another type…'),
                      onPressed: () async {
                        final t = await showModalBottomSheet<MachineType>(
                          context: ctx,
                          useSafeArea: true,
                          isScrollControlled: true,
                          builder: (c2) => ListView(
                            padding: EdgeInsets.all(4.w),
                            children: [
                              for (final t in types)
                                ListTile(
                                  title: Text(machineTypeName(t)),
                                  onTap: () => Navigator.pop(c2, t),
                                ),
                            ],
                          ),
                        );
                        if (t != null) setS(() => type = t.id);
                      },
                    ),
                  ],
                ),
                SizedBox(height: 2.h),
                Text(
                    _isAr
                        ? 'البدائل المسموحة (${alts.length})'
                        : 'Allowed alternatives (${alts.length})',
                    style: Hp.heading),
                SizedBox(height: 0.4.h),
                Text(
                  _isAr
                      ? 'إذا الجهاز مشغول أو مش مناسب، اللاعب بيشوف هدول بس.'
                      : 'When the machine is taken or wrong, the player sees only these.',
                  style: Hp.caption,
                ),
                SizedBox(height: 0.8.h),
                for (final a in alts)
                  Text('• ${cleanExerciseName(a)}',
                      style: TextStyle(fontSize: 13.5.sp)),
                TextButton.icon(
                  onPressed: all.isEmpty
                      ? null
                      : () async {
                          final picked = await pickLibraryExercises(
                            ctx,
                            all,
                            title: _isAr ? 'البدائل المسموحة' : 'Allowed alternatives',
                            selected: alts,
                            suggestFor: current,
                            exclude: ex.name,
                            max: 6,
                          );
                          if (picked != null) setS(() => alts = picked);
                        },
                  icon: const AppGlyph(PhosphorIconsDuotone.pencilSimple),
                  label: Text(_isAr ? 'عدّل البدائل' : 'Edit alternatives'),
                ),
                SizedBox(height: 1.h),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(backgroundColor: Hp.orange),
                  child: Text(_isAr ? 'تم' : 'Done',
                      style: const TextStyle(color: Hp.onOrange)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    _rebuild(() {
      _exercises![i] = RoutineExercise(
        name: ex.name,
        sets: ex.sets,
        reps: ex.reps,
        weight: ex.weight,
        restTime: ex.restTime,
        note: ex.note,
        muscleGroup: ex.muscleGroup,
        displayName: ex.displayName,
        targetRir: ex.targetRir,
        machineType: type,
        alternatives: alts,
        machineInfo: ex.machineInfo,
      );
    });
  }

  /// The coach's club, or null while it loads.
  String? get _gymId {
    final id = ref.read(currentUserModelProvider).asData?.value?.gymId;
    return id == null || id.isEmpty ? null : id;
  }

  /// «معلومات الجهاز»: which machine in this club, its photo, where it is
  /// and a note — shown to the player from the session.
  Future<void> _editMachineInfo(int i) async {
    final gymId = _gymId;
    if (gymId == null) {
      _toast(_isAr ? 'ما قدرنا نعرف ناديك. جرّب كمان مرة.' : "Couldn't find your club. Try again.");
      return;
    }
    final ex = _exercises![i];
    final edit = await editMachineInfo(context, gymId: gymId, exercise: ex);
    if (edit == null || !mounted) return;
    _rebuild(() {
      final info = edit.info;
      _exercises![i] =
          info == null ? ex.withoutMachineInfo() : ex.copyWith(machineInfo: info);
    });
  }

  void _toast(String m) {
    AppSnackbar.auto(context, m);
  }

  void _removeAt(int i) => _rebuild(() => _exercises!.removeAt(i));

  void _setSets(int i, int delta) {
    final ex = _exercises![i];
    final newSets = (ex.sets + delta).clamp(1, 10);
    _rebuild(() => _exercises![i] = ex.copyWith(sets: newSets));
  }

  Future<void> _editRepsWeight(int i) async {
    final ex = _exercises![i];
    final repsCtrl = TextEditingController(text: ex.reps);
    final nameCtrl = TextEditingController(text: ex.displayName ?? '');
    // Typed in the coach's unit, saved in kg.
    final unit = ref.read(weightUnitProvider);
    final weightCtrl =
        TextEditingController(text: ex.weight > 0 ? unit.show(ex.weight) : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_isAr ? 'تعديل' : 'Edit'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The coach's own name for the exercise. The library name stays
            // underneath as the link to the video and the player's history.
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: _isAr
                    ? 'الاسم اللي بيشوفه اللاعب (اختياري)'
                    : 'Name the player sees (optional)',
                helperText: cleanExerciseName(ex.name),
                helperMaxLines: 2,
              ),
            ),
            TextField(
              controller: repsCtrl,
              decoration: InputDecoration(
                  labelText: _isAr ? 'التكرارات' : 'Reps (e.g. 8-12)'),
            ),
            TextField(
              controller: weightCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                  labelText: _isAr ? 'الوزن (${unit.word})' : 'Weight (${unit.label})'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_isAr ? 'إلغاء' : 'Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_isAr ? 'حفظ' : 'Save')),
        ],
      ),
    );
    if (ok ?? false) {
      _rebuild(() {
        final shown = nameCtrl.text.trim();
        // Built directly rather than via copyWith so that clearing the field
        // really removes the custom name.
        _exercises![i] = RoutineExercise(
          name: ex.name,
          sets: ex.sets,
          reps: repsCtrl.text.trim().isEmpty ? ex.reps : repsCtrl.text.trim(),
          weight: weightCtrl.text.trim().isEmpty
              ? ex.weight
              : unit.parseToKg(weightCtrl.text),
          restTime: ex.restTime,
          note: ex.note,
          muscleGroup: ex.muscleGroup,
          displayName: shown.isEmpty ? null : shown,
          targetRir: ex.targetRir,
          machineType: ex.machineType,
          alternatives: ex.alternatives,
          machineInfo: ex.machineInfo,
        );
      });
    }
  }

  Future<void> _addExercise() async {
    final catalog =
        ref.read(firebaseExerciseCatalogProvider).asData?.value ?? const {};
    if (catalog.isEmpty) {
      _toast(_isAr ? 'قاعدة التمارين تحمّل...' : 'Exercise database loading…');
      return;
    }
    final picked = await showModalBottomSheet<ExerciseModel>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _ExercisePickerSheet(catalog: catalog, isAr: _isAr),
    );
    if (picked != null) {
      _rebuild(() {
        _exercises!.add(RoutineExercise(
          name: picked.name,
          sets: 3,
          reps: '8-12',
          restTime: 75,
          muscleGroup: picked.targetMuscleGroup,
        ));
      });
    }
  }

  /// Moves the exercise at [oldIndex] to [newIndex].
  ///
  /// The -1 is ReorderableListView's contract, not an off-by-one: while the
  /// dragged row is still in the list, an index below it counts the row
  /// itself, so dropping downwards lands one place too far without it.
  /// [newIndex] already accounts for the removed item (onReorderItem).
  void _reorder(int oldIndex, int newIndex) {
    _rebuild(() {
      final moved = _exercises!.removeAt(oldIndex);
      _exercises!.insert(newIndex, moved);
    });
  }
}
