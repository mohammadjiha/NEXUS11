part of '../coach_player_detail_screen.dart';

class _CoachPlanTab extends ConsumerStatefulWidget {
  final UserModel player;
  const _CoachPlanTab({required this.player});

  @override
  ConsumerState<_CoachPlanTab> createState() => _CoachPlanTabState();
}

class _CoachPlanTabState extends ConsumerState<_CoachPlanTab> {
  bool _savingTemplate = false;

  @override
  Widget build(BuildContext context) {
    final setupAsync = ref.watch(playerSplitSetupProvider(widget.player.uid));
    final planAsync = ref.watch(playerGeneratedPlanProvider(widget.player.uid));

    return setupAsync.when(
      data: (setup) => _buildContent(context, setup, planAsync),
      loading: () => const Padding(
        padding: EdgeInsets.all(32),
        child: Center(
          child: CircularProgressIndicator(color: Hp.ink),
        ),
      ),
      error: (e, _) => Center(
        child: Text(
          'error_with_detail'.trP(context, {'e': e}),
          style: const TextStyle(color: Colors.red),
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    SplitSetupData setup,
    AsyncValue<List<WorkoutDay>> planAsync,
  ) {
    final name =
        '${widget.player.firstName ?? ''} ${widget.player.lastName ?? ''}'
            .trim();
    final hasPlan = setup.splitType.isNotEmpty;
    final coachPlan = ref
        .watch(playerCoachPlanProvider(widget.player.uid))
        .asData
        ?.value;
    final planPrefs =
        ref.watch(playerPlanSourceProvider(widget.player.uid)).asData?.value ??
        const PlanPrefs();
    final hasCoachWorkout = coachPlan?.isNotEmpty ?? false;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 2.h),

          // ── Header ────────────────────────────────────────────────────────
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                hasPlan
                    ? 'active_training_plan_label'.tr(context)
                    : 'no_plan_set_label'.tr(context),
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
              GestureDetector(
                onTap: () => _showEditSheet(context, setup),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: Hp.orange,
                    borderRadius: NxRadius.pillAll,
                  ),
                  child: Row(
                    children: [
                      AppGlyph(
                        hasPlan ? PhosphorIconsDuotone.pencilSimple : PhosphorIconsDuotone.plus,
                        color: Hp.onOrange,
                        size: 14.sp,
                      ),
                      SizedBox(width: 1.5.w),
                      Text(
                        hasPlan
                            ? 'edit_plan_label'.tr(context)
                            : 'set_plan_label'.tr(context),
                        style: TextStyle(
                          color: Hp.onOrange,
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          SizedBox(height: 2.h),

          _buildGroupTemplateActions(coachPlan, hasCoachWorkout, planPrefs),

          SizedBox(height: 2.h),

          if (!hasPlan) ...[
            // ── No Plan Placeholder ────────────────────────────────────────
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: 6.h),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(4.w),
                border: Border.all(color: Hp.line),
              ),
              child: Column(
                children: [
                  AppGlyph.emoji('📋', size: 36.sp),
                  SizedBox(height: 1.h),
                  Text(
                    'no_training_plan_assigned'.tr(context),
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    'tap_set_plan_for_name'.trP(context, {'name': name}),
                    style: TextStyle(fontSize: 13.sp, color: Colors.grey[500]),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ] else ...[
            // ── Plan Config Card ───────────────────────────────────────────
            Container(
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: Hp.ink,
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: Column(
                children: [
                  _configRow(
                    'split_label'.tr(context),
                    splitTypeDisplayLabel(context, setup.splitType),
                    PhosphorIconsDuotone.barbell,
                  ),
                  Divider(
                    color: Colors.white.withValues(alpha: 0.08),
                    height: 2.5.h,
                  ),
                  _configRow(
                    'days_per_week_label'.tr(context),
                    'n_days'.trP(context, {'n': setup.daysPerWeek}),
                    PhosphorIconsDuotone.calendarBlank,
                  ),
                  Divider(
                    color: Colors.white.withValues(alpha: 0.08),
                    height: 2.5.h,
                  ),
                  _configRow(
                    'training_days_label'.tr(context),
                    setup.trainingDays.join(' · '),
                    PhosphorIconsDuotone.calendarCheck,
                  ),
                  Divider(
                    color: Colors.white.withValues(alpha: 0.08),
                    height: 2.5.h,
                  ),
                  _configRow(
                    'start_date_label'.tr(context),
                    setup.planStartDate != null
                        ? DateFormat('MMM d, yyyy').format(setup.planStartDate!)
                        : 'today'.tr(context),
                    PhosphorIconsDuotone.play,
                  ),
                ],
              ),
            ),

            SizedBox(height: 3.h),

            // ── Weekly Schedule ────────────────────────────────────────────
            Text(
              'weekly_schedule_label'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 1.5.h),

            planAsync.when(
              data: (plan) => _buildWeekStrip(plan),
              loading: () => const SkeletonListPage(count: 5),
              error: (_, _) => const SizedBox(),
            ),

            SizedBox(height: 3.h),

            // ── Coach Workouts (assign exercises per day) ───────────────────
            Text(
              'coach_workouts_label'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              'Assign the exact exercises this player trains each day.',
              style: TextStyle(fontSize: 13.sp, color: Hp.muted),
            ),
            SizedBox(height: 1.5.h),
            ...setup.trainingDays.map(
              (day) => _coachDayRow(context, day, setup),
            ),
          ],

          SizedBox(height: 6.h),
        ],
      ),
    );
  }

  Widget _buildGroupTemplateActions(
    CoachPlan? coachPlan,
    bool canSave,
    PlanPrefs planPrefs,
  ) {
    return Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.5.w),
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(
                  color: Hp.ink,
                  borderRadius: BorderRadius.circular(2.5.w),
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.usersThree,
                  color: Colors.white,
                  size: 17.sp,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('Group templates', 'قوالب جماعية'),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.2.h),
                    Text(
                      L.t("Save the player's plan as a template, then send it to a group of players.", 'احفظ جدول اللاعب كقالب، ثم أرسله لمجموعة لاعبين.'),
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
          SizedBox(height: 1.5.h),
          Row(
            children: [
              Expanded(
                child: _groupActionButton(
                  icon: PhosphorIconsDuotone.bookmarkSimple,
                  label: _savingTemplate ? L.t('Saving...', 'جار الحفظ...') : L.t('Save as template', 'حفظ كقالب'),
                  enabled: canSave && !_savingTemplate,
                  onTap: () => _showSaveTemplateSheet(coachPlan!),
                ),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: _groupActionButton(
                  icon: PhosphorIconsDuotone.paperPlaneRight,
                  label: L.t('Send to a group', 'إرسال لمجموعة'),
                  enabled: true,
                  onTap: _showPushTemplateSheet,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          _groupActionButton(
            icon: planPrefs.lockedByCoach
                ? PhosphorIconsDuotone.lockOpen
                : PhosphorIconsDuotone.lock,
            label: planPrefs.lockedByCoach
                ? L.t('Let the player edit', 'السماح للاعب بالتعديل')
                : L.t("Lock the player to the coach's plan", 'قفل اللاعب على خطة المدرب'),
            enabled: canSave,
            onTap: () => _setPlayerCoachLock(!planPrefs.lockedByCoach),
          ),
        ],
      ),
    );
  }

  Widget _groupActionButton({
    required DuoIcon icon,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.3.h),
        decoration: BoxDecoration(
          color: enabled ? Hp.ink : Hp.fill,
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppGlyph(
              icon,
              color: enabled ? Colors.white : Hp.muted,
              size: 15.sp,
            ),
            SizedBox(width: 1.5.w),
            Text(
              label,
              style: TextStyle(
                color: enabled ? Colors.white : Hp.muted,
                fontSize: 12.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _coachDayRow(BuildContext context, String day, SplitSetupData setup) {
    final coachPlan = ref
        .watch(playerCoachPlanProvider(widget.player.uid))
        .asData
        ?.value;
    final routine = coachPlan?.routineFor(day);
    final hasWorkout = routine != null;
    final count = routine?.exercises.length ?? 0;

    // Restriction: lock a day once its most recent scheduled occurrence has
    // passed, or once the player has logged today's session — but occurrences
    // are computed relative to the plan's own Start Date (not just "today"),
    // so if the plan hasn't started yet nothing is locked at all. (Previously
    // this used the calendar Mon-Sun week regardless of Start Date, which
    // could mark a day "already done today" even while the plan's Start Date
    // was still weeks in the future.)
    const weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final rawStart = setup.planStartDate ?? today;
    final planStart = DateTime(rawStart.year, rawStart.month, rawStart.day);
    final startIndex = planStart.weekday - 1; // 0=MON
    final targetIndex = weekdays.indexOf(day);
    final rawOffset = targetIndex - startIndex;
    // Dart's % already returns a NON-NEGATIVE remainder for a positive
    // divisor (-4 % 7 == 3), unlike C/Java. The old `rawOffset % 7 + 7`
    // double-shifted, so any weekday BEFORE the plan's start weekday showed a
    // date one week too far (e.g. start SAT Jul 11 → TUE showed Jul 21
    // instead of Jul 14) — dates looked scrambled for coach and player.
    final dayOffset = rawOffset % 7;

    // The calendar date this row refers to: if the plan hasn't started yet,
    // its first occurrence on/after Start Date; otherwise the occurrence
    // within the current 7-day cycle (could be past, today, or upcoming).
    final DateTime occurrence;
    if (today.isBefore(planStart)) {
      occurrence = planStart.add(Duration(days: dayOffset));
    } else {
      final daysSinceStart = today.difference(planStart).inDays;
      final cycleStart = planStart.add(
        Duration(days: (daysSinceStart ~/ 7) * 7),
      );
      occurrence = cycleStart.add(Duration(days: dayOffset));
    }
    final isPastDay = occurrence.isBefore(today);
    final isToday = occurrence.isAtSameMomentAs(today);

    final history =
        ref
            .watch(playerWorkoutHistoryProvider(widget.player.uid))
            .asData
            ?.value ??
        const [];
    // Locale-safe: compares via timestampIso, not the player-locale string.
    final completedToday =
        isToday && history.any((s) => s.isOnLocalDate(today));

    final isLocked = isPastDay || completedToday;

    return GestureDetector(
      // The coach plan is a RECURRING weekly template — editing a day changes
      // it for every future occurrence, so the coach must be able to edit ANY
      // day at any time (even one that already passed this week). The old
      // "past day / done today" lock blocked the editor from even opening,
      // which is why edits looked like they "didn't save". Editing here never
      // rewrites the player's logged history (that lives in workoutHistory).
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                CoachWorkoutBuilderScreen(player: widget.player, dayName: day),
          ),
        );
      },
      child: Container(
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
        decoration: BoxDecoration(
          color: isLocked ? Hp.fill : Colors.white,
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: Hp.line),
        ),
        child: Row(
          children: [
            Container(
              width: 12.w,
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(vertical: 0.6.h),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    day,
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: isLocked
                          ? Hp.muted
                          : Hp.ink,
                    ),
                  ),
                  SizedBox(height: 0.2.h),
                  Text(
                    DateFormat('MMM d').format(occurrence),
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w600,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                isLocked
                    ? (completedToday
                          ? 'workout_done_today_locked'.tr(context)
                          : 'time_passed_locked'.tr(context))
                    : (hasWorkout
                          ? 'exercises_assigned_count'.trP(context, {
                              'count': count,
                            })
                          : 'no_coach_workout_tap_to_add'.tr(context)),
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w600,
                  color: isLocked || !hasWorkout
                      ? Hp.muted
                      : Hp.ink,
                ),
              ),
            ),
            AppGlyph(
              isLocked
                  ? PhosphorIconsDuotone.lock
                  : (hasWorkout ? PhosphorIconsDuotone.pencilSimple : PhosphorIconsDuotone.plus),
              size: 18.sp,
              color: isLocked
                  ? Hp.muted
                  : Hp.ink,
            ),
          ],
        ),
      ),
    );
  }

  Widget _configRow(String label, String value, DuoIcon icon) {
    return Row(
      children: [
        Container(
          width: 8.w,
          height: 8.w,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(2.w),
          ),
          alignment: Alignment.center,
          child: AppGlyph(icon, color: Colors.white, size: 14.sp),
        ),
        SizedBox(width: 3.w),
        Text(
          label,
          style: TextStyle(
            color: Colors.white54,
            fontSize: 14.sp,
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(width: 3.w),
        // Expanded (not Spacer) so a long value like the full training-days
        // list ("MON · TUE · WED · THU · FRI · SAT") wraps onto a second line
        // instead of overflowing the row off-screen.
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: Colors.white,
              fontSize: 16.sp,
              fontWeight: FontWeight.w700,
            ),
            textAlign: TextAlign.end,
          ),
        ),
      ],
    );
  }

