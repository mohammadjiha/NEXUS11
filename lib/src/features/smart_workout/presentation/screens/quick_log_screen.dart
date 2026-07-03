import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../features/auth/data/auth_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../../gym/presentation/screens/exercises_screen.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../models/routine_model.dart';
import '../../providers/exercise_history_provider.dart';
import '../../providers/routines_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../services/workout_plan_engine.dart';

/// Small value bundle returned by the sets/reps/weight bottom sheet used
/// when adding or editing a manually-searched exercise.
class _ExerciseInput {
  final int sets;
  final String reps;
  final double weight;
  const _ExerciseInput(this.sets, this.reps, this.weight);
}

class QuickLogScreen extends ConsumerStatefulWidget {
  /// When non-null, the player may only train these muscle groups (e.g. the
  /// muscles assigned to a custom day) and must select ALL of them to proceed.
  final List<String>? restrictedMuscles;
  const QuickLogScreen({super.key, this.restrictedMuscles});

  @override
  ConsumerState<QuickLogScreen> createState() => _QuickLogScreenState();
}

class _QuickLogScreenState extends ConsumerState<QuickLogScreen> {
  late List<String> _selectedMuscles;

  /// Ids of the recommended routine cards the player has toggled on, across
  /// ALL selected muscle groups (not just one) — multiple can be active at
  /// once, one or more per muscle.
  final Set<String> _selectedRoutineIds = {};

  /// Cache of the most recently generated routine options, keyed by id, so
  /// we can resolve a toggled id back to its full exercise list when the
  /// player presses Start (options are regenerated fresh on every build).
  final Map<String, RoutineModel> _routineLookup = {};

  /// Exercises the player added manually via the exercise-search "+" button,
  /// keyed by muscle group.
  final Map<String, List<RoutineExercise>> _manualExercises = {};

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

  @override
  void initState() {
    super.initState();
    // Restricted: start empty so the player actively picks the day's muscles.
    _selectedMuscles = _isRestricted ? <String>[] : <String>['Chest'];
  }

