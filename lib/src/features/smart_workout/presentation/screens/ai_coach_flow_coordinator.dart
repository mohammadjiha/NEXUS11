import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:nexus/src/core/widgets/skeleton.dart';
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

    // FOLLOWING a coach plan, not merely HAVING one.
    //
    // A player on their coach's plan must not be pushed through the
    // split-setup wizard, even when split_setup.isComplete was never set —
    // a coach who builds the plan day by day never sets it. That was the
    // intent, and it was measured with the wrong question: it asked whether
    // appData/coach_plan held any days.
    //
    // That document survives switching plans, and it should: it is how a
    // player goes back to their coach later. So once a player had ever been
    // given a coach plan, the test was true forever — and "Edit plan" became
    // a button that spins and returns you to the screen you were already on.
    // resetSetup wrote isComplete: false, this line read the stale document,
    // and the coordinator sent them straight back. On the coach's plan AND
    // on their own.
    //
    // plan_prefs.source is the field that actually says which plan is in
    // use, and it is what the pool, the history list and the banner all read.
    final prefs = ref.watch(planSourceProvider).asData?.value;
    final followingCoach = prefs?.isCoach ?? false;

    return statusAsync.when(
      data: (isSetupComplete) {
        if (isSetupComplete || followingCoach) {
          return const SmartWorkoutHomeScreen();
        } else {
          return const SplitSetupWizardScreen();
        }
      },
      loading: () => const Scaffold(
        backgroundColor: Hp.fill,
        // Workout-card placeholders, shaped like the screen that is coming.
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: SkeletonWorkoutList(count: 4),
          ),
        ),
      ),
      error: (err, stack) => Scaffold(
        backgroundColor: Hp.fill,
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
