import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../models/routine_model.dart';
import '../../providers/routines_provider.dart';
import '../widgets/machine_info_sheet.dart';

class RoutineOverviewScreen extends ConsumerWidget {
  final RoutineModel routine;

  const RoutineOverviewScreen({super.key, required this.routine});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // We watch the provider so if an exercise is swapped, this screen updates instantly
    final asyncRoutines = ref.watch(msRoutinesProvider);
    final updatedRoutine = asyncRoutines.maybeWhen(
      data: (routines) =>
          routines.firstWhere((r) => r.id == routine.id, orElse: () => routine),
      orElse: () => routine,
    );

    return Scaffold(
      backgroundColor: Hp.fill,
      appBar: AppBar(
        backgroundColor: Hp.fill,
        elevation: 0,
        leading: AppBackButton(onPressed: () => context.pop()),
        title: Text(
          'swap_exercises'.tr(context),
          style: TextStyle(
            fontSize: 20.sp, // Increased from 16.sp
            fontWeight: FontWeight.w800,
            color: Hp.ink,
          ),
        ),
      ),
      body: SafeArea(
        child: ListView.builder(
          padding: EdgeInsets.all(4.w),
          itemCount: updatedRoutine.exercises.length,
          itemBuilder: (context, index) {
            final exercise = updatedRoutine.exercises[index];
            return Container(
              margin: EdgeInsets.only(bottom: 2.h),
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4.w),
                border: Border.all(color: Hp.line),
              ),
              child: Row(
                children: [
                  Container(
                    width: 14.w,
                    height: 14.w,
                    decoration: BoxDecoration(
                      color: Hp.fill,
                      borderRadius: BorderRadius.circular(3.w),
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(
                      PhosphorIconsDuotone.barbell,
                      color: Hp.ink,
                      size: 20.sp,
                    ),
                  ),
                  SizedBox(width: 4.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          exercise.shownName,
                          style: TextStyle(
                            fontSize: 16.sp, // Increased from 14.sp
                            fontWeight: FontWeight.w800,
                            color: Hp.ink,
                          ),
                        ),
                        SizedBox(height: 0.5.h),
                        Text(
                          '${exercise.sets} ${'sets'.tr(context).toLowerCase()} x ${exercise.reps}',
                          style: TextStyle(
                            fontSize: 13.sp, // Increased from 12.sp
                            color: Hp.muted,
                          ),
                        ),
                        if (visibleMachineInfo(ref, exercise)
                            case final info?) ...[
                          SizedBox(height: 0.8.h),
                          MachineInfoChip(
                            info: info,
                            exerciseName: exercise.shownName,
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(width: 2.w),
                  GestureDetector(
                    onTap: () {
                      context.push(
                        '/exercise_selection',
                        extra: {
                          'routine': updatedRoutine,
                          'exerciseIndex': index,
                        },
                      );
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 4.w,
                        vertical: 1.2.h,
                      ),
                      decoration: BoxDecoration(
                        color: Hp.ink,
                        borderRadius: BorderRadius.circular(2.w),
                      ),
                      child: Text(
                        'swap'.tr(context),
                        style: TextStyle(
                          fontSize: 13.sp, // Increased from 11.sp
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