  Widget _buildWeekStrip(List<WorkoutDay> plan) {
    if (plan.isEmpty) return const SizedBox();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: plan.map((day) {
          final isRest = day.isRest;
          return Container(
            width: 30.w,
            margin: EdgeInsetsDirectional.only(end: 2.5.w),
            padding: EdgeInsets.all(3.w),
            decoration: BoxDecoration(
              color: isRest ? Hp.fill : Colors.white,
              borderRadius: BorderRadius.circular(3.5.w),
              border: Border.all(
                color: isRest
                    ? Hp.line
                    : Hp.ink.withValues(alpha: 0.15),
                width: isRest ? 0.5 : 1.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  day.dayName,
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.muted,
                  ),
                ),
                SizedBox(height: 0.8.h),
                Text(
                  isRest ? 'rest_day_short_label'.tr(context) : day.title,
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1.h),
                AppGlyph(
                  isRest ? PhosphorIconsDuotone.couch : PhosphorIconsDuotone.barbell,
                  size: 14.sp,
                  color: isRest
                      ? Hp.muted
                      : Hp.ink,
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Future<void> _showSaveTemplateSheet(CoachPlan plan) async {
    final coach = ref.read(currentUserModelProvider).asData?.value;
    final authUser = ref.read(authStateProvider).asData?.value;
    final gymId = coach?.gymId ?? widget.player.gymId;
    final coachId = coach?.uid ?? authUser?.uid;
    if (gymId == null || gymId.isEmpty || coachId == null || coachId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.t("Couldn't identify the club or the coach account", 'تعذر تحديد النادي أو حساب المدرب'))),
      );
      return;
    }

    final defaultName = L.t("${widget.player.firstName ?? ''} plan", 'جدول ${widget.player.firstName ?? ''}').trim();
    final nameCtrl = TextEditingController(
      text: defaultName.isEmpty ? L.t('Group plan', 'جدول جماعي') : defaultName,
    );
    final name = await showModalBottomSheet<String>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          5.w,
          2.h,
          5.w,
          MediaQuery.of(ctx).viewInsets.bottom +
              MediaQuery.of(ctx).viewPadding.bottom +
              3.h,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 4,
                decoration: BoxDecoration(
                  color: Hp.line,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              L.t('Save plan as a template', 'حفظ جدول كقالب'),
              style: TextStyle(
                fontSize: 18.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 1.h),
            SizedBox(
              height: 7.h,
              child: TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: '\u0627\u0633\u0645 \u0627\u0644\u0642\u0627\u0644\u0628',
                  hintText: '\u0645\u062B\u0627\u0644: \u062C\u062F\u0648\u0644 A \u0644\u0644\u0645\u0628\u062A\u062F\u0626\u064A\u0646',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
              ),
            ),
            SizedBox(height: 2.h),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx, nameCtrl.text.trim()),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.ink,
                  padding: EdgeInsets.symmetric(vertical: 1.8.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
                child: Text(
                  L.t('Save template', 'حفظ القالب'),
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    // Defer disposal: showModalBottomSheet's future resolves as the close
    // animation STARTS, so the still-animating TextField would touch a disposed
    // controller if we dispose synchronously here — that's the crash that took
    // the whole app to the error screen on the 2nd save. Wait past the exit
    // animation, then dispose. (Disposing a standalone controller later is
    // always safe.)
    Future.delayed(const Duration(milliseconds: 500), nameCtrl.dispose);
    if (name == null || name.isEmpty) return;

    setState(() => _savingTemplate = true);
    try {
      await ref
          .read(coachPlanRepositoryProvider)
          .saveTemplateFromPlan(
            name: name,
            gymId: gymId,
            coachId: coachId,
            plan: plan,
          );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(L.t('Template saved', 'تم حفظ القالب'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(L.t("Couldn't save the template: $e", 'تعذر حفظ القالب: $e'))));
      }
    } finally {
      if (mounted) setState(() => _savingTemplate = false);
    }
  }

  Future<void> _showPushTemplateSheet() async {
    final players =
        ref.read(coachMembersProvider).asData?.value ?? const <UserModel>[];
    await showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => _PushWorkoutTemplateSheet(players: players),
    );
  }

  Future<void> _setPlayerCoachLock(bool locked) async {
    try {
      await ref.read(coachPlanRepositoryProvider).setCoachPlanLock(
            playerId: widget.player.uid,
            locked: locked,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            locked
                ? L.t("The player is locked to the coach's plan", 'تم قفل اللاعب على خطة المدرب')
                : L.t('The player can now edit and choose', 'تم السماح للاعب بالتعديل والاختيار'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.t("Couldn't update the player's permission: $e", 'تعذر تحديث صلاحية اللاعب: $e'))),
      );
    }
  }

  void _showEditSheet(BuildContext context, SplitSetupData current) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EditPlanSheet(
        player: widget.player,
        current: current,
        onSaved: () {
          // StreamProviders auto-update from Firestore — no manual invalidation needed
        },
      ),
    );
  }
}
