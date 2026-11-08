part of '../split_setup_wizard_screen.dart';

extension _BottomCtaAndDetails on _SplitSetupWizardScreenState {
  Widget _buildBottomCTA() {
    String btnText = _isAr ? 'متابعة' : 'Continue';
    if (_currentPage == 0) btnText = _isAr ? 'متابعة ← ملفك التدريبي' : 'Continue → Your Profile';
    if (_currentPage == 1) btnText = _isAr ? 'متابعة ← اختر الأيام' : 'Continue → Choose Days';
    if (_currentPage == 2) btnText = _isAr ? 'متابعة ← اختر التقسيم' : 'Continue → Choose Split';
    if (_currentPage == 3) btnText = _isAr ? 'متابعة ← حدّد الأيام' : 'Continue → Pick Days';
    if (_currentPage == 4) btnText = _isAr ? 'متابعة ← تأكيد الذكاء' : 'Continue → AI Confirmation';
    if (_currentPage == 5) btnText = _isAr ? 'يلا نبدأ — افتح اللوحة' : "Let's Go — Open Dashboard";

    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    bool canContinue = true;

    if (_currentPage == 0) {
      if (setupData.experienceLevel.isEmpty) {
        canContinue = false;
      }
    } else if (_currentPage == 1) {
      // Every question answered; at least two free days (the plans start at
      // two a week); and the basics — height, weight, gender, birth date,
      // goal — the plan is computed from (filled in from the profile when
      // they are already there). The questionnaire comes before the first
      // plan, not after it.
      final health = ref.watch(healthScreenProvider).asData?.value;
      final q = ref.watch(planQuestionnaireProvider);
      if (!q.loaded || q.basicsMissing) canContinue = false;
      if (setupData.yearsTraining < 0 ||
          setupData.sleepBucket < 0 ||
          setupData.availableDays.length < 2 ||
          health == null ||
          !HealthScreen.questions.every(health.answers.containsKey)) {
        canContinue = false;
      }
    } else if (_currentPage == 3) {
      // A split locked for this player (level / home) can't be carried
      // through — e.g. picked before the level was changed on step 1.
      final validSplits = _getSplitsForDays(
        setupData.daysPerWeek,
      )
          .map((s) => s['id'] as String)
          .where((id) => _lockText(id, setupData) == null)
          .toList();
      validSplits.add('custom');
      if (!validSplits.contains(setupData.splitType)) {
        canContinue = false;
      }
    } else if (_currentPage == 4) {
      if (setupData.trainingDays.length != setupData.daysPerWeek) {
        canContinue = false;
      }
    }

    return Container(
      padding: EdgeInsets.fromLTRB(4.8.w, 2.h, 4.8.w, 13.h),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Hp.ground, Hp.ground.withValues(alpha: 0.0)],
          stops: const [0.7, 1.0],
        ),
      ),
      child: ElevatedButton(
        onPressed: canContinue ? _onContinuePressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: !canContinue
              ? Hp.line
              : Hp.orange,
          padding: EdgeInsets.symmetric(vertical: 2.4.h),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(99),
          ),
          elevation: 0,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_currentPage == 5)
              Padding(
                padding: EdgeInsetsDirectional.only(end: 2.w),
                child: AppGlyph(
                  PhosphorIconsDuotone.rocketLaunch,
                  color: Colors.white,
                  size: 16.sp,
                ),
              ),
            Text(
              btnText,
              style: TextStyle(
                fontSize: 17.sp,
                fontWeight: FontWeight.w800,
                color: !canContinue ? Hp.muted : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Routine details sheet ──────────────────────────────────────────────────

  void _showRoutineDetails(String routineId, BuildContext context) {
    final routines = ref.read(resolvedRoutinesProvider);
    // FIX: show SnackBar instead of silently swallowing the error
    final matches = routines.where((r) => r.id == routineId).toList();
    if (matches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('routine_details_not_available'.tr(context))),
      );
      return;
    }
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _buildRoutineDetailsSheet(matches.first),
    );
  }

  Widget _buildRoutineDetailsSheet(RoutineModel routine) {
    return Container(
      height: 70.h,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(5.w),
            decoration: BoxDecoration(
              color: Hp.ink,
              borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // FIX: withOpacity → withValues
                      Text(
                        _workoutTitle(routine.category),
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.5),
                          letterSpacing: 0.5,
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Text(
                        _workoutTitle(routine.routineName),
                        style: TextStyle(
                          fontSize: 19.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    padding: EdgeInsets.all(2.w),
                    // FIX: withOpacity → withValues
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      color: Colors.white,
                      size: 16.sp,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.all(5.w),
              itemCount: routine.exercises.length,
              itemBuilder: (ctx, idx) {
                final ex = routine.exercises[idx];
                return Padding(
                  padding: EdgeInsets.only(bottom: 2.h),
                  child: Row(
                    children: [
                      Container(
                        width: 11.w,
                        height: 11.w,
                        decoration: BoxDecoration(
                          color: Hp.fill,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${idx + 1}',
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w800,
                            color: Hp.ink,
                          ),
                        ),
                      ),
                      SizedBox(width: 3.5.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              // shownName drops the "Video Exercise Guide"
                              // tail the catalogue carries.
                              ex.shownName,
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                color: Hp.ink,
                              ),
                            ),
                            SizedBox(height: 0.3.h),
                            Text(
                              [
                                '${ex.sets} Sets × ${ex.reps}',
                                if (ex.muscleGroup != null &&
                                    ex.muscleGroup!.isNotEmpty)
                                  _muscleLabel(ex.muscleGroup!),
                                if (ex.weight > 0)
                                  ref.read(weightUnitProvider).withUnit(ex.weight),
                              ].join('  ·  '),
                              style: TextStyle(
                                fontSize: 12.sp,
                                color: Hp.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
