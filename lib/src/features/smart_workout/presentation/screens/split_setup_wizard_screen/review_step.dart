part of '../split_setup_wizard_screen.dart';

extension _ReviewStep on _SplitSetupWizardScreenState {
  Widget _buildStep4(BuildContext context) {
    final generatedPlan = ref.watch(generatedPlanProvider);
    // Includes the generated, level-aware routines so id lookups resolve.
    final routines = ref.watch(resolvedRoutinesProvider);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(6),
            _isAr ? 'خطتك جاهزة!' : 'Your plan is ready!',
            _isAr
                ? 'المدرب الذكي بنى جدولك. هذا شكل أسبوعك التدريبي.'
                : 'AI Coach has built your schedule. Here\'s what every week looks like.',
          ),
          Container(
            margin: EdgeInsets.symmetric(horizontal: 4.8.w),
            padding: EdgeInsets.all(4.w),
            decoration: BoxDecoration(
              color: Hp.ink,
              borderRadius: BorderRadius.circular(4.5.w),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // FIX: withOpacity → withValues
                Text(
                  'your_weekly_split'.tr(context),
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white.withValues(alpha: 0.4),
                    letterSpacing: 0.7,
                  ),
                ),
                SizedBox(height: 1.5.h),
                ...generatedPlan.map((workoutDay) {
                  if (!workoutDay.isRest) {
                    RoutineModel? routine;
                    for (final r in routines) {
                      if (r.id == workoutDay.assignedRoutineId) routine = r;
                    }
                    // Sets × (work + rest), not a flat 3 min a set — the
                    // same arithmetic the engine sizes a session with.
                    final estTime = routine == null
                        ? ''
                        : _isAr
                            ? '~${routineMinutes(routine)} د'
                            : '~${routineMinutes(routine)} min';
                    final open = routine != null && _openDay == routine.id;
                    final row = _buildWeekBreakdownRow(
                      _dayName(workoutDay.dayName),
                      _workoutTitle(workoutDay.title),
                      workoutDay.categories.map(_categoryLabel).join(' · '),
                      estTime,
                      true,
                      _getCategoryBgColor(
                        workoutDay.categories.firstOrNull ?? '',
                      ),
                      _getCategoryTextColor(
                        workoutDay.categories.firstOrNull ?? '',
                      ),
                    );
                    if (routine == null) return row;
                    final r = routine;
                    // Tap a day to see its exercises, and swap any of them
                    // before the plan starts.
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: () => _rebuild(
                              () => _openDay = open ? null : r.id),
                          child: Row(children: [
                            Expanded(child: row),
                            AppGlyph(
                              open
                                  ? PhosphorIconsDuotone.caretUp
                                  : PhosphorIconsDuotone.caretDown,
                              color: Colors.white.withValues(alpha: 0.6),
                              size: 20.sp,
                            ),
                          ]),
                        ),
                        if (open) _previewDayExercises(r),
                      ],
                    );
                  } else {
                    return _buildWeekBreakdownRow(
                      _dayName(workoutDay.dayName),
                      _isAr ? 'راحة' : 'Rest Day',
                      _isAr ? 'استشفاء' : 'Recovery',
                      '',
                      false,
                      // FIX: withOpacity → withValues
                      Colors.white.withValues(alpha: 0.08),
                      Colors.white.withValues(alpha: 0.3),
                    );
                  }
                }),
              ],
            ),
          ),
          SizedBox(height: 2.h),
          // «ليش هيك؟» — from this plan's own facts. It used to be one English
          // sentence for every player: "optimized for fat loss", whatever
          // their goal.
          _buildPlanWhy(routines),
          SizedBox(height: 2.h),
          _buildSessionTimeCard(),
          SizedBox(height: 2.h),
          _buildFocusMusclesCard(),
          SizedBox(height: 2.h),
          _buildReminderTimeCard(context),
        ],
      ),
    );
  }

  // ─── Focus muscles ──────────────────────────────────────────────────────────

  /// "Anything you want to bring up?" — up to two muscles. On the days that
  /// train them they get an extra exercise and an extra set. Optional.
  Widget _buildFocusMusclesCard() {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final picked = setupData.focusMuscles;
    const muscles = [
      'Chest', 'Back', 'Shoulders', 'Legs', 'Biceps', 'Triceps', 'Abs',
    ];
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10.w,
                height: 10.w,
                decoration: BoxDecoration(
                  color: Hp.goodBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.trendUp,
                  size: 18.sp,
                  color: Hp.goodText,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isAr
                          ? 'في عضلة بدك تركّز عليها؟'
                          : 'A muscle you want to bring up?',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      _isAr
                          ? 'اختياري، لحد عضلتين. بتاخد تمرين وجولة زيادة بالأيام اللي بتتمرّن فيها.'
                          : 'Optional, up to two. They get an extra exercise and set on the days that train them.',
                      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: [
              for (final mg in muscles)
                GestureDetector(
                  onTap: () => ref
                      .read(splitSetupDataProvider.notifier)
                      .toggleFocusMuscle(mg),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: EdgeInsets.symmetric(
                      horizontal: 3.6.w,
                      vertical: 0.9.h,
                    ),
                    decoration: BoxDecoration(
                      color: picked.contains(mg) ? Hp.ink : Hp.fill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      _muscleLabel(mg),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color:
                            picked.contains(mg) ? Colors.white : Hp.inkSoft,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Session length ─────────────────────────────────────────────────────────

  /// "How long is a session?" — 30 / 45 / 60 / 90 minutes, or no limit.
  /// A shorter session gets fewer exercises (the big movers keep theirs
  /// first); the week above redraws as soon as one is picked.
  Widget _buildSessionTimeCard() {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final current = setupData.sessionMinutes;
    const options = [30, 45, 60, 90, 0];
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10.w,
                height: 10.w,
                decoration: BoxDecoration(
                  color: Hp.blueBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.timer,
                  size: 18.sp,
                  color: Hp.blueText,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isAr ? 'كم وقت عندك بالجلسة؟' : 'How long is a session?',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      _isAr
                          ? 'وقت أقل = تمارين أقل، والعضلات الكبيرة بتاخد حقها أول.'
                          : 'Less time = fewer exercises; the big muscles keep theirs first.',
                      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: [
              for (final m in options)
                GestureDetector(
                  onTap: () => ref
                      .read(splitSetupDataProvider.notifier)
                      .setSessionMinutes(m),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: EdgeInsets.symmetric(
                      horizontal: 3.6.w,
                      vertical: 0.9.h,
                    ),
                    decoration: BoxDecoration(
                      color: current == m ? Hp.ink : Hp.fill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      m == 0
                          ? (_isAr ? 'بلا حد' : 'No limit')
                          : (_isAr ? '$m د' : '$m min'),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: current == m ? Colors.white : Hp.inkSoft,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Workout reminder (ring + notification) ─────────────────────────────────

  Future<void> _pickReminderTime(BuildContext context) async {
    final setupData =
        ref.read(splitSetupDataProvider).value ?? SplitSetupData();
    final current = (setupData.reminderHour != null &&
            setupData.reminderMinute != null)
        ? TimeOfDay(
            hour: setupData.reminderHour!,
            minute: setupData.reminderMinute!,
          )
        : const TimeOfDay(hour: 18, minute: 0);

    final picked = await showTimePicker(
      context: context,
      initialTime: current,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: false),
        child: child!,
      ),
    );
    if (picked == null || !mounted || !context.mounted) return;

    await ref.read(splitSetupDataProvider.notifier).setReminderTime(
          picked,
          title: _isAr ? '💪 وقت التمرين!' : '💪 Workout time!',
          body: _isAr
              ? 'حان وقت حصتك التدريبية اليوم — يلا نبدأ!'
              : "It's time for today's training session — let's go!",
        );

    if (!mounted || !context.mounted) return;
    _coachWarn(_isAr
        ? 'تم ضبط التذكير الساعة ${picked.format(context)} لكل أيام تمرينك'
        : 'Reminder set for ${picked.format(context)} on every training day');
  }

  Widget _buildReminderTimeCard(BuildContext context) {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final hasReminder =
        setupData.reminderHour != null && setupData.reminderMinute != null;
    final timeLabel = hasReminder
        ? TimeOfDay(
            hour: setupData.reminderHour!,
            minute: setupData.reminderMinute!,
          ).format(context)
        : null;

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line, width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: Hp.orangeBg,
              borderRadius: BorderRadius.circular(3.w),
            ),
            child: AppGlyph(
              PhosphorIconsDuotone.alarm,
              size: 18.sp,
              color: Hp.orangeText,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isAr ? 'تذكير التمرين' : 'Workout reminder',
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 0.3.h),
                Text(
                  hasReminder
                      ? (_isAr
                          ? 'رنين + إشعار الساعة $timeLabel بكل يوم تمرين'
                          : 'Rings + notifies at $timeLabel on every training day')
                      : (_isAr
                          ? 'ما في تذكير مضبوط — اضغط لتحديد وقت'
                          : 'No reminder set — tap to pick a time'),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    color: Hp.muted,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => _pickReminderTime(context),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: Hp.ink,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Text(
                hasReminder
                    ? (_isAr ? 'تغيير' : 'Change')
                    : (_isAr ? 'ضبط' : 'Set'),
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
