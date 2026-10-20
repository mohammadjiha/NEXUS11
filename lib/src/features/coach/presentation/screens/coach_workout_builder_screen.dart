import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../../machines/data/machines_repository.dart';
import '../../../machines/models/machine_models.dart';
import '../../../machines/presentation/gym_machines_screen.dart'
    show machineTypeName;
import '../../../machines/services/machine_matching.dart';
import '../../../smart_workout/models/routine_model.dart';
import '../../../smart_workout/presentation/screens/gym_training_screen.dart'
    show pickLibraryExercises;
import '../../../smart_workout/presentation/widgets/exercise_video_sheet.dart';
import '../../../smart_workout/presentation/widgets/machine_info_sheet.dart';
import '../../../smart_workout/providers/coach_plan_provider.dart';
import '../../../smart_workout/providers/gym_training_provider.dart';
import '../../../smart_workout/services/workout_plan_engine.dart';
import '../../../user/models/user_model.dart';
import '../../providers/coach_monitoring_provider.dart';

/// Lets a coach author the workout a player will see on a given weekday.
/// Starts from the player's auto-generated routine (or the existing coach
/// routine) and the coach edits it, then saves it to the player's coach plan.
class CoachWorkoutBuilderScreen extends ConsumerStatefulWidget {
  final UserModel? player; // null in template mode
  final String dayName; // 'MON'..'SUN'

  // Template mode: seed the editor from [initialRoutine] and persist via
  // [onSaveRoutine] (which updates the template + propagates to assigned
  // players) instead of reading/writing one specific player's coach plan.
  final RoutineModel? initialRoutine;
  final Future<void> Function(RoutineModel routine)? onSaveRoutine;
  final String? titleText;

  const CoachWorkoutBuilderScreen({
    super.key,
    required this.player,
    required this.dayName,
  })  : initialRoutine = null,
        onSaveRoutine = null,
        titleText = null;

  /// Template mode — edit a template's day and save via [onSaveRoutine].
  const CoachWorkoutBuilderScreen.forTemplate({
    super.key,
    required this.dayName,
    required this.initialRoutine,
    required this.onSaveRoutine,
    required this.titleText,
  }) : player = null;

  @override
  ConsumerState<CoachWorkoutBuilderScreen> createState() =>
      _CoachWorkoutBuilderScreenState();
}

