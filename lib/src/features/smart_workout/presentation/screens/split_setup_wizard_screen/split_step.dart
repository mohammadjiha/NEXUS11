part of '../split_setup_wizard_screen.dart';

extension _SplitStep on _SplitSetupWizardScreenState {
  Widget _buildStep2() {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    // «الأنسب إلك»: one option, from the days and the player's level (see
    // WorkoutPlanEngine.recommendedSplit), shown first with the reason.
    final best = WorkoutPlanEngine.recommendedSplit(
      setupData.daysPerWeek,
      level: setupData.experienceLevel,
    );
    final all = _getSplitsForDays(setupData.daysPerWeek);
    final splits = [
      ...all.where((x) => x['id'] == best),
      ...all.where((x) => x['id'] != best),
    ];

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(4),
            _isAr ? 'اختر تقسيمك' : 'Choose your split',
            _isAr
                ? 'اختر قالبًا جاهزًا أو ابنِ خطتك بنفسك. يمكنك تغييره لاحقًا.'
                : 'Pick a template or build your own. You can change this anytime.',
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.8.w),
            child: Column(
              children: [
                ...splits.map(
                  (s) => _buildSplitCard(
                    s['id'] as String,
                    s['icon'] as DuoIcon,
                    s['title'] as String,
                    s['desc'] as String,
                    s['bg'] as Color,
                    s['ai'] as bool,
                    why: s['id'] == best
                        ? _whyRecommended(best, setupData)
                        : null,
                    locked: _lockText(s['id'] as String, setupData),
                  ),
                ),
                _buildSplitCard(
                  'custom',
                  PhosphorIconsDuotone.slidersHorizontal,
                  _isAr ? 'ابنِ خطتك بنفسك' : 'Build My Own',
                  _isAr
                      ? 'اختر بالضبط أي عضلات تتمرّن كل يوم. تحكّم كامل.'
                      : 'Choose exactly which muscles you train each day. Full custom control.',
                  const Color(0xFFF0EEFF),
                  false,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSplitCard(
    String id,
    DuoIcon icon,
    String title,
    String desc,
    Color iconBg,
    bool aiPick, {
    String? why,
    String? locked,
  }) {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final isSel = setupData.splitType == id && locked == null;

    return GestureDetector(
      onTap: () {
        if (locked != null) {
          AppSnackbar.show(context, locked, type: SnackType.warning);
          return;
        }
        ref.read(splitSetupDataProvider.notifier).setSplitType(id);
      },
      child: Opacity(
        opacity: locked == null ? 1 : 0.6,
        child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: EdgeInsets.only(bottom: 1.5.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: isSel
              ? Hp.orange.withValues(alpha: 0.06)
              : Colors.white,
          borderRadius: BorderRadius.circular(4.5.w),
          border: Border.all(
            color: isSel ? Hp.orange : Hp.line,
            width: 1.5,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // FIX: Icon widget instead of emoji Text
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(3.w),
              ),
              alignment: Alignment.center,
              child: switch (_splitImage(id)) {
                final String image => AppIcon(image, size: 8.w),
                null => AppGlyph(icon, size: 18.sp, color: Hp.inkSoft),
              },
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (why != null)
                    Container(
                      margin: EdgeInsets.only(bottom: 0.6.h),
                      padding: EdgeInsets.symmetric(
                        horizontal: 2.4.w,
                        vertical: 0.35.h,
                      ),
                      decoration: BoxDecoration(
                        color: Hp.goodBg,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppGlyph(PhosphorIconsDuotone.sealCheck,
                              size: 11.5.sp, color: Hp.goodText),
                          SizedBox(width: 1.w),
                          Text(
                            _isAr ? 'الأنسب إلك' : 'Best for you',
                            style: TextStyle(
                              fontSize: 11.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.goodText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 17.sp,
                            fontWeight: FontWeight.w800,
                            color: Hp.ink,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (aiPick)
                        Container(
                          margin: EdgeInsetsDirectional.only(start: 2.w),
                          padding: EdgeInsets.symmetric(
                            horizontal: 2.w,
                            vertical: 0.3.h,
                          ),
                          decoration: BoxDecoration(
                            color: Hp.orange.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            _isAr ? 'تلقائي' : 'Auto',
                            style: TextStyle(
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.orange,
                            ),
                          ),
                        ),
                    ],
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    desc,
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.muted,
                      height: 1.4,
                    ),
                  ),
                  if (id != 'ai_decide' && id != 'custom')
                    ..._weekPreview(id, setupData.daysPerWeek),
                  if (why != null) ...[
                    SizedBox(height: 0.7.h),
                    Text(
                      why,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.goodText,
                        height: 1.45,
                      ),
                    ),
                  ],
                  if (locked != null) ...[
                    SizedBox(height: 0.7.h),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsets.only(top: 0.2.h),
                          child: AppGlyph(PhosphorIconsDuotone.lock,
                              size: 12.5.sp, color: Hp.inkSoft),
                        ),
                        SizedBox(width: 1.4.w),
                        Expanded(
                          child: Text(
                            locked,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.inkSoft,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (locked != null)
              Padding(
                padding: EdgeInsets.only(top: 0.5.h),
                child: AppGlyph(PhosphorIconsDuotone.lock, size: 16.sp, color: Hp.faint),
              )
            else
              Container(
                width: 5.w,
                height: 5.w,
                margin: EdgeInsets.only(top: 0.5.h),
                decoration: BoxDecoration(
                  color: isSel ? Hp.orange : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSel ? Hp.orange : Hp.faint,
                    width: 1.5,
                  ),
                ),
                child: isSel
                    ? AppGlyph(PhosphorIconsDuotone.check, size: 14.sp, color: Colors.white)
                    : null,
              ),
          ],
        ),
      ),
      ),
    );
  }

  /// Under a split's description: the week it really builds, day by day,
  /// and how often each muscle comes round — from the engine itself
  /// (WorkoutPlanEngine.weekForSplit), so the card can't promise a day the
  /// plan doesn't have.
  List<Widget> _weekPreview(String split, int days) {
    final week = WorkoutPlanEngine.weekForSplit(days, split);
    if (week.isEmpty) return const [];
    final words = [for (final d in week) _dayWord(d)];
    final daysText = words.toSet().length == 1
        ? '${words.first} ×${words.length}'
        : words.join(' · ');
    final freq =
        _frequencyText(WorkoutPlanEngine.weeklyHitsForSplit(days, split));
    return [
      SizedBox(height: 0.8.h),
      Container(
        padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.8.h),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 0.2.h),
              child: AppGlyph(PhosphorIconsDuotone.calendar,
                  size: 13.sp, color: Hp.inkSoft),
            ),
            SizedBox(width: 1.6.w),
            Expanded(
              child: Text(
                freq.isEmpty ? daysText : '$daysText\n$freq',
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.inkSoft,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  /// Why [split] is locked for this player, in words (see
  /// WorkoutPlanEngine.splitLock), or null when it can be picked.
  String? _lockText(String split, SplitSetupData s) {
    final code = WorkoutPlanEngine.splitLock(
      split,
      level: s.experienceLevel,
      place: s.trainingPlace,
    );
    return switch (code) {
      'level_intermediate' => _isAr
          ? 'بيفتح لما تصير متوسط — المبتدئ بيستفيد أكثر لما الحركة تتكرر بالأسبوع.'
          : 'Opens at intermediate — a beginner gains more when each lift repeats in the week.',
      'home' => _isAr
          ? 'بدّه أجهزة نادي — بأدوات البيت ما في تمارين كفاية لحصة كاملة لعضلة وحدة.'
          : 'Needs gym machines — a home kit can\'t fill a whole session for one muscle.',
      'level_advanced' => _isAr
          ? 'للمتقدّم بس — 7 أيام بلا راحة بدها خبرة واستشفاء محسوب.'
          : 'Advanced only — seven days with no rest needs experience and planned recovery.',
      _ => null,
    };
  }

  // ─── STEP 3 ─────────────────────────────────────────────────────────────────

  Color _getCategoryBgColor(String category) {
    if (category.contains('Chest')) return Hp.blueBg;
    if (category.contains('Back')) return Hp.blueBg;
    if (category.contains('Legs')) return Hp.warnBg;
    if (category.contains('Shoulders')) return Hp.goodBg;
    if (category.contains('Biceps')) return Hp.orangeBg;
    if (category.contains('Triceps')) return Hp.warnBg;
    return Colors.white;
  }

  Color _getCategoryTextColor(String category) {
    if (category.contains('Chest')) return Hp.blueText;
    if (category.contains('Back')) return Hp.blueText;
    if (category.contains('Legs')) return Hp.warn;
    if (category.contains('Shoulders')) return Hp.goodText;
    if (category.contains('Biceps')) return Hp.orangeText;
    if (category.contains('Triceps')) return Hp.warn;
    return Hp.inkSoft;
  }

  /// The photoreal icon for a split card, by split id.
  String? _splitImage(String id) => switch (id) {
    'ai_decide' => AppIcons.splitAi,
    'fb' => AppIcons.splitFullBody,
    'ul' => AppIcons.splitUpperLower,
    'ppl' || 'ppl_ul' => AppIcons.splitPpl,
    'bro_split' => AppIcons.splitBro,
    'advanced' => AppIcons.splitAdvanced,
    'custom' => AppIcons.splitCustom,
    _ => null,
  };
}
