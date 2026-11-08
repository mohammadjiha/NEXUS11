part of '../ai_tracking_screen.dart';

extension _AiTrackingScreenStateSuggestionCard on _AiTrackingScreenState {
  Widget _suggestionCard(BuildContext context, AiTrackingAnalysis analysis,
      AiSuggestion suggestion) {
    final user = ref.read(authStateProvider).asData?.value;

    final applying = _applyingSuggestionId == suggestion.id;

    Future<void> respond(bool accept) async {
      if (user == null || _applyingSuggestionId != null) return;
      final service = ref.read(aiTrackingServiceProvider);
      if (accept) {
        _rebuild(() => _applyingSuggestionId = suggestion.id);
        final ok = await service.acceptSuggestion(
          uid: user.uid,
          analysis: analysis,
          suggestion: suggestion,
          seedPlan: ref.read(followedWeeklyPlanProvider),
          languageCode: Localizations.localeOf(context).languageCode,
        );
        if (!mounted || !context.mounted) return;
        _rebuild(() => _applyingSuggestionId = null);
        final msg = !ok
            ? 'ai_apply_failed'
            : suggestion.type == 'nutrition'
                ? 'ai_suggestion_applied_meals'
                : 'ai_suggestion_applied';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg.tr(context))),
        );
      } else {
        await service.rejectSuggestion(
            uid: user.uid, analysis: analysis, suggestion: suggestion);
      }
    }

    final typeIcon = suggestion.type == 'exercise_swap'
        ? PhosphorIconsDuotone.arrowsLeftRight
        : suggestion.type == 'nutrition'
            ? PhosphorIconsDuotone.forkKnife
            : PhosphorIconsDuotone.slidersHorizontal;

    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.all(4.w),
      decoration: _cardDeco,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _iconTile(typeIcon, Hp.orange, Hp.orangeBg),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _content(
                      suggestion.title,
                      TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                        height: 1.3,
                      ),
                    ),
                    SizedBox(height: 0.5.h),
                    _content(
                      suggestion.reason,
                      TextStyle(
                        fontSize: 12.5.sp,
                        color: Hp.muted,
                        height: 1.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (suggestion.advice != null &&
                        suggestion.advice!.isNotEmpty) ...[
                      SizedBox(height: 1.h),
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(3.w),
                        decoration: BoxDecoration(
                          color: Hp.fill,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        child: _content(
                          suggestion.advice!,
                          TextStyle(
                            fontSize: 12.5.sp,
                            color: Hp.inkSoft,
                            height: 1.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    if (suggestion.type == 'exercise_swap' &&
                        suggestion.newExercise != null) ...[
                      SizedBox(height: 1.h),
                      Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 3.w, vertical: 0.8.h),
                        decoration: BoxDecoration(
                          color: Hp.orangeBg,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        child: Text(
                          // Exercise names are English in the data, so
                          // this line reads left to right whatever the app
                          // language is.
                          '${suggestion.oldExerciseName ?? ''} → '
                          '${suggestion.newExercise!.name} '
                          '(${suggestion.newExercise!.sets}x${suggestion.newExercise!.reps})',
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            color: Hp.orangeText,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (suggestion.day != null) ...[
                        SizedBox(height: 0.5.h),
                        Text(
                          _AiTrackingScreenState._dayName(suggestion.day!),
                          style: TextStyle(
                            fontSize: 11.5.sp,
                            color: Hp.muted,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.6.h),
          if (suggestion.isPending)
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: applying ? null : () => respond(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Hp.orange,
                      foregroundColor: Hp.onOrange,
                      elevation: 0,
                      padding: EdgeInsets.symmetric(vertical: 1.4.h),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99)),
                    ),
                    child: applying
                        ? SizedBox(
                            width: 4.5.w,
                            height: 4.5.w,
                            child: const CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : Text(
                            'ai_accept'.tr(context),
                            style: TextStyle(
                                fontSize: 13.sp, fontWeight: FontWeight.w800),
                          ),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: TextButton(
                    onPressed: applying ? null : () => respond(false),
                    style: TextButton.styleFrom(
                      foregroundColor: Hp.inkSoft,
                      backgroundColor: Hp.fill,
                      padding: EdgeInsets.symmetric(vertical: 1.4.h),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99)),
                    ),
                    child: Text(
                      'ai_reject'.tr(context),
                      style: TextStyle(
                          fontSize: 13.sp, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            )
          else
            Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.7.h),
              decoration: BoxDecoration(
                color: suggestion.isAccepted ? Hp.goodBg : Hp.fill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppGlyph(
                    suggestion.isAccepted
                        ? PhosphorIconsDuotone.checkCircle
                        : PhosphorIconsDuotone.x,
                    size: 13.sp,
                    color: suggestion.isAccepted ? Hp.goodText : Hp.muted,
                  ),
                  SizedBox(width: 1.5.w),
                  Text(
                    (suggestion.isAccepted ? 'ai_accepted' : 'ai_rejected')
                        .tr(context),
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w800,
                      color: suggestion.isAccepted ? Hp.goodText : Hp.muted,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ── AI plan + in-page player ────────────────────────────────────────────────

  /// «ولّد خطة AI»: NEXUS's own model builds the week from the player's
  /// training profile (ai_model_plan.dart). What the app doesn't know, it
  /// asks for first.
  Future<void> _generatePlan() async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null || _generatingPlan) return;
    _rebuild(() => _generatingPlan = true);
    final builder = ref.read(aiModelPlanBuilderProvider);
    AiPlanAnswers? answers;
    try {
      final asks = await builder.missing();
      if (!mounted) return;
      if (asks.isNotEmpty) {
        answers = await showAiPlanInputsSheet(context, asks);
        if (answers == null) return; // closed: nothing to build
      }
      final status = await builder.build(answers: answers);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (status) {
            AiModelPlanStatus.ok => 'ai_plan_generated'.tr(context),
            AiModelPlanStatus.needsInput => L.t(
                'A few details are still missing — try again.',
                'لسا في معلومات ناقصة، جرّب كمان مرة.'),
            AiModelPlanStatus.failed => 'ai_generation_failed'.tr(context),
          }),
        ),
      );
    } finally {
      if (mounted) _rebuild(() => _generatingPlan = false);
    }
  }

  Future<void> _generateMeals() async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null || _generatingMeals) return;
    _rebuild(() => _generatingMeals = true);
    final lang = Localizations.localeOf(context).languageCode;
    final ok = await ref
        .read(aiTrackingServiceProvider)
        .generateMealPlan(user.uid, languageCode: lang);
    if (!mounted) return;
    _rebuild(() => _generatingMeals = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(
              (ok ? 'ai_meals_generated' : 'ai_generation_failed')
                  .tr(context))),
    );
  }

  Widget _generateChip(BuildContext context,
      {required bool busy, required VoidCallback onTap, required String label}) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.7.h),
        decoration: BoxDecoration(
          color: _AiTrackingScreenState._accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            busy
                ? SizedBox(
                    width: 3.5.w,
                    height: 3.5.w,
                    child: const CircularProgressIndicator(
                        strokeWidth: 2, color: _AiTrackingScreenState._accent),
                  )
                : const AppGlyph(PhosphorIconsDuotone.sparkle,
                    color: _AiTrackingScreenState._accent, size: 15),
            SizedBox(width: 1.5.w),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
                color: _AiTrackingScreenState._accent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _generatePlanButton(BuildContext context) => _generateChip(
        context,
        busy: _generatingPlan,
        onTap: _generatePlan,
        label: 'ai_generate_plan'.tr(context),
      );

  Widget _generateMealsButton(BuildContext context) => _generateChip(
        context,
        busy: _generatingMeals,
        onTap: _generateMeals,
        label: 'ai_generate_meals'.tr(context),
      );

  Widget _aiPlanSection(BuildContext context) {
    final planAsync = ref.watch(aiPlanProvider);
    final plan = planAsync.asData?.value ?? const AiPlan();

    if (plan.isEmpty) {
      return Container(
        padding: EdgeInsets.all(5.w),
        decoration: _cardDeco,
        child: Row(
          children: [
            const AppGlyph(PhosphorIconsDuotone.calendar, color: _AiTrackingScreenState._gray),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                'ai_plan_empty'.tr(context),
                style: TextStyle(
                  fontSize: 13.sp,
                  color: _AiTrackingScreenState._gray,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final days = _AiTrackingScreenState._dayOrder.where(plan.days.containsKey).toList();

    // Only TODAY's workout is playable, and only ONCE per day — no doubles.
    final now = DateTime.now();
    final todayCode = _AiTrackingScreenState._dayOrder[now.weekday - 1];
    final todayKey = AiTrackingRepository.dateKey(now);
    final sessions = ref.watch(recentAiSessionsProvider).asData?.value ?? const [];
    final trainedToday = sessions.any((s) =>
        (s['timestampIso'] as String?)?.startsWith(todayKey) ?? false);

    return Column(
      children: days.map((day) {
        final routine = plan.days[day]!;
        final isToday = day == todayCode;
        return Container(
          margin: EdgeInsets.only(bottom: 1.5.h),
          padding: EdgeInsets.all(4.w),
          decoration: _cardDeco,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 2.5.w, vertical: 0.5.h),
                    decoration: BoxDecoration(
                      color: isToday ? _AiTrackingScreenState._accent : Hp.orangeBg,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      _AiTrackingScreenState._dayName(day),
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w800,
                        color: isToday ? Hp.onOrange : _AiTrackingScreenState._accent,
                      ),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: _content(
                      routine.routineName,
                      TextStyle(
                        fontSize: 14.5.sp,
                        fontWeight: FontWeight.w800,
                        color: _AiTrackingScreenState._ink,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.h),
              Text(
                routine.exercises
                    .map((e) => '${e.name} ${e.sets}x${e.reps}')
                    .join(' · '),
                textDirection: _AiTrackingScreenState._dirOf(routine.exercises
                    .map((e) => e.name)
                    .join(' ')),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: _AiTrackingScreenState._gray,
                  height: 1.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(height: 1.5.h),
              SizedBox(
                width: double.infinity,
                child: !isToday
                    ? Container(
                        padding: EdgeInsets.symmetric(vertical: 1.3.h),
                        decoration: BoxDecoration(
                          color: Hp.fill,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AppGlyph(PhosphorIconsDuotone.lockKey,
                                color: _AiTrackingScreenState._gray, size: 16.sp),
                            SizedBox(width: 2.w),
                            Text(
                              'ai_not_today'.tr(context),
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w700,
                                color: _AiTrackingScreenState._gray,
                              ),
                            ),
                          ],
                        ),
                      )
                    : trainedToday
                        ? Container(
                            padding: EdgeInsets.symmetric(vertical: 1.3.h),
                            decoration: BoxDecoration(
                              color: Hp.goodBg,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AppGlyph(PhosphorIconsDuotone.checkCircle,
                                    color: Hp.goodText, size: 16.sp),
                                SizedBox(width: 2.w),
                                Text(
                                  'ai_done_today'.tr(context),
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w700,
                                    color: Hp.goodText,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : ElevatedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  // The app's own workout screen: video,
                                  // how-to, rest timer, last week's numbers.
                                  builder: (_) => ActiveSessionScreen(
                                    routine: routine,
                                    aiTrackingDay: day,
                                  ),
                                ),
                              );
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _AiTrackingScreenState._accent,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(99)),
                              padding: EdgeInsets.symmetric(vertical: 1.5.h),
                            ),
                            icon: const AppGlyph(PhosphorIconsDuotone.play),
                            label: Text(
                              'ai_start_workout'.tr(context),
                              style: TextStyle(
                                  fontSize: 13.5.sp,
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  // ── AI meal schedule (ticked inside this page ONLY) ─────────────────────────
}
