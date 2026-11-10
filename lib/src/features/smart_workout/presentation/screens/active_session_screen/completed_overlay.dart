part of '../active_session_screen.dart';

extension _CompletedOverlay on _ActiveSessionScreenState {
  void _showWorkoutCompletedOverlay(BuildContext context) {
    // Everything the two buttons do, in one place — the close icon and the
    // primary button were running identical five-line bodies.
    // The player's answer to "how was it?" (1 easy … 4 too hard, null = not
    // answered) and any exercise that hurt. Sent when they leave the dialog,
    // whichever way they leave it.
    int? rating;
    // Exercises stopped for pain during the session come pre-ticked.
    final pain = <String>{..._painStopped};
    var painOpen = pain.isNotEmpty;
    // Where it hurt (a PainRegion id), asked only on the player's own plan.
    String? painRegion;

    void leave(BuildContext ctx) {
      final saved = _savedSessionId;
      if (saved != null) {
        final r = rating;
        final p = pain.toList();
        saved.then((id) {
          if (id != null) {
            ref
                .read(workoutHistoryProvider.notifier)
                .saveFeedback(id, rating: r, painExercises: p);
          }
        });
      }
      // The player's own plan: an exercise that hurt leaves it (the next
      // best one takes its place), and the sore area is rested for two
      // weeks. A coach's plan stays the coach's call — they are told.
      final uid = ref.read(authStateProvider).asData?.value?.uid;
      if (!_isCoachSession && uid != null && pain.isNotEmpty) {
        final prefs = ref.read(exercisePrefsRepositoryProvider);
        final region = painRegion ?? '';
        for (final name in pain) {
          unawaited(prefs
              .exclude(uid, name, reason: ExcludeReason.pain, region: region)
              .catchError((Object _) {}));
        }
        if (region.isNotEmpty) {
          unawaited(prefs.avoidRegion(uid, region).catchError((Object _) {}));
        }
      }
      Navigator.pop(ctx);
      if (widget.aiTrackingDay != null) {
        _reviewAiTrackingSession(rating, pain.toList());
        // Back to the AI tracking page it was started from.
        Navigator.of(context).pop();
      } else {
        context.go('/dashboard');
      }
      // The workout is over, so lift the mid-workout ad suppression before
      // asking for the ad — otherwise this call is silently dropped.
      AdManager().adsSuppressed = false;
      final currentUser = ref.read(currentUserModelProvider).asData?.value;
      AdManager().showInterstitialIfAppropriate(currentUser);
    }

    final isComplete = _completedSets >= _totalSets;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.all(6.w),
        child: SingleChildScrollView(
        child: Container(
          padding: EdgeInsets.fromLTRB(6.w, 3.h, 6.w, 4.h),
          decoration: BoxDecoration(
            // White, like every other sheet in the redesign. The dark slab was
            // the last surface still styled like the old theme.
            color: Colors.white,
            borderRadius: BorderRadius.circular(7.w),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: GestureDetector(
                  onTap: () => leave(ctx),
                  child: Container(
                    width: 9.w,
                    height: 9.w,
                    decoration: const BoxDecoration(
                      color: Hp.fill,
                      shape: BoxShape.circle,
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      color: Hp.inkSoft,
                      size: 15.sp,
                    ),
                  ),
                ),
              ),

              // Green for a finished workout, brand orange for a partial save.
              // Green is this app's "done" colour everywhere else, so using it
              // on a 4-of-21 session would contradict the sentence beneath it.
              //
              // The confetti follows the same rule, and that rule is the whole
              // point: a burst fires ONLY when the player actually finished.
              // Celebrating 4 sets of 21 the same way as 21 of 21 would make
              // the celebration worthless on the day it is earned — and this
              // dialog already refuses to call that "completed" in words, so
              // it must not say otherwise in motion.
              Builder(
                builder: (context) {
                  final badge = Container(
                    width: 22.w,
                    height: 22.w,
                    decoration: BoxDecoration(
                      color: isComplete
                          ? Hp.good.withValues(alpha: 0.12)
                          : Hp.orange.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Container(
                      width: 15.w,
                      height: 15.w,
                      decoration: BoxDecoration(
                        color:
                            isComplete ? Hp.good : Hp.orange,
                        shape: BoxShape.circle,
                      ),
                      child: AppGlyph(
                        isComplete
                            ? PhosphorIconsDuotone.check
                            : PhosphorIconsDuotone.bookmarkSimple,
                        color: isComplete ? Colors.white : Hp.onOrange,
                        size: 30.sp,
                      ),
                    ),
                  );

                  if (!isComplete) return badge;

                  // Room for the particles to travel into. Without the extra
                  // box they would be clipped to the badge's own bounds and
                  // the burst would look like a shiver.
                  return SizedBox(
                    width: 44.w,
                    height: 44.w,
                    child: Center(
                      child: CelebrationBurst(child: badge),
                    ),
                  );
                },
              ),
              SizedBox(height: 3.h),

              Text(
                // Honest headline: only call it "completed" when the player
                // actually did (nearly) all the sets. Finishing early with a
                // few sets logged shows "progress saved" instead of a full
                // celebration — 3/15 used to say "Workout completed!".
                (isComplete ? 'workout_completed' : 'workout_progress_saved')
                    .tr(context),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 23.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.ink,
                  letterSpacing: -0.5,
                  height: 1.2,
                ),
              ),
              SizedBox(height: 1.2.h),
              Text(
                isComplete
                    ? '${'sets_finished_great_job_1'.tr(context)}$_completedSets${'sets_finished_great_job_2'.tr(context)}$_totalSets${'sets_finished_great_job_3'.tr(context)}'
                    : '${'sets_saved_partial_1'.tr(context)}$_completedSets${'sets_saved_partial_2'.tr(context)}$_totalSets${'sets_saved_partial_3'.tr(context)}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                  color: Hp.muted,
                  height: 1.5,
                ),
              ),
              SizedBox(height: 2.6.h),

              // Sets logged, as a figure rather than only inside a sentence.
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: 1.8.h),
                decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(4.5.w),
                ),
                child: Column(
                  children: [
                    Text.rich(
                      TextSpan(
                        text: '$_completedSets',
                        style: TextStyle(
                          fontSize: 24.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                          letterSpacing: -0.8,
                        ),
                        children: [
                          TextSpan(
                            text: ' / $_totalSets',
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w700,
                              color: Hp.muted,
                              letterSpacing: 0,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 0.2.h),
                    Text(
                      'sets'.tr(context),
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w700,
                        color: Hp.muted,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 2.4.h),

              // ── How was it? ───────────────────────────────────────────
              // One tap, skippable. It is what lets the plan adapt: easy
              // sessions suggest more, too-hard ones suggest less.
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  L.t('How was this workout?', 'كيف كان التمرين؟'),
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
              ),
              SizedBox(height: 1.h),
              Row(
                children: [
                  for (final o in <(int, String, String)>[
                    (1, L.t('Easy', 'سهل'), '😌'),
                    (2, L.t('Just right', 'مناسب'), '👍'),
                    (3, L.t('Hard', 'صعب'), '😤'),
                    (4, L.t('Too hard', 'صعب كثير'), '🥵'),
                  ]) ...[
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setDialog(
                          () => rating = rating == o.$1 ? null : o.$1,
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: EdgeInsets.symmetric(vertical: 1.h),
                          decoration: BoxDecoration(
                            color: rating == o.$1 ? Hp.ink : Hp.fill,
                            borderRadius: BorderRadius.circular(3.w),
                          ),
                          child: Column(
                            children: [
                              AppGlyph.emoji(o.$3, size: 18.sp, onDark: rating == o.$1),
                              SizedBox(height: 0.3.h),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  o.$2,
                                  style: TextStyle(
                                    fontSize: 11.5.sp,
                                    fontWeight: FontWeight.w800,
                                    color: rating == o.$1
                                        ? Colors.white
                                        : Hp.inkSoft,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (o.$1 != 4) SizedBox(width: 1.6.w),
                  ],
                ],
              ),
              SizedBox(height: 1.4.h),

              // ── Pain ─────────────────────────────────────────────────────
              // Not a diagnosis. It tells the coach, and keeps the automatic
              // suggestions away from that exercise.
              GestureDetector(
                onTap: () => setDialog(() => painOpen = !painOpen),
                child: Row(
                  children: [
                    AppGlyph(
                      painOpen
                          ? PhosphorIconsDuotone.caretUp
                          : PhosphorIconsDuotone.bandaids,
                      size: 16.sp,
                      color: pain.isEmpty ? Hp.muted : Hp.danger,
                    ),
                    SizedBox(width: 1.6.w),
                    Expanded(
                      child: Text(
                        pain.isEmpty
                            ? L.t('Felt pain in an exercise?',
                                'حسّيت بألم بتمرين؟')
                            : L.t('Pain in ${pain.length} exercise(s)',
                                'ألم بـ ${pain.length} تمرين'),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w800,
                          color: pain.isEmpty ? Hp.muted : Hp.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (painOpen) ...[
                SizedBox(height: 1.h),
                Wrap(
                  spacing: 1.6.w,
                  runSpacing: 0.8.h,
                  children: [
                    for (final ex in _exercises)
                      GestureDetector(
                        onTap: () => setDialog(() {
                          if (!pain.remove(ex.name)) pain.add(ex.name);
                        }),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 2.8.w,
                            vertical: 0.7.h,
                          ),
                          decoration: BoxDecoration(
                            color: pain.contains(ex.name)
                                ? Hp.dangerBg
                                : Hp.fill,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: pain.contains(ex.name)
                                  ? Hp.danger
                                  : Colors.transparent,
                            ),
                          ),
                          child: Text(
                            ex.shownName,
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                              color: pain.contains(ex.name)
                                  ? Hp.danger
                                  : Hp.inkSoft,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                // Own plan: where did it hurt? Picking an area also rests
                // the movements that load it for two weeks.
                if (!_isCoachSession && pain.isNotEmpty) ...[
                  SizedBox(height: 1.2.h),
                  Text(
                    L.t('Where did it hurt?', 'وين حسّيت الألم؟'),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 0.8.h),
                  Wrap(
                    spacing: 1.6.w,
                    runSpacing: 0.8.h,
                    children: [
                      for (final r in [
                        ...kPainRegions.map((x) => (x.id, L.t(x.en, x.ar))),
                        ('', L.t('Not sure', 'مش متأكد')),
                      ])
                        GestureDetector(
                          onTap: () => setDialog(() => painRegion =
                              (painRegion ?? '-') == r.$1 ? null : r.$1),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.8.w,
                              vertical: 0.7.h,
                            ),
                            decoration: BoxDecoration(
                              color: painRegion == r.$1 ? Hp.ink : Hp.fill,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              r.$2,
                              style: TextStyle(
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w700,
                                color: painRegion == r.$1
                                    ? Colors.white
                                    : Hp.inkSoft,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                SizedBox(height: 0.8.h),
                Text(
                  _isCoachSession
                      ? L.t(
                          'Your coach will be told. If the pain is sharp or lasts, see a doctor.',
                          'رح يوصل لمدربك. إذا الألم قوي أو مستمر راجع طبيب.',
                        )
                      : L.t(
                          'We\'ll take it out of your plan and put the next best exercise in its place. If you pick the area, we keep its exercises out for 2 weeks. You can bring them back in Settings. If the pain is sharp or lasts, see a doctor.',
                          'رح نشيله من خطتك ونحط بداله أقرب تمرين. وإذا اخترت المنطقة، منبعّد تماريّنها أسبوعين. بترجّعهم من الإعدادات. إذا الألم قوي أو مستمر راجع طبيب.',
                        ),
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.muted,
                    height: 1.4,
                  ),
                ),
              ],
              SizedBox(height: 2.4.h),

              // «بطاقة إنجاز» — a PR or a workout milestone in this session.
              if (_achievements.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(3.5.w),
                  decoration: BoxDecoration(
                    color: Hp.orangeBg,
                    borderRadius: BorderRadius.circular(4.w),
                  ),
                  child: Column(
                    children: [
                      AppGlyph.emoji(_achievements.first.emoji, size: 26),
                      SizedBox(height: 0.6.h),
                      Text(
                        _achievements.first.headline(ar: L.isAr),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                        ),
                      ),
                      SizedBox(height: 1.h),
                      OutlinedButton.icon(
                        onPressed: () =>
                            openAchievementCard(ctx, _achievements.first),
                        icon: const AppGlyph(PhosphorIconsDuotone.export),
                        label: Text(
                          L.t('Make an achievement card',
                              'أنشئ بطاقة إنجاز'),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Hp.orangeText,
                          side: const BorderSide(color: Hp.orangeText),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 1.6.h),
              ],

              SizedBox(
                width: double.infinity,
                height: 6.5.h,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  onPressed: () => leave(ctx),
                  child: Text(
                    // Was 'back_to_dashboard'.tr(context) — a key that exists
                    // nowhere in app_localizations, so the button literally
                    // rendered the string "back_to_dashboard". Inlined via L.t,
                    // which cannot silently fall through to its own key.
                    L.t('Back to dashboard', 'العودة للوحة'),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.onOrange,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        ),
        ),
      ),
    );
  }
}
