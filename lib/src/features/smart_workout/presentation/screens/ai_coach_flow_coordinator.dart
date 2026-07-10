import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/split_setup_provider.dart';
import 'smart_workout_home_screen.dart';
import 'split_setup_wizard_screen.dart';

class AiCoachFlowCoordinator extends ConsumerWidget {
  const AiCoachFlowCoordinator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusAsync = ref.watch(splitSetupStatusProvider);
    // A player who already has a coach-assigned plan must NOT be pushed through
    // the split-setup onboarding wizard — even if their split_setup.isComplete
    // flag was never set (e.g. the coach built the plan day-by-day). Send them
    // straight to the workout home, which shows the coach plan.
    final coachPlan = ref.watch(coachPlanProvider).asData?.value;
    final hasCoachPlan = coachPlan != null && coachPlan.isNotEmpty;

    return statusAsync.when(
      data: (isSetupComplete) {
        if (isSetupComplete || hasCoachPlan) {
          return const SmartWorkoutHomeScreen();
        } else {
          return const SplitSetupWizardScreen();
        }
      },
      loading: () => const Scaffold(
        backgroundColor: Color(0xFFF5F5F7),
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFF1C1C1E)),
        ),
      ),
      error: (err, stack) => Scaffold(
        backgroundColor: const Color(0xFFF5F5F7),
        body: Center(
          child: Text(
            '${'error_prefix'.tr(context)} $err',
            style: TextStyle(color: Colors.red, fontSize: 14.sp),
          ),
        ),
      ),
    );
  }
}
