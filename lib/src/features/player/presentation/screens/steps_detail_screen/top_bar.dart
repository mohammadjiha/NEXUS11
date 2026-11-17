part of '../steps_detail_screen.dart';

extension _StepsDetailScreenStateTopBar on _StepsDetailScreenState {
  Widget _topBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 0),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: MaterialLocalizations.of(context).backButtonTooltip,
            child: SizedBox(
              width: 12.w,
              height: 12.w,
              child: Material(
                color: Hp.surface,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  // maybePop, not pop: if this is ever the first route in its
                  // navigator, pop() throws and the button looks dead instead.
                  onTap: () => Navigator.of(context).maybePop(),
                  // AppGlyph mirrors arrowLeft in Arabic on its own, so the
                  // back arrow points right there.
                  child: Center(
                    child: AppGlyph(
                      PhosphorIconsDuotone.arrowLeft,
                      size: 16.sp,
                      color: _kInk,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              L.t('Steps Taken', 'الخطوات'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18.sp,
                fontWeight: FontWeight.w800,
                color: _kInk,
                letterSpacing: -0.3,
              ),
            ),
          ),
          // Balances the back chip so the title stays centred. The goal
          // and the counting switches live in a card on the page itself.
          SizedBox(width: 12.w),
        ],
      ),
    );
  }

  // ── Hero: ring, count, goal ─────────────────────────────────────────────────

  /// Today's count inside the goal ring, on one white card.
  Widget _heroCard(int steps, bool loading, int goal) {
    final progress = (steps / goal).clamp(0.0, 1.0).toDouble();
    final pct = ((steps / goal) * 100).round();
    final left = math.max(0, goal - steps);
    final empty = loading && steps == 0;

    return Container(
      padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 2.4.h),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(6.w),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        children: [
          SizedBox(
            width: 60.w,
            height: 60.w,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: Size(60.w, 60.w),
                  painter: _StepRingPainter(
                    progress: progress,
                    track: _kFill,
                    fill: Hp.orange,
                    // The tail past the goal, so a 14,000-step day still reads
                    // as over target instead of looking identical to 10,000.
                    overflow: Hp.ink,
                    overflowProgress: ((steps - goal) / goal).clamp(0.0, 1.0),
                    strokeWidth: 4.2.w,
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 9.w),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 11.w,
                        height: 11.w,
                        decoration: const BoxDecoration(
                          color: Hp.orangeBg,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: AppGlyph(
                          PhosphorIconsDuotone.personSimpleWalk,
                          size: 17.sp,
                          color: Hp.orange,
                        ),
                      ),
                      SizedBox(height: 1.h),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          // '0', not '—': an em dash this size sets as a bar.
                          empty ? '0' : _StepsDetailScreenState._grouped(steps),
                          style: TextStyle(
                            fontSize: 32.sp,
                            fontWeight: FontWeight.w900,
                            color: empty ? _kLine : _kInk,
                            letterSpacing: -1.2,
                            height: 1,
                          ),
                        ),
                      ),
                      SizedBox(height: 0.6.h),
                      Text(
                        L.t(
                          'of ${_StepsDetailScreenState._grouped(goal)} steps',
                          'من ${_StepsDetailScreenState._grouped(goal)} خطوة',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                          color: _kMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 2.2.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.9.h),
            decoration: BoxDecoration(
              color: steps >= goal ? Hp.goodBg : Hp.orangeBg,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppGlyph(
                  steps >= goal
                      ? PhosphorIconsDuotone.checkCircle
                      : PhosphorIconsDuotone.flag,
                  size: 13.sp,
                  color: steps >= goal ? Hp.goodText : Hp.orangeText,
                ),
                SizedBox(width: 1.6.w),
                Flexible(
                  child: Text(
                    steps >= goal
                        ? L.t('Goal reached — $pct%', 'وصلت هدفك — $pct%')
                        : steps > 0
                        ? L.t(
                            '$pct% · ${_StepsDetailScreenState._grouped(left)} steps to go',
                            '$pct% · ضايلك ${_StepsDetailScreenState._grouped(left)} خطوة',
                          )
                        : L.t('No steps yet today', 'لسا ما في خطوات اليوم'),
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                      color: steps >= goal ? Hp.goodText : Hp.orangeText,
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

  // ── Tiles ───────────────────────────────────────────────────────────────────

  /// The three derived figures. A tile whose input is missing shows '--' and
  /// says why in the note below, rather than borrowing an average body.
  Widget _tiles(_StepEstimate e, int watchKcal) {
    // A watch that reported active energy has actually measured it; the
    // estimate is only for phones with nothing on the wrist.
    final kcal = watchKcal > 0 ? '$watchKcal' : (e.kcal?.toString() ?? '--');

    return Row(
      children: [
        Expanded(
          child: _tile(
            icon: PhosphorIconsDuotone.fire,
            color: _kKcal,
            value: kcal,
            label: L.t('kcal', 'سعرة'),
          ),
        ),
        SizedBox(width: 2.6.w),
        Expanded(
          child: _tile(
            icon: PhosphorIconsDuotone.mapPin,
            color: _kKm,
            value: e.km != null ? e.km!.toStringAsFixed(1) : '--',
            label: L.t('kilometer', 'كيلومتر'),
          ),
        ),
        SizedBox(width: 2.6.w),
        Expanded(
          child: _tile(
            icon: PhosphorIconsDuotone.clock,
            color: _kTime,
            value: e.minutes?.toString() ?? '--',
            label: L.t('minute', 'دقيقة'),
          ),
        ),
      ],
    );
  }

  Widget _tile({
    required DuoIcon icon,
    required Color color,
    required String value,
    required String label,
  }) {
    final missing = value == '--';
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 1.8.h),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        children: [
          Container(
            width: 11.w,
            height: 11.w,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(3.5.w),
            ),
            alignment: Alignment.center,
            child: AppGlyph(icon, size: 16.sp, color: color),
          ),
          SizedBox(height: 1.2.h),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: _StepsDetailScreenState._kTileValue.sp,
                fontWeight: FontWeight.w900,
                // A missing figure is light, not a heavy black dash.
                color: missing ? Hp.faint : _kInk,
                height: 1.1,
              ),
            ),
          ),
          SizedBox(height: 0.3.h),
          Text(
            label,
            style: TextStyle(
              fontSize: _StepsDetailScreenState._kTileLabel.sp,
              fontWeight: FontWeight.w600,
              color: _kMuted,
            ),
          ),
        ],
      ),
    );
  }

  /// Says out loud that three of the four numbers above are calculated, and
  /// what from — because a player who has just entered a new weight should
  /// know why the calories moved without them walking further.
  Widget _estimateNote(_StepEstimate e, int watchKcal) {
    final String text;
    if (!e.hasBody) {
      text = L.t(
        'Distance and calories need your height and weight. Add them to your '
            'profile and they will appear here.',
        'المسافة والسعرات تحتاجان طولك ووزنك. أضِفهما إلى ملفك لتظهرا هنا.',
      );
    } else if (watchKcal > 0) {
      text = L.t(
        'Calories are from your connected device. Distance and time are '
            'estimated from your steps, height and an average walking pace.',
        'السعرات من جهازك المرتبط. المسافة والوقت تقديرٌ من خطواتك وطولك '
            'وسرعة مشيٍ متوسطة.',
      );
    } else {
      text = L.t(
        'Only the step count is measured. Distance, calories and time are '
            'estimated from it using your height, weight and an average '
            'walking pace.',
        'عدد الخطوات وحده مقيس. المسافة والسعرات والوقت تقديرٌ محسوب منه '
            'باستخدام طولك ووزنك وسرعة مشيٍ متوسطة.',
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 1.w),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: 0.2.h),
            child: AppGlyph(
              PhosphorIconsDuotone.info,
              size: 13.sp,
              color: _kMuted,
            ),
          ),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: _StepsDetailScreenState._kNote.sp,
                fontWeight: FontWeight.w500,
                color: _kMuted,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Settings: goal, background counting, alerts ─────────────────────────────

  Widget _settingsCard(BuildContext context, StepConfig cfg) {
    final notifier = ref.read(stepConfigProvider.notifier);

    Widget divider() => const Divider(height: 1, thickness: 1, color: _kFill);

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.6.h),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        children: [
          _settingRow(
            icon: PhosphorIconsDuotone.flag,
            title: L.t('Daily goal', 'هدفك اليومي'),
            subtitle: L.t(
              '${_StepsDetailScreenState._grouped(cfg.goal)} steps',
              '${_StepsDetailScreenState._grouped(cfg.goal)} خطوة',
            ),
            trailing: Container(
              padding: EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 0.7.h),
              decoration: BoxDecoration(
                color: Hp.orangeBg,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                L.t('Change', 'تعديل'),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.orangeText,
                ),
              ),
            ),
            onTap: () => _pickGoal(context, cfg.goal),
          ),
          // Hidden where the phone can't count closed (StepBackground.available).
          if (StepBackground.available) ...[
            divider(),
            _settingRow(
              icon: PhosphorIconsDuotone.bellRinging,
              title: L.t('Count with the app closed', 'العدّ والتطبيق مسكّر'),
              subtitle: Platform.isAndroid
                  ? L.t(
                      'An ongoing notification shows your steps live',
                      'إشعار ثابت بيبيّن خطواتك لحظة بلحظة',
                    )
                  : L.t(
                      'Your iPhone counts on its own; we check in the background',
                      'الآيفون بيعدّ لحاله، ونحنا منتابع بالخلفية',
                    ),
              trailing: Switch.adaptive(
                value: cfg.background,
                activeTrackColor: Hp.orange,
                activeThumbColor: Colors.white,
                onChanged: (on) async {
                  final running = await notifier.setBackground(on);
                  if (on && !running && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          L.t(
                            'Allow "Physical activity" and notifications for Nexus in settings, then try again.',
                            'اسمح لنكسس بـ«النشاط البدني» والإشعارات من الإعدادات وجرّب مرة ثانية.',
                          ),
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
          ],
          divider(),
          _settingRow(
            icon: PhosphorIconsDuotone.megaphone,
            title: L.t('Walking alerts', 'تنبيهات المشي'),
            subtitle: L.t(
              'Halfway, goal reached, 8 pm reminder, sitting too long',
              'نص الطريق، وصلت هدفك، تذكير ٨ المسا، قاعد كتير',
            ),
            trailing: Switch.adaptive(
              value: cfg.alerts,
              activeTrackColor: Hp.orange,
              activeThumbColor: Colors.white,
              onChanged: (on) => notifier.setAlerts(on),
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingRow({
    required DuoIcon icon,
    required String title,
    required String subtitle,
    required Widget trailing,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.4.h),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: Hp.orangeBg,
                borderRadius: BorderRadius.circular(3.w),
              ),
              alignment: Alignment.center,
              child: AppGlyph(icon, size: 15.sp, color: Hp.orange),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                      color: _kInk,
                    ),
                  ),
                  SizedBox(height: 0.2.h),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w500,
                      color: _kMuted,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 2.w),
            trailing,
          ],
        ),
      ),
    );
  }

  /// Bottom sheet: common goals as chips, plus −/+ in steps of 500.
  Future<void> _pickGoal(BuildContext context, int current) async {
    const presets = [5000, 6000, 7500, 8000, 10000, 12000, 15000, 20000];
    var value = current;

    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void bump(int by) => setSheet(
            () => value = (value + by).clamp(kMinStepGoal, kMaxStepGoal),
          );

          Widget round(DuoIcon icon, VoidCallback onTap) => Pressable(
            onTap: onTap,
            child: Container(
              width: 12.w,
              height: 12.w,
              decoration: const BoxDecoration(
                color: _kFill,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: AppGlyph(icon, size: 18.sp, color: _kInk),
            ),
          );

          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 2.h),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    L.t('Your daily step goal', 'هدفك اليومي للخطوات'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: _kInk,
                    ),
                  ),
                  SizedBox(height: 2.4.h),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      round(PhosphorIconsDuotone.minus, () => bump(-500)),
                      SizedBox(width: 6.w),
                      Text(
                        _StepsDetailScreenState._grouped(value),
                        style: TextStyle(
                          fontSize: 30.sp,
                          fontWeight: FontWeight.w900,
                          color: _kInk,
                          letterSpacing: -1,
                        ),
                      ),
                      SizedBox(width: 6.w),
                      round(PhosphorIconsDuotone.plus, () => bump(500)),
                    ],
                  ),
                  SizedBox(height: 2.4.h),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 2.w,
                    runSpacing: 1.h,
                    children: [
                      for (final p in presets)
                        Pressable(
                          onTap: () => setSheet(() => value = p),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 3.6.w,
                              vertical: 1.h,
                            ),
                            decoration: BoxDecoration(
                              color: value == p ? Hp.orange : _kFill,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              _StepsDetailScreenState._grouped(p),
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w800,
                                color: value == p ? Colors.white : _kInk,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SizedBox(height: 1.6.h),
                  Text(
                    L.t(
                      'Not sure? 7,000–10,000 a day is a solid target for most adults.',
                      'مش متأكد؟ ٧٬٠٠٠ – ١٠٬٠٠٠ خطوة باليوم هدف ممتاز لأغلب الناس.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      color: _kMuted,
                      height: 1.5,
                    ),
                  ),
                  SizedBox(height: 2.4.h),
                  SizedBox(
                    height: 6.4.h,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(ctx).pop(value),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.orange,
                        foregroundColor: Hp.onOrange,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      child: Text(
                        L.t('Save goal', 'احفظ الهدف'),
                        style: TextStyle(
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (!mounted) return;
    if (picked != null && picked != current) {
      await ref.read(stepConfigProvider.notifier).setGoal(picked);
    }
  }

  // ── Stats ───────────────────────────────────────────────────────────────────
}
