part of '../split_setup_wizard_screen.dart';

extension _PlanPreview on _SplitSetupWizardScreenState {
  Widget _buildWeekBreakdownRow(
    String day,
    String title,
    String sub,
    String time,
    bool isWork,
    Color bg,
    Color textCol,
  ) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(2.w),
            ),
            alignment: Alignment.center,
            child: Text(
              day.substring(0, 3),
              style: TextStyle(
                fontSize: 11.sp,
                fontWeight: FontWeight.w800,
                color: textCol,
              ),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w800,
                    // FIX: withOpacity → withValues
                    color: isWork
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.3),
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    style: TextStyle(
                      fontSize: 13.sp,
                      // FIX: withOpacity → withValues
                      color: isWork
                          ? Colors.white.withValues(alpha: 0.4)
                          : Colors.white.withValues(alpha: 0.2),
                    ),
                  ),
              ],
            ),
          ),
          if (time.isNotEmpty)
            Text(
              time,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w800,
                // FIX: withOpacity → withValues
                color: Colors.white.withValues(alpha: 0.4),
              ),
            ),
        ],
      ),
    );
  }

  // ─── Plan preview: a day's exercises, «ما بناسبني», «ليش هيك؟» ──────────────

  /// The exercises of an opened day, each with «ما بناسبني».
  Widget _previewDayExercises(RoutineModel r) {
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 13.w, bottom: 1.4.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final e in r.exercises)
            Padding(
              padding: EdgeInsets.only(bottom: 0.6.h),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.shownName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          '\u2066${e.sets} × ${e.reps}\u2069',
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            color: Colors.white.withValues(alpha: 0.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _previewSwap(r, e),
                    child: Text(
                      L.t('Not for me', 'ما بناسبني'),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.orange,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// «ما بناسبني» before the plan starts: the reason, a fitting alternative,
  /// and the swap saved into the plan — the same as "for good" from inside a
  /// workout (there is no "just today" here).
  Future<void> _previewSwap(RoutineModel r, RoutineExercise old) async {
    final choice = await askNotForMe(
      context,
      exerciseLabel: old.shownName,
      allowToday: false,
    );
    if (choice == null || !mounted) return;
    final picked =
        await ExerciseSwapSheet.show(context, old.name, reason: choice.reason);
    if (picked == null || !mounted || picked.name == old.name) return;
    final list = [...r.exercises];
    final at = list.indexWhere((e) => e.name == old.name);
    if (at < 0) return;
    list[at] = RoutineExercise(
      name: picked.name,
      sets: old.sets,
      reps: old.reps,
      weight: 0,
      restTime: old.restTime,
      note: old.note,
      muscleGroup: picked.targetMuscleGroup,
    );
    ref
        .read(msRoutinesProvider.notifier)
        .updateRoutine(r.id, r.copyWith(exercises: list));
    final me = ref.read(currentUserModelProvider).asData?.value;
    final uid = me?.uid ?? ref.read(authStateProvider).asData?.value?.uid;
    if (uid != null) {
      unawaited(rememberNotForMe(ref, uid, old.name, choice)
          .catchError((Object _) {}));
      final gymId = me?.gymId ?? '';
      if (choice.reason == NotForMe.missing && gymId.isNotEmpty) {
        unawaited(ref
            .read(gymMissingRepositoryProvider)
            .vote(gymId, uid, old.name)
            .catchError((Object _) {}));
      }
    }
    if (mounted) {
      AppSnackbar.success(
        context,
        L.t('Swapped — it won\'t come back in your plan',
            'تبدّل، وما رح يرجع بخطتك ✅'),
      );
    }
  }

  /// «ليش هيك؟» — a few lines on why this plan looks the way it does
  /// (plan_explainer.dart), from the same inputs the engine used.
  Widget _buildPlanWhy(List<RoutineModel> routines) {
    final setup = ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final profile = ref.watch(trainingProfileProvider);
    final plan = ref.watch(generatedPlanProvider);
    final health = ref.watch(healthScreenProvider).asData?.value;
    final prefs =
        ref.watch(exercisePrefsProvider).asData?.value ?? ExercisePrefs.empty;
    final now = DateTime.now();
    final ids = {
      for (final d in plan)
        if (!d.isRest && d.assignedRoutineId != null) d.assignedRoutineId!,
    };
    final days = [for (final r in routines) if (ids.contains(r.id)) r];
    final exs = [for (final r in days) ...r.exercises];
    final split = resolvedSplit(setup.splitType, setup.daysPerWeek);
    final lines = planReasons(PlanFacts(
      days: setup.daysPerWeek,
      split: split,
      goal: profile.normalizedGoal,
      level: WorkoutPlanEngine.normalizeLevel(setup.experienceLevel),
      weeklyHits: setup.splitType == 'custom'
          ? const {}
          : WorkoutPlanEngine.weeklyHitsForSplit(setup.daysPerWeek, split),
      sessionMinutes: setup.sessionMinutesOn(now),
      exercisesPerDay: days.isEmpty ? 0 : (exs.length / days.length).round(),
      reps: mostCommon(exs.map((e) => e.reps)) ?? '',
      restSeconds: mostCommon(exs.map((e) => e.restTime)) ?? 0,
      place: setup.placeOn(now),
      homeEquipment: setup.kitOn(now),
      injuries: [
        for (final id in health?.knownInjuryAreas ?? const <String>[])
          if (injuryById(id) case final t?) _isAr ? t.ar : t.en,
      ],
      painMovements: [
        for (final m in health?.painMovementsNow ?? const <String>[])
          if (painMovementById(m) case final pm?) _isAr ? pm.ar : pm.en,
      ],
      focusMuscles: [for (final m in setup.focusMuscles) _categoryLabel(m)],
      lowRecovery: profile.lowRecovery,
      excludedCount: prefs.excluded.length,
      introWeek: ref.watch(introWeekProvider).active,
    ));
    if (lines.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Hp.orange.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(4.5.w),
        border: Border.all(color: Hp.orange.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            AppGlyph(PhosphorIconsDuotone.lightbulb,
                color: Hp.orangeText, size: 18.sp),
            SizedBox(width: 2.w),
            Text(
              L.t('Why this plan?', 'ليش هيك؟'),
              style: TextStyle(
                fontSize: 15.5.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
          ]),
          SizedBox(height: 1.h),
          for (final l in lines)
            Padding(
              padding: EdgeInsets.only(bottom: 0.8.h),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: 0.9.h),
                    child: Container(
                      width: 1.4.w,
                      height: 1.4.w,
                      decoration: const BoxDecoration(
                        color: Hp.orange,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.4.w),
                  Expanded(
                    child: Text(
                      l,
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: Hp.inkSoft,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Text(
            L.t('Tap a day to see its exercises and swap any you don\'t want.',
                'اضغط على أي يوم لتشوف تمارينه وتبدّل اللي ما بناسبك.'),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: Hp.orangeText,
            ),
          ),
        ],
      ),
    );
  }

  // ─── AI Insight card ────────────────────────────────────────────────────────

  /// The days step's coach tip, written by NEXUS's own model from the
  /// player's goal, level and body. While it thinks the card says so; when
  /// the model is off or fails it falls back to the built-in sentence.
  Widget _buildDaysCoachTip(SplitSetupData setup) {
    final profile = ref.watch(trainingProfileProvider);
    final metrics = ref.watch(bodyMetricsProvider).asData?.value;
    final input = (
      goal: profile.normalizedGoal,
      level: WorkoutPlanEngine.normalizeLevel(setup.experienceLevel),
      gender: profile.gender,
      age: profile.age,
      weightKg: profile.weight.round(),
      heightCm: (metrics?.height ?? 0).round(),
      arabic: _isAr,
    );
    final tip = ref.watch(coachDaysTipProvider(input));
    final List<InlineSpan> body = tip.when(
      data: (text) => text != null
          ? [TextSpan(text: text)]
          : _fallbackDaysTip(),
      error: (_, _) => _fallbackDaysTip(),
      loading: () => [
        TextSpan(
          text: _isAr ? 'بيجهّز نصيحتك…' : 'writing your tip…',
          style: TextStyle(color: Hp.inkSoft.withValues(alpha: 0.6)),
        ),
      ],
    );
    return _buildAIInsight(body);
  }

  /// The sentence the card had before the model wrote it.
  List<InlineSpan> _fallbackDaysTip() => [
        TextSpan(
            text: _isAr
                ? 'لخسارة الدهون وبناء العضل، '
                : 'For fat loss + muscle gain, '),
        TextSpan(
          text: _isAr ? '4 أيام' : '4 days',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        TextSpan(
            text: _isAr
                ? ' هي الأمثل. حجم كافٍ مع وقت استشفاء مناسب.'
                : ' is optimal. Enough volume with proper recovery time.'),
      ];

  Widget _buildAIInsight(List<InlineSpan> body) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Hp.orange.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(4.5.w),
        border: Border.all(
          color: Hp.orange.withValues(alpha: 0.25),
          width: 0.5,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The app icon — its white mark on a tile in the new indigo, so
          // the coach speaks as the app (as the AI chat's avatar does).
          Container(
            width: 7.w,
            height: 7.w,
            padding: EdgeInsets.all(1.6.w),
            decoration: BoxDecoration(
              color: Hp.orange,
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: Image.asset(
              'assets/images/nexus_logo_white.png',
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Image.asset(
                'assets/images/nexus_logo.png',
                fit: BoxFit.contain,
                color: Colors.white,
              ),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: RichText(
              text: TextSpan(
                // FIX: removed hardcoded fontFamily: 'Inter'
                style: TextStyle(
                  fontSize: 14.sp,
                  // Was #0C447C — navy, only legible on the blue card this
                  // panel used to be. On the orange wash it has to be ink.
                  color: Hp.inkSoft,
                  height: 1.55,
                ),
                children: [
                  TextSpan(
                    text: _isAr ? 'المدرب الذكي: ' : 'AI Coach: ',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  ...body,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Bottom CTA ─────────────────────────────────────────────────────────────
}
