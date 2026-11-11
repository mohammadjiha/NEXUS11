part of '../split_setup_wizard_screen.dart';

extension _WeekStep on _SplitSetupWizardScreenState {
  Widget _buildStep3(BuildContext context) {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final generatedPlan = ref.watch(generatedPlanProvider);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(5),
            _isAr ? 'ما هي أيام تمرينك؟' : 'Which days do you train?',
            // FIX: clarified hint — days of the week, not specific dates
            _isAr
                ? 'اختر أيام التمرين الأسبوعية. ستتكرر الخطة كل أسبوع.'
                : 'Select your weekly training days. Your plan repeats every week.',
          ),
          _buildWeekStrip(),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.5.h),
            child: Container(
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Row(
                children: [
                  Container(
                    width: 7.w,
                    height: 7.w,
                    decoration: BoxDecoration(
                      color: Hp.ink,
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.sparkle,
                      color: Colors.white,
                      size: 14.sp,
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        // FIX: removed hardcoded fontFamily: 'Inter'
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: Hp.inkSoft,
                          height: 1.5,
                        ),
                        children: [
                          TextSpan(
                            text: _isAr
                                ? '${setupData.trainingDays.length} أيام تدريب مختارة. '
                                : '${setupData.trainingDays.length} training days selected. ',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text: FeatureFlags.aiPlanBuilder
                                ? (_isAr
                                    ? 'أنشأ الذكاء التقسيم المثالي بناءً على اختياراتك.'
                                    : 'AI has generated the ideal split based on your choices.')
                                : (_isAr
                                    ? 'خطتك مبنية على اختياراتك.'
                                    : 'Your plan is built from your choices.'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          _buildAiGenerateButton(context, setupData),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.h),
            child: Text(
              'assigned_muscles'.tr(context),
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
                color: Hp.muted,
                letterSpacing: 0.5,
              ),
            ),
          ),
          if (setupData.splitType == 'custom') ...[
            _buildCustomWeekSummary(setupData),
            ...generatedPlan
                .where((d) => !d.isRest)
                .map((day) => _buildCustomDayEditor(day.dayName, setupData)),
          ]
          else
            ...generatedPlan.where((d) => !d.isRest).map((day) {
              return _buildAssignedDayRow(
                day.dayName,
                day.title,
                day.categories
                    .map(
                      (c) => {
                        'name': c,
                        'bg': _getCategoryBgColor(c),
                        'c': _getCategoryTextColor(c),
                      },
                    )
                    .toList(),
                day.assignedRoutineName,
                day.assignedRoutineId,
              );
            }),
        ],
      ),
    );
  }

  Widget _buildWeekStrip() {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();

    // The CURRENT calendar week, Saturday → Friday. Deliberately fixed to this
    // week rather than a rolling window from today: the plan is a weekly
    // schedule, so the picker must never offer dates that belong to the next
    // week. Days earlier in this week that have already passed stay
    // selectable — they simply surface as missed sessions on the home screen.
    final now = DateTime.now();
    final offsetFromSaturday = (now.weekday + 1) % 7;
    final startOfWeek = now.subtract(Duration(days: offsetFromSaturday));

    final daysInfo = List.generate(7, (i) {
      final date = startOfWeek.add(Duration(days: i));
      final dayNames = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
      final idx = date.weekday - 1;
      return {
        'id': dayNames[idx],
        'date': date.day.toString(),
      };
    });

    // All 7 tiles share the available width equally (with equal gaps) so the
    // strip always fits the screen — no clipped edge tile, no side scroll.
    final tiles = <Widget>[];
    for (var i = 0; i < daysInfo.length; i++) {
      if (i > 0) tiles.add(SizedBox(width: 1.5.w));
      tiles.add(Expanded(child: _buildWeekDayTile(daysInfo[i], setupData)));
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.8.w),
      child: Row(children: tiles),
    );
  }

  Widget _buildWeekDayTile(
    Map<String, String> info,
    SplitSetupData setupData,
  ) {
    final dayId = info['id']!;
    final isOn = setupData.trainingDays.contains(dayId);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () =>
          ref.read(splitSetupDataProvider.notifier).toggleTrainingDay(dayId),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(vertical: 1.5.h),
        decoration: BoxDecoration(
          color: isOn ? Hp.ink : Colors.white,
          borderRadius: BorderRadius.circular(3.5.w),
          boxShadow: isOn ? Hp.heroShadow : Hp.cardShadow,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _dayShort(dayId),
                style: TextStyle(
                  fontSize: 11.5.sp,
                  fontWeight: FontWeight.w800,
                  color: isOn ? Colors.white.withValues(alpha: 0.55) : Hp.muted,
                ),
              ),
            ),
            SizedBox(height: 0.2.h),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                info['date']!,
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w900,
                  color: isOn ? Colors.white : Hp.ink,
                ),
              ),
            ),
            SizedBox(height: 0.6.h),
            Container(
              width: 1.8.w,
              height: 1.8.w,
              decoration: BoxDecoration(
                color: isOn ? Hp.orange : Hp.faint,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
