import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../features/auth/data/auth_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../../gym/presentation/screens/exercises_screen.dart';
import '../../models/routine_model.dart';
import '../../providers/routines_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../services/workout_plan_engine.dart';

part 'quick_log_screen/is_restricted.dart';
part 'quick_log_screen/muscle_section.dart';
part 'quick_log_screen/exercise_input.dart';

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
      'icon': PhosphorIconsDuotone.barbell,
      'color': const Color(0xFF0A64B0),
      'bg': const Color(0xFFE8F5FF),
    },
    {
      'name': 'Back',
      'count': 31,
      'icon': PhosphorIconsDuotone.frameCorners,
      'color': const Color(0xFF0A64B0),
      'bg': const Color(0xFFEBF5FF),
    },
    {
      'name': 'Shoulders',
      'count': 18,
      'icon': PhosphorIconsDuotone.personSimpleTaiChi,
      'color': const Color(0xFF1A7A30),
      'bg': const Color(0xFFE8FFF0),
    },
    {
      'name': 'Biceps',
      'count': 14,
      'icon': PhosphorIconsDuotone.boxingGlove,
      'color': const Color(0xFFC05A0A),
      'bg': const Color(0xFFFFF0E8),
    },
    {
      'name': 'Triceps',
      'count': 16,
      'icon': PhosphorIconsDuotone.personSimpleThrow,
      'color': const Color(0xFF7A4D0A),
      'bg': const Color(0xFFFFF8E8),
    },
    {
      'name': 'Legs',
      'count': 28,
      'icon': PhosphorIconsDuotone.personSimpleRun,
      'color': const Color(0xFF7A4D0A),
      'bg': const Color(0xFFFFF8E8),
    },
    {
      'name': 'Traps',
      'count': 10,
      'icon': PhosphorIconsDuotone.personArmsSpread,
      'color': const Color(0xFF5B3FBF),
      'bg': const Color(0xFFF0EEFF),
    },
    {
      'name': 'Cardio',
      'count': 15,
      'icon': PhosphorIconsDuotone.bicycle,
      'color': Hp.danger,
      'bg': const Color(0xFFFFEBEE),
    },
    {
      'name': 'Full Body Fat Loss',
      'count': 20,
      'icon': PhosphorIconsDuotone.fire,
      'color': const Color(0xFFFF9800),
      'bg': const Color(0xFFFFF3E0),
    },
    {
      'name': 'Abs',
      'count': 22,
      'icon': PhosphorIconsDuotone.squaresFour,
      'color': const Color(0xFF5B3FBF),
      'bg': const Color(0xFFF0EEFF),
    },
    {
      'name': 'Glutes',
      'count': 18,
      'icon': PhosphorIconsDuotone.personArmsSpread,
      'color': const Color(0xFFC05A0A),
      'bg': const Color(0xFFFFF0E8),
    },
    {
      'name': 'Forearms',
      'count': 0,
      'icon': PhosphorIconsDuotone.hand,
      'color': const Color(0xFF0A64B0),
      'bg': const Color(0xFFE8F5FF),
    },
  ];

  @override
  Widget build(BuildContext context) {
    ref.watch(weightUnitProvider); // redraw weights when kg|lb flips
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
                              color: Hp.muted,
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
                              color: Hp.muted,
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
                  top: BorderSide(color: Hp.line, width: 0.5),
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
                      ? Hp.line
                      : Hp.ink,
                  padding: EdgeInsets.symmetric(vertical: 1.8.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  elevation: 0,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AppGlyph(
                      PhosphorIconsDuotone.play,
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

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
