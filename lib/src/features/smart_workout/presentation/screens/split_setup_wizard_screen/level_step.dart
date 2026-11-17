part of '../split_setup_wizard_screen.dart';

extension _LevelStep on _SplitSetupWizardScreenState {
  /// Navy header, pinned: back, the step count and a 6-segment track.
  Widget _buildTopBar() {
    final top = MediaQuery.of(context).padding.top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(4.w, top + 1.2.h, 4.w, 2.h),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(6.w)),
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: _currentPage > 0 ? _prevPage : null,
                child: Container(
                  width: 10.w,
                  height: 10.w,
                  decoration: const BoxDecoration(
                    color: Hp.heroRaised,
                    shape: BoxShape.circle,
                  ),
                  // arrow_back carries matchTextDirection — Flutter mirrors it
                  // for Arabic on its own, so it must not be swapped manually.
                  child: AppGlyph(
                    PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                    size: 15.sp,
                    color: _currentPage > 0
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.3),
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Text(
                  _isAr ? 'جهّز خطتك' : 'Build your plan',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '${_currentPage + 1} / 6',
                style: TextStyle(
                  color: Hp.onHeroMuted,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.6.h),
          _buildProgressBar(),
        ],
      ),
    );
  }

  Widget _buildProgressBar() {
    return Row(
      children: List.generate(6, (i) {
        final done = i <= _currentPage;
        return Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            height: 0.7.h,
            margin: EdgeInsetsDirectional.only(end: i < 5 ? 1.5.w : 0),
            decoration: BoxDecoration(
              color: done ? Hp.orange : Hp.heroRaised,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildStepHeader(String tag, String title, String sub) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.8.w, 2.6.h, 4.8.w, 2.h),
      child: Directionality(
        textDirection: _textDirection,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tag,
              textAlign: TextAlign.start,
              style: TextStyle(
                fontSize: 11.sp,
                fontWeight: FontWeight.w800,
                color: Hp.orange,
                letterSpacing: 0.5,
              ),
            ),
            SizedBox(height: 0.6.h),
            Text(
              title,
              textAlign: TextAlign.start,
              style: TextStyle(
                fontSize: 24.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
                letterSpacing: -0.5,
                height: 1.2,
              ),
            ),
            SizedBox(height: 0.8.h),
            Text(
              sub,
              textAlign: TextAlign.start,
              style: TextStyle(
                fontSize: 15.sp,
                color: Hp.muted,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── STEP: EXPERIENCE LEVEL ──────────────────────────────────────────────────

  Widget _buildStepLevel(BuildContext context) {
    final setupData =
        ref.watch(splitSetupDataProvider).value ?? SplitSetupData();

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(1),
            _isAr ? 'وين مستواك بالتمرين؟' : 'What is your training level?',
            _isAr
                ? 'حسب مستواك بنختار لك التمارين والحجم المناسب — ما بنعطي مبتدئ تمارين متقدمة.'
                : 'We pick exercises and volume that match your level — no advanced moves for a beginner.',
          ),
          _buildLevelCard(
            id: 'beginner',
            selected: setupData.experienceLevel == 'beginner',
            icon: PhosphorIconsDuotone.leaf,
            iconBg: Hp.goodBg,
            iconColor: Hp.goodText,
            title: _isAr ? 'مبتدئ' : 'Beginner',
            desc: _isAr
                ? 'جديد على التمرين أو راجع بعد انقطاع. تمارين أساسية وحجم أخف.'
                : 'New to training or returning after a break. Foundational moves, lighter volume.',
          ),
          _buildLevelCard(
            id: 'intermediate',
            selected: setupData.experienceLevel == 'intermediate',
            icon: PhosphorIconsDuotone.lightning,
            iconBg: Hp.blueBg,
            iconColor: Hp.blueText,
            title: _isAr ? 'متوسط' : 'Intermediate',
            desc: _isAr
                ? 'تتمرن بانتظام من 6 شهور لسنة. حجم أعلى وتمارين أكثر تنوّعاً.'
                : 'Training consistently for 6–12 months. More volume and variety.',
          ),
          _buildLevelCard(
            id: 'advanced',
            selected: setupData.experienceLevel == 'advanced',
            icon: PhosphorIconsDuotone.fire,
            iconBg: Hp.dangerBg,
            iconColor: Hp.danger,
            title: _isAr ? 'متقدم' : 'Advanced',
            desc: _isAr
                ? 'خبرة سنة فأكثر بأداء سليم. أعلى حجم وتمارين متقدمة.'
                : 'A year+ of solid training with good form. Highest volume, advanced movements.',
          ),
        ],
      ),
    );
  }

  Widget _buildLevelCard({
    required String id,
    required bool selected,
    required DuoIcon icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String desc,
  }) {
    return GestureDetector(
      onTap: () =>
          ref.read(splitSetupDataProvider.notifier).setExperienceLevel(id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: EdgeInsets.fromLTRB(4.8.w, 0, 4.8.w, 1.5.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: selected
              ? Hp.orange.withValues(alpha: 0.06)
              : Colors.white,
          borderRadius: BorderRadius.circular(4.5.w),
          border: Border.all(
            color: selected ? Hp.orange : Hp.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(3.w),
              ),
              alignment: Alignment.center,
              child: AppIcon(
                switch (id) {
                  'beginner' => AppIcons.levelBeginner,
                  'advanced' => AppIcons.levelAdvanced,
                  // Stand-in until a level-intermediate render exists.
                  _ => AppIcons.exercises,
                },
                size: 8.w,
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
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                      letterSpacing: -0.2,
                    ),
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
                ],
              ),
            ),
            Container(
              width: 5.w,
              height: 5.w,
              margin: EdgeInsets.only(top: 0.5.h),
              decoration: BoxDecoration(
                color: selected ? Hp.orange : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? Hp.orange : Hp.faint,
                  width: 1.5,
                ),
              ),
              child: selected
                  ? AppGlyph(PhosphorIconsDuotone.check, size: 14.sp, color: Colors.white)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  // ─── STEP: TRAINING PROFILE ─────────────────────────────────────────────────

  Widget _buildStepProfile() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            _stepTag(2),
            _isAr ? 'خلّينا نعرفك أكثر' : 'A bit more about you',
            _isAr
                ? 'كل جواب بيغيّر شي بخطتك: عدد التمارين، الأيام، والأدوات. اللي موجود بملفك انحط لحاله.'
                : 'Every answer shapes your plan: how much, which days, which kit. What is in your profile is already filled in.',
          ),
          const TrainingProfileForm(),
          SizedBox(height: 2.h),
        ],
      ),
    );
  }

  // ─── STEP 1 ─────────────────────────────────────────────────────────────────
}