  final List<Map<String, dynamic>> _muscles = [
    {
      'name': 'Chest',
      'count': 24,
      'icon': Icons.fitness_center_rounded,
      'color': const Color(0xFF0A64B0),
      'bg': const Color(0xFFE8F5FF),
    },
    {
      'name': 'Back',
      'count': 31,
      'icon': Icons.panorama_wide_angle_rounded,
      'color': const Color(0xFF0A64B0),
      'bg': const Color(0xFFEBF5FF),
    },
    {
      'name': 'Shoulders',
      'count': 18,
      'icon': Icons.sports_gymnastics_rounded,
      'color': const Color(0xFF1A7A30),
      'bg': const Color(0xFFE8FFF0),
    },
    {
      'name': 'Biceps',
      'count': 14,
      'icon': Icons.sports_martial_arts_rounded,
      'color': const Color(0xFFC05A0A),
      'bg': const Color(0xFFFFF0E8),
    },
    {
      'name': 'Triceps',
      'count': 16,
      'icon': Icons.sports_handball_rounded,
      'color': const Color(0xFF7A4D0A),
      'bg': const Color(0xFFFFF8E8),
    },
    {
      'name': 'Legs',
      'count': 28,
      'icon': Icons.directions_run_rounded,
      'color': const Color(0xFF7A4D0A),
      'bg': const Color(0xFFFFF8E8),
    },
    {
      'name': 'Traps',
      'count': 10,
      'icon': Icons.accessibility_new_rounded,
      'color': const Color(0xFF5B3FBF),
      'bg': const Color(0xFFF0EEFF),
    },
    {
      'name': 'Cardio',
      'count': 15,
      'icon': Icons.directions_bike_rounded,
      'color': const Color(0xFFE53935),
      'bg': const Color(0xFFFFEBEE),
    },
    {
      'name': 'Full Body Fat Loss',
      'count': 20,
      'icon': Icons.local_fire_department_rounded,
      'color': const Color(0xFFFF9800),
      'bg': const Color(0xFFFFF3E0),
    },
    {
      'name': 'Abs',
      'count': 22,
      'icon': Icons.grid_view_rounded,
      'color': const Color(0xFF5B3FBF),
      'bg': const Color(0xFFF0EEFF),
    },
    {
      'name': 'Glutes',
      'count': 18,
      'icon': Icons.accessibility_new_rounded,
      'color': const Color(0xFFC05A0A),
      'bg': const Color(0xFFFFF0E8),
    },
    {
      'name': 'Forearms',
      'count': 0,
      'icon': Icons.back_hand_rounded,
      'color': const Color(0xFF0A64B0),
      'bg': const Color(0xFFE8F5FF),
    },
  ];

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
          backgroundColor: const Color(0xFF1C1C1E),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
      return;
    }
    setState(() {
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
      setState(() => _selectedRoutineIds.remove(routine.id));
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
    setState(() {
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
        backgroundColor: const Color(0xFF1C1C1E),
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
            routine.exercises.map(
              (e) => e.muscleGroup != null ? e : e.copyWith(muscleGroup: mg),
            ),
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
    final details = await _promptSetsRepsWeight(
      selected.localizedName(locale),
    );
    if (details == null || !mounted) return;
    setState(() {
      final list = _manualExercises.putIfAbsent(
        mg,
        () => <RoutineExercise>[],
      );
      list.add(
        RoutineExercise(
          name: selected.localizedName(locale),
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
    final details = await _promptSetsRepsWeight(ex.name, initial: ex);
    if (details == null || !mounted) return;
    setState(() {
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
  }) {
    final setsCtrl = TextEditingController(text: '${initial?.sets ?? 3}');
    final repsCtrl = TextEditingController(text: initial?.reps ?? '10-12');
    final weightCtrl = TextEditingController(
      text: (initial?.weight ?? 20.0).toStringAsFixed(0),
    );

    return showModalBottomSheet<_ExerciseInput>(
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
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 3.h,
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
                color: const Color(0xFF1C1C1E),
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
                labelText: _isAr ? 'الوزن (كغم)' : 'Weight (kg)',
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
                  final weight = double.tryParse(weightCtrl.text.trim()) ?? 20.0;
                  Navigator.pop(ctx, _ExerciseInput(sets, reps, weight));
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1C1C1E),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildTopBar(context),
                _buildBreadcrumb(context),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(bottom: 15.h),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4.4.w,
                            vertical: 1.h,
                          ),
                          child: Text(
                            'what_are_you_training_today'.tr(context),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF8E8E93),
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        _buildMuscleGrid(context),
                        if (_isRestricted) _buildRestrictionHint(context),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4.4.w,
                            vertical: 2.h,
                          ),
                          child: Text(
                            'recommended_routines'.tr(context),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF8E8E93),
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        _buildRoutinesList(context),
                        SizedBox(height: 3.h),
                        _buildSaveTemplate(context),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // CTA
          PositionedDirectional(
            bottom: 0,
            start: 0,
            end: 0,
            child: Container(
              padding: EdgeInsetsDirectional.only(
                start: 4.4.w,
                end: 4.4.w,
                top: 2.h,
                bottom: 4.h,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: Color(0xFFE5E5EA), width: 0.5),
                ),
              ),
              child: ElevatedButton(
                onPressed: !_canStart
                    ? null
                    : () {
                        final combined = _combinedExercises();
                        final routine = RoutineModel(
                          id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                          category: _selectedMuscles.join(' + '),
                          routineName: _isAr
                              ? 'تمرين مخصص'
                              : 'Custom Workout',
                          description: '',
                          exercises: combined,
                        );
                        context.push('/active-session', extra: routine);
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: !_canStart
                      ? const Color(0xFFE5E5EA)
                      : const Color(0xFF1C1C1E),
                  padding: EdgeInsets.symmetric(vertical: 1.8.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  elevation: 0,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 18.sp,
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      'start_session'.tr(context),
                      style: TextStyle(
                        fontSize: 19.sp,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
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
                border: Border.all(color: const Color(0xFFE5E5EA)),
              ),
              child: Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 12.sp,
                color: const Color(0xFF1C1C1E),
              ),
            ),
          ),
          Text(
            'quick_log'.tr(context),
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF1C1C1E),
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
                border: Border.all(color: const Color(0xFFE5E5EA)),
              ),
              child: Icon(
                Icons.more_horiz_rounded,
                size: 14.sp,
                color: const Color(0xFF1C1C1E),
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
            style: TextStyle(fontSize: 15.sp, color: const Color(0xFF8E8E93)),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 1.5.w),
            child: Text(
              '›',
              style: TextStyle(fontSize: 15.sp, color: const Color(0xFFD1D1D6)),
            ),
          ),
          Text(
            'free_session'.tr(context),
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1C1C1E),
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
                      ? const Color(0xFF1C1C1E)
                      : const Color(0xFFE5E5EA),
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
                    child: Icon(
                      m['icon'] as IconData?,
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
                              color: const Color(0xFF1C1C1E),
                            ),
                          ),
                        ),
                        Text(
                          '${m['count']} ${'routines_label'.tr(context)}',
                          style: TextStyle(
                            fontSize: 13.sp,
                            color: const Color(0xFF8E8E93),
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
                          ? const Color(0xFF1C1C1E)
                          : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSel
                            ? const Color(0xFF1C1C1E)
                            : const Color(0xFFD1D1D6),
                        width: 1.5,
                      ),
                    ),
                    child: isSel
                        ? Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 12.sp,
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
          color: done ? const Color(0xFF34C759) : const Color(0xFFFFB020),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle_rounded : Icons.info_rounded,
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
                color: const Color(0xFF1C1C1E),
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

    // Personalize options by the player's InBody metrics + seed + lifting
    // history (progressive overload).
    final uid = ref.watch(authStateProvider).asData?.value?.uid ?? '';
    final metrics = ref.watch(bodyMetricsProvider).asData?.value;
    final records = ref.watch(exerciseHistoryProvider).asData?.value ?? const {};
    final history = {
      for (final e in records.entries) e.key: e.value.weight,
    };
    final profile = metrics != null
        ? TrainingProfile.fromMetrics(metrics, seed: uid.hashCode, history: history)
        : TrainingProfile(seed: uid.hashCode, history: history);

    if (_selectedMuscles.isEmpty) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.4.w, vertical: 4.h),
        child: Center(
          child: Text(
            'select_muscle_first'.tr(context),
            style: TextStyle(fontSize: 13.sp, color: const Color(0xFF8E8E93)),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (catalogAsync.isLoading) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(4.h),
          child: const CircularProgressIndicator(color: Color(0xFF1C1C1E)),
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

  Widget _buildMuscleSection(
    BuildContext context,
    String mg,
    List<RoutineModel> routineOptions,
  ) {
    final manual = _manualExercises[mg] ?? const <RoutineExercise>[];
    // A ready-made routine and manual exercises are mutually exclusive per
    // muscle group — once one method is chosen for this muscle, the other
    // method is dimmed (but tapping it still explains why, via
    // _showExclusiveMethodMessage / the checks in _toggleRoutine and
    // _openExercisePicker).
    final bool routineSelectedForMg = _selectedRoutineIds.any(
      (id) => _routineLookup[id]?.category == mg,
    );
    final bool manualLocksRoutines = manual.isNotEmpty;
    return Container(
      margin: EdgeInsets.only(bottom: 2.5.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _isAr ? _muscleLabelAr(mg) : mg,
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF1C1C1E),
                ),
              ),
              GestureDetector(
                onTap: () => _openExercisePicker(context, mg),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 0.8.h,
                  ),
                  decoration: BoxDecoration(
                    color: routineSelectedForMg
                        ? const Color(0xFFC7C7CC)
                        : const Color(0xFF1C1C1E),
                    borderRadius: BorderRadius.circular(2.5.w),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_rounded,
                        color: Colors.white,
                        size: 14.sp,
                      ),
                      SizedBox(width: 1.w),
                      Text(
                        _isAr ? 'أضف تمرين' : 'Add exercise',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          if (routineOptions.isEmpty && manual.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 1.h),
              child: Text(
                'no_routines_found'.tr(context),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: const Color(0xFF8E8E93),
                ),
              ),
            ),
          ...routineOptions.map(
            (routine) =>
                _routineCard(routine, context, locked: manualLocksRoutines),
          ),
          ...manual.asMap().entries.map(
            (entry) => _manualExerciseCard(mg, entry.key, entry.value),
          ),
        ],
      ),
    );
  }

  Widget _routineCard(
    RoutineModel routine,
    BuildContext context, {
    bool locked = false,
  }) {
    final bool isSelected = _selectedRoutineIds.contains(routine.id);
    return GestureDetector(
      onTap: () => _toggleRoutine(routine, context),
      child: Opacity(
        opacity: locked && !isSelected ? 0.45 : 1.0,
        child: Container(
          margin: EdgeInsets.only(bottom: 1.5.h),
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFFF4F9FF) : Colors.white,
            borderRadius: BorderRadius.circular(3.5.w),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF007AFF)
                  : const Color(0xFFE5E5EA),
              width: isSelected ? 2.0 : 0.5,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 12.w,
                height: 12.w,
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF007AFF)
                      : const Color(0xFFF5F5F7),
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: Icon(
                  Icons.fitness_center_rounded,
                  color: isSelected ? Colors.white : const Color(0xFF8E8E93),
                  size: 18.sp,
                ),
              ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    routine.routineName,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF1C1C1E),
                      letterSpacing: -0.3,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    '${routine.exercises.length} ${'exercises_label'.tr(context)} · ${routine.category}',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF8E8E93),
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Container(
                width: 6.w,
                height: 6.w,
                decoration: const BoxDecoration(
                  color: Color(0xFF007AFF),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_rounded,
                  color: Colors.white,
                  size: 12.sp,
                ),
              )
            else
              Icon(
                Icons.circle_outlined,
                color: const Color(0xFFD1D1D6),
                size: 18.sp,
              ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _manualExerciseCard(String mg, int index, RoutineExercise ex) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: const Color(0xFFF4FFF6),
        borderRadius: BorderRadius.circular(3.5.w),
        border: Border.all(color: const Color(0xFF34C759), width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 12.w,
            height: 12.w,
            decoration: BoxDecoration(
              color: const Color(0xFF34C759),
              borderRadius: BorderRadius.circular(3.w),
            ),
            child: const Icon(
              Icons.fitness_center_rounded,
              color: Colors.white,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: GestureDetector(
              onTap: () => _editManualExercise(mg, index, ex),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ex.name,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF1C1C1E),
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    '${ex.sets} × ${ex.reps} · ${ex.weight.toStringAsFixed(0)} kg',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF8E8E93),
                    ),
                  ),
                ],
              ),
            ),
          ),
          GestureDetector(
            onTap: () => setState(
              () => _manualExercises[mg]?.removeAt(index),
            ),
            child: Icon(
              Icons.close_rounded,
              color: const Color(0xFF8E8E93),
              size: 18.sp,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveTemplate(BuildContext context) async {
    final combined = _combinedExercises();
    if (combined.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('select_routine_first'.tr(context))),
      );
      return;
    }

    final defaultName = _isAr ? 'تمرين مخصص' : 'Custom Workout';
    final nameCtrl = TextEditingController(text: defaultName);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(
          'save_as_template'.tr(context),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF1C1C1E),
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'give_template_name'.tr(context),
              style: TextStyle(fontSize: 14.sp, color: const Color(0xFF6E6E73)),
            ),
            SizedBox(height: 1.5.h),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: 'template_name'.tr(context),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 3.w,
                  vertical: 1.2.h,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2.5.w),
                  borderSide: const BorderSide(color: Color(0xFFE5E5EA)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2.5.w),
                  borderSide: const BorderSide(color: Color(0xFF007AFF)),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'cancel'.tr(context),
              style: TextStyle(fontSize: 14.sp, color: const Color(0xFF8E8E93)),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'save_capital'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF007AFF),
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('not_signed_in'.tr(context))));
      return;
    }

    final routineId = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    final name = nameCtrl.text.trim().isEmpty
        ? defaultName
        : nameCtrl.text.trim();

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('templates')
          .add({
            'name': name,
            'routineId': routineId,
            'routineName': name,
            'category': _selectedMuscles.join(' + '),
            'muscles': _selectedMuscles,
            'exercises': combined.map((e) => e.toJson()).toList(),
            'createdAt': FieldValue.serverTimestamp(),
          });
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('template_saved'.tr(context))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${'failed_to_save'.tr(context)} $e')),
        );
      }
    }
  }

  Widget _buildSaveTemplate(BuildContext context) {
    final hasExercises = _combinedExercises().isNotEmpty;
    return GestureDetector(
      onTap: () => _saveTemplate(context),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.4.w),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
        decoration: BoxDecoration(
          color: hasExercises ? const Color(0xFFF4F9FF) : const Color(0xFFF5F5F7),
          borderRadius: BorderRadius.circular(4.w),
          border: Border.all(
            color: hasExercises
                ? const Color(0xFF007AFF).withValues(alpha: 0.3)
                : const Color(0xFFE5E5EA),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 9.w,
              height: 9.w,
              decoration: BoxDecoration(
                color: hasExercises
                    ? const Color(0xFF007AFF)
                    : const Color(0xFFD1D1D6),
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Icon(
                Icons.bookmark_add_rounded,
                color: Colors.white,
                size: 16.sp,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'save_as_template'.tr(context),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: hasExercises
                          ? const Color(0xFF007AFF)
                          : const Color(0xFF8E8E93),
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    hasExercises
                        ? (_isAr
                            ? 'احفظ هالتمرين المخصص عشان تستعمله بسرعة المرة الجاية'
                            : 'Save this custom workout for next time')
                        : 'select_routine_first'.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600,
                      color: hasExercises
                          ? const Color(0xFF007AFF).withValues(alpha: 0.6)
                          : const Color(0xFFC7C7CC),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: hasExercises
                  ? const Color(0xFF007AFF)
                  : const Color(0xFFD1D1D6),
              size: 18.sp,
            ),
          ],
        ),
      ),
    );
  }
}