class _CoachWorkoutBuilderScreenState
    extends ConsumerState<CoachWorkoutBuilderScreen> {
  List<RoutineExercise>? _exercises; // null until seeded
  final _nameCtrl = TextEditingController();
  bool _saving = false;

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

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
    for (final d in (planAsync.value ?? const [])) {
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
    setState(() => _saving = true);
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
        _toast(_isAr ? 'تم الحفظ ✅' : 'Saved ✅');
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) _toast('${_isAr ? 'خطأ' : 'Error'}: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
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
      setState(() {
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
                Text(ex.shownName, style: Ax.title),
                SizedBox(height: 1.6.h),
                Text(_isAr ? 'الجهاز المطلوب' : 'Machine it needs',
                    style: Ax.heading),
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
                    style: Ax.heading),
                SizedBox(height: 0.4.h),
                Text(
                  _isAr
                      ? 'إذا الجهاز مشغول أو مش مناسب، اللاعب بيشوف هدول بس.'
                      : 'When the machine is taken or wrong, the player sees only these.',
                  style: Ax.caption,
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
                  icon: const Icon(Icons.edit_rounded),
                  label: Text(_isAr ? 'عدّل البدائل' : 'Edit alternatives'),
                ),
                SizedBox(height: 1.h),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(backgroundColor: Ax.orange),
                  child: Text(_isAr ? 'تم' : 'Done',
                      style: const TextStyle(color: Ax.onOrange)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    setState(() {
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
    setState(() {
      final info = edit.info;
      _exercises![i] =
          info == null ? ex.withoutMachineInfo() : ex.copyWith(machineInfo: info);
    });
  }

  void _toast(String m) {
    AppSnackbar.auto(context, m);
  }

  void _removeAt(int i) => setState(() => _exercises!.removeAt(i));

  void _setSets(int i, int delta) {
    final ex = _exercises![i];
    final newSets = (ex.sets + delta).clamp(1, 10);
    setState(() => _exercises![i] = ex.copyWith(sets: newSets));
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
      setState(() {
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
      setState(() {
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

  @override
  Widget build(BuildContext context) {
    ref.watch(weightUnitProvider); // redraw when kg|lb flips
    // Kept loaded for the machine check on save (NEXUS Scan).
    ref.watch(gymMachinesProvider);
    ref.watch(machineTypesProvider);
    ref.watch(gymAlternativesProvider);
    _seedIfNeeded();
    if (_exercises == null) {
      return const Scaffold(
        backgroundColor: Color(0xFFF3F6FB),
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFF0B1B3F)),
        ),
      );
    }
    final list = _exercises ?? [];
    final name = widget.player != null
        ? '${widget.player!.firstName ?? ''} ${widget.player!.lastName ?? ''}'
            .trim()
        : '';

    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          widget.titleText ??
              '${_isAr ? 'خطة' : 'Plan'}: $name · ${widget.dayName}',
          style: Ax.title,
        ),
        iconTheme: const IconThemeData(color: Color(0xFF0B1B3F)),
        actions: const [
          Center(child: WeightUnitToggle()),
          SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.all(NxSpace.gutter),
        children: [
          Text(
            _isAr ? '1 · اسم التمرين (يشوفه اللاعب)' : '1 · Workout name (player sees this)',
            style: Ax.heading,
          ),
          SizedBox(height: 1.h),
          TextField(
            controller: _nameCtrl,
            style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              hintText: _isAr ? 'مثال: Push Day A' : 'e.g. Push Day A',
              hintStyle: TextStyle(
                  fontSize: 14.sp, color: const Color(0xFFB9C4D8)),
              filled: true,
              fillColor: Colors.white,
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
              border: OutlineInputBorder(
                borderRadius: NxRadius.mdAll,
                borderSide: const BorderSide(color: Ax.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: NxRadius.mdAll,
                borderSide: const BorderSide(color: Ax.line),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: NxRadius.mdAll,
                borderSide: const BorderSide(color: Ax.orange, width: 1.5),
              ),
            ),
          ),
          SizedBox(height: NxSpace.lg),
          // Step 2 — what the list below is, and how to reorder it.
          Row(
            children: [
              Expanded(
                child: Text(
                  _isAr ? '2 · التمارين (${list.length})' : '2 · Exercises (${list.length})',
                  style: Ax.heading,
                ),
              ),
              if (list.length > 1)
                Text(
                  _isAr ? 'اسحب ⠿ لتغيير الترتيب' : 'Drag ⠿ to reorder',
                  style: Ax.caption,
                ),
            ],
          ),
          SizedBox(height: NxSpace.xs),
          if (list.isEmpty)
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(NxSpace.lg),
              margin: EdgeInsets.only(bottom: NxSpace.xs),
              decoration: Ax.card,
              child: Text(
                _isAr
                    ? 'لسا ما في تمارين. اكبس «أضف تمرين» تحت واختار من المكتبة.'
                    : 'No exercises yet. Tap «Add exercise» below and pick from the library.',
                textAlign: TextAlign.center,
                style: Ax.caption,
              ),
            ),
          // Drag to reorder. The order of this list IS the order the player
          // trains in, so it has to be changeable without deleting and
          // re-adding — which was the only way before.
          //
          // Nested inside the outer ListView with shrinkWrap + no physics:
          // the page already scrolls, and this section is one part of it,
          // sitting between the name field and the add button. Giving it its
          // own scroll area would mean two scrollers fighting over the same
          // drag.
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: list.length,
            onReorder: _reorder,
            itemBuilder: (context, i) => _exerciseRow(i, list[i]),
          ),
          SizedBox(height: 1.h),
          GestureDetector(
            onTap: _addExercise,
            child: Container(
              padding: EdgeInsets.symmetric(vertical: NxSpace.md),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Ax.orangeBg,
                borderRadius: NxRadius.mdAll,
                border: Border.all(color: Ax.orange.withValues(alpha: 0.45), width: 1.5),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, color: Ax.orangeText, size: NxIconSize.md),
                  SizedBox(width: NxSpace.xxs),
                  Text(
                    _isAr ? 'أضف تمرين' : 'Add exercise',
                    style: NxType.body.copyWith(fontWeight: NxType.strong, color: Ax.orangeText),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 2.h),
        ],
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 3.h),
        child: ElevatedButton(
          onPressed: _saving ? null : _save,
          style: ElevatedButton.styleFrom(
            backgroundColor: Ax.orange,
            disabledBackgroundColor: Ax.fill,
            elevation: 0,
            padding: EdgeInsets.symmetric(vertical: 2.h),
            shape: RoundedRectangleBorder(borderRadius: NxRadius.mdAll),
          ),
          child: _saving
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(color: Ax.ink, strokeWidth: 2))
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.check_rounded, color: Ax.onOrange, size: NxIconSize.md),
                    SizedBox(width: NxSpace.xxs),
                    Text(
                      _isAr ? 'حفظ الخطة' : 'Save plan',
                      style: NxType.body.copyWith(fontWeight: NxType.strong, color: Ax.onOrange),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  /// Moves the exercise at [oldIndex] to [newIndex].
  ///
  /// The -1 is ReorderableListView's contract, not an off-by-one: while the
  /// dragged row is still in the list, an index below it counts the row
  /// itself, so dropping downwards lands one place too far without it.
  void _reorder(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex -= 1;
      final moved = _exercises!.removeAt(oldIndex);
      _exercises!.insert(newIndex, moved);
    });
  }

  Widget _exerciseRow(int i, RoutineExercise ex) {
    return Container(
      // Key by name AND position: ReorderableListView needs each child
      // uniquely keyed, and a coach can legitimately add the same exercise
      // twice in one day (say, a drop set opener and a finisher).
      key: ValueKey('${ex.name}_$i'),
      margin: EdgeInsets.only(bottom: NxSpace.sm),
      padding: EdgeInsets.all(NxSpace.sm),
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Explicit handle rather than buildDefaultDragHandles.
              //
              // The default makes a long-press anywhere on the row start a
              // drag, and this row is mostly tap targets — the name and the
              // pencil open the reps editor, and the bin deletes. A coach
              // resting a thumb while reading would pick the exercise up.
              // A handle says where to grab and leaves the rest alone.
              ReorderableDragStartListener(
                index: i,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(end: 1.w),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 18.sp,
                    color: const Color(0xFFB9C4D8),
                  ),
                ),
              ),
              // Its place in the order the player trains in.
              Container(
                width: 6.5.w,
                height: 6.5.w,
                margin: EdgeInsetsDirectional.only(end: 2.w),
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: Ax.ink, shape: BoxShape.circle),
                child: Text('${i + 1}',
                    style: NxType.caption.copyWith(color: Colors.white, fontWeight: NxType.strong)),
              ),
              // Watch the exercise from inside the template too.
              //
              // The picker now has this button, but a coach revisiting a
              // template they built weeks ago is in exactly the same
              // position — a name, and no way to check what it is without
              // leaving the editor.
              GestureDetector(
                onTap: () => ExerciseVideoSheet.show(context, ex.name),
                child: Padding(
                  padding: EdgeInsetsDirectional.only(end: 1.w),
                  child: Icon(Icons.play_circle_outline_rounded,
                      size: 19.sp, color: const Color(0xFFB9C4D8)),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => _editRepsWeight(i),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Stored raw, shown clean — every name in the library
                      // ends with " Video Exercise Guide", left there by
                      // whatever scraped it. This screen and the picker below
                      // were the last two places in the app still showing it,
                      // so the coach built plans out of names no other screen
                      // displayed that way.
                      Text(ex.shownName,
                          style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0B1B3F))),
                      if ((ex.displayName ?? '').trim().isNotEmpty)
                        Text(
                          cleanExerciseName(ex.name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.sp,
                              color: const Color(0xFF5B6B8C)),
                        ),
                      SizedBox(height: 0.3.h),
                      Text(
                        '${ex.reps}${ex.muscleGroup != null ? ' · ${ex.muscleGroup}' : ''}${ex.weight > 0 ? ' · ${ref.read(weightUnitProvider).withUnit(ex.weight)}' : ''}',
                        style: TextStyle(
                            fontSize: 12.sp, color: const Color(0xFF5B6B8C)),
                      ),
                    ],
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => _editRepsWeight(i),
                child: Container(
                  padding: EdgeInsets.all(1.5.w),
                  margin: EdgeInsets.only(right: 1.5.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2F8),
                    borderRadius: BorderRadius.circular(1.5.w),
                  ),
                  child: Icon(Icons.edit_rounded,
                      color: const Color(0xFF0B1B3F), size: 16.sp),
                ),
              ),
              GestureDetector(
                onTap: () => _removeAt(i),
                child: Icon(Icons.delete_outline_rounded,
                    color: const Color(0xFFB42318), size: 20.sp),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          // NEXUS Scan: the machine it needs and what the player may use
          // instead.
          GestureDetector(
            onTap: () => _editMachine(i),
            child: Container(
              width: double.infinity,
              margin: EdgeInsets.only(bottom: 1.h),
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.9.h),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF2F8),
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Row(
                children: [
                  Icon(Icons.qr_code_2_rounded,
                      size: 15.sp, color: const Color(0xFF33456B)),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      [
                        ex.machineType == null
                            ? (_isAr ? 'أي جهاز مناسب' : 'Any machine that fits')
                            : machineTypeName(machineTypeOf(
                                ref.read(machineTypesProvider).asData?.value,
                                ex.machineType!)),
                        _isAr
                            ? '${ex.alternatives.length} بدائل مسموحة'
                            : '${ex.alternatives.length} allowed alternatives',
                      ].join(' · '),
                      style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF33456B)),
                    ),
                  ),
                  Text(_isAr ? 'الجهاز والبدائل' : 'Machine & alternatives',
                      style: TextStyle(
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Ax.orangeText)),
                ],
              ),
            ),
          ),
          _machineInfoRow(i, ex),
          Row(
            children: [
              Text('${_isAr ? 'مجموعات' : 'Sets'}: ',
                  style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF33456B))),
              _stepBtn(Icons.remove, () => _setSets(i, -1)),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 3.w),
                child: Text('${ex.sets}',
                    style: TextStyle(
                        fontSize: 16.sp, fontWeight: FontWeight.w800)),
              ),
              _stepBtn(Icons.add, () => _setSets(i, 1)),
            ],
          ),
        ],
      ),
    );
  }

  /// «معلومات الجهاز» under the exercise: what the player will see, or an
  /// invitation to add it. Info from another club counts as none.
  Widget _machineInfoRow(int i, RoutineExercise ex) {
    final gymId = ref.watch(currentUserModelProvider).asData?.value?.gymId;
    final info = (ex.machineInfo?.shownIn(gymId) ?? false) ? ex.machineInfo : null;
    final summary = info == null
        ? (_isAr ? 'بدون معلومات جهاز' : 'No machine info')
        : [
            if (info.number.isNotEmpty)
              _isAr ? 'جهاز ${info.number}' : 'Machine ${info.number}',
            if (info.location.isNotEmpty) info.location,
            if (info.number.isEmpty && info.location.isEmpty)
              info.photoUrl.isNotEmpty
                  ? (_isAr ? 'صورة الجهاز' : 'Machine photo')
                  : (_isAr ? 'ملاحظة للاعب' : 'Note for the player'),
          ].join(' · ');
    return GestureDetector(
      onTap: () => _editMachineInfo(i),
      child: Container(
        width: double.infinity,
        margin: EdgeInsets.only(bottom: 1.h),
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.9.h),
        decoration: BoxDecoration(
          color: info == null ? const Color(0xFFEEF2F8) : Ax.blueBg,
          borderRadius: BorderRadius.circular(2.w),
        ),
        child: Row(
          children: [
            Icon(Icons.place_rounded,
                size: 15.sp,
                color: info == null ? const Color(0xFF33456B) : Ax.blueText),
            SizedBox(width: 2.w),
            Expanded(
              child: Text(
                summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: info == null ? const Color(0xFF33456B) : Ax.blueText),
              ),
            ),
            Text(
                info == null
                    ? (_isAr ? 'أضف معلومات الجهاز' : 'Add machine info')
                    : (_isAr ? 'معلومات الجهاز' : 'Machine info'),
                style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.orangeText)),
          ],
        ),
      ),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 8.w,
        height: 8.w,
        decoration: BoxDecoration(
          color: const Color(0xFFEEF2F8),
          borderRadius: BorderRadius.circular(2.w),
          border: Border.all(color: const Color(0xFFE3E9F3)),
        ),
        child: Icon(icon, size: 16.sp, color: const Color(0xFF0B1B3F)),
      ),
    );
  }
}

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
                        color: sel ? const Color(0xFF0B1B3F) : Colors.white,
                        borderRadius: BorderRadius.circular(5.w),
                        border: Border.all(color: const Color(0xFFE3E9F3)),
                      ),
                      child: Text(m,
                          style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                              color: sel
                                  ? Colors.white
                                  : const Color(0xFF33456B))),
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
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: widget.isAr
                          ? 'ابحث بأي اسم: سحب ضيق، بنش مائل، DB…'
                          : 'Any name: close grip pulldown, DB bench…',
                      prefixIcon: const Icon(Icons.search),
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
                          ? const Color(0xFF0B1B3F)
                          : const Color(0xFFEEF2F8),
                      borderRadius: BorderRadius.circular(3.w),
                      border: Border.all(color: const Color(0xFFE3E9F3)),
                    ),
                    child: Icon(Icons.tune_rounded,
                        size: 20.sp,
                        color: _hasActiveFilters
                            ? Colors.white
                            : const Color(0xFF0B1B3F)),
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
                        fontSize: 12.sp, color: const Color(0xFF5B6B8C)),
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
                            fontSize: 13.sp, color: const Color(0xFF5B6B8C))),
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
                          icon: Icon(Icons.play_circle_outline_rounded,
                              size: 22.sp, color: const Color(0xFF5B6B8C)),
                          tooltip: widget.isAr ? 'شوف التمرين' : 'Watch',
                          onPressed: () =>
                              ExerciseVideoSheet.show(context, ex.name),
                        ),
                        const Icon(Icons.add_circle_outline_rounded),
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
          color: sel ? const Color(0xFF0B1B3F) : const Color(0xFFEEF2F8),
          borderRadius: BorderRadius.circular(4.w),
        ),
        child: Text(
          _label(value),
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: sel ? Colors.white : const Color(0xFF5B6B8C),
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
                color: const Color(0xFFE3E9F3),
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
                      color: const Color(0xFF0B1B3F))),
              TextButton(
                onPressed: () =>
                    setState(() => _equipment = _level = 'All'),
                child: Text(widget.isAr ? 'إعادة تعيين' : 'Reset',
                    style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1F5AE6))),
              ),
            ],
          ),
          SizedBox(height: 3.h),
          Text(widget.isAr ? 'المعدات' : 'Equipment',
              style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF33456B))),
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
                  color: const Color(0xFF33456B))),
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
                backgroundColor: const Color(0xFF0B1B3F),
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
