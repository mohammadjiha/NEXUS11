part of '../training_check_cards.dart';

/// The automatic plan is on hold: say so and don't start the session.
/// Returns true when the session may start.
bool autoPlanMayStart(BuildContext context, WidgetRef ref) {
  // The body data the plan is computed from. Unknown (still loading) never
  // blocks; known-missing opens the sheet instead of the session.
  final body = ref.read(bodyMetricsProvider).asData?.value;
  if (body != null && !body.hasRequiredProfileData) {
    BodyDataSheet.show(context);
    return false;
  }
  // Marked sick: rest. "I'm better" on the card ends it.
  final setup = ref.read(splitSetupDataProvider).value;
  if (setup != null && setup.sickOn(DateTime.now())) {
    AppSnackbar.show(
      context,
      L.t(
        'You marked yourself sick — rest today. Feeling better? Tap "I\'m better" on the card.',
        'معلّم حالك مريض — ارتاح اليوم. إذا طبت، اضغط «طبت» عالكارد.',
      ),
      type: SnackType.warning,
      duration: const Duration(seconds: 4),
    );
    return false;
  }
  if (!ref.read(autoPlanOnHoldProvider)) return true;
  final health = ref.read(healthScreenProvider).asData?.value;
  // Only the injury's area is missing: ask for it right here instead of
  // sending the player to wait for a coach.
  if (health?.holdsForAreaOnly ?? false) {
    AppSnackbar.show(
      context,
      L.t('Pick where your injury is and your plan carries on.',
          'حدّد وين إصابتك وخطتك بتكمّل.'),
      type: SnackType.warning,
    );
    openPlanQuestionnaire(context);
    return false;
  }
  AppSnackbar.show(
    context,
    L.t(
      'Your plan is a draft until your coach reviews it: you answered "yes" to ${_holdWhy(health)}.',
      'خطتك مسودة لحد ما يراجعها مدربك: جاوبت «نعم» على ${_holdWhy(health)}.',
    ),
    type: SnackType.warning,
    duration: const Duration(seconds: 4),
  );
  return false;
}

/// What holds the plan, in a few words: the medical "yes" answers, or an
/// injury somewhere the app can't place.
String _holdWhy(HealthScreen? h) {
  if (h == null) return L.t('the health check', 'الفحص الصحي');
  final parts = [
    // Only what makes it a draft: regular medication doesn't.
    for (final q in h.medicalYes)
      if (HealthScreen.draftQuestions.contains(q))
      switch (q) {
        'heart' => L.t('heart or blood pressure', 'القلب أو الضغط'),
        'symptoms' => L.t('chest pain or dizziness', 'ألم بالصدر أو دوخة'),
        'meds' => L.t('regular medication', 'دوا دائم'),
        _ => L.t('another condition', 'حالة صحية ثانية'),
      },
    if (h.injury && h.injuryAreas.contains(kInjuryOtherArea))
      L.t('an injury not on the list', 'إصابة مش موجودة بالقائمة'),
  ];
  return parts.isEmpty
      ? L.t('the health check', 'الفحص الصحي')
      : parts.join(L.isAr ? '، ' : ', ');
}

enum _Tone { orange, blue, warn }

/// «راجع بعد انقطاع»: the two questions, then what follows — the way back
/// (comebackOf: lighter from a week's break, a notch lighter again when
/// tired), a sore area rested two weeks, and the coach told when something
/// hurts or the break was an injury.
Future<void> _answerComeback(
  BuildContext context,
  WidgetRef ref,
  DateTime lastDay,
  int days,
) async {
  final a = await askComeback(context, days: days);
  if (a == null || !context.mounted) return;
  final me = ref.read(currentUserModelProvider).asData?.value;
  final uid = me?.uid ?? ref.read(authStateProvider).asData?.value?.uid;
  ref.read(splitSetupDataProvider.notifier).answerComeback(
        from: lastDay,
        reason: a.reason,
        tired: a.tired,
        pain: a.pain,
        region: a.region,
      );
  if (a.pain && a.region.isNotEmpty && uid != null) {
    unawaited(ref
        .read(exercisePrefsRepositoryProvider)
        .avoidRegion(uid, a.region)
        .catchError((Object _) {}));
  }
  if (a.coachReview) {
    final where =
        a.region.isEmpty ? '' : ' بـ${painRegionLabelAr(a.region)}';
    unawaited(tellCoach(
      ref.read(userRepositoryProvider),
      me,
      title: L.t('👋 Back after a break', '👋 رجع بعد انقطاع'),
      body: a.pain
          ? 'رجع بعد $days يوم${a.reason == 'injury' ? ' (إصابة)' : ''} ولسا عنده وجع$where. رجعته بتبلّش أخف${a.region.isEmpty ? '' : ' وهالمنطقة مرتاحة أسبوعين'} — راجع خطته.'
          : 'رجع بعد $days يوم انقطاع بسبب إصابة. رجعته بتبلّش أخف — راجع خطته.',
    ));
  }
  if (!context.mounted) return;
  AppSnackbar.success(
    context,
    a.coachReview
        ? L.t('Your way back starts lighter, and your coach will look at it.',
            'رجعتك بتبلّش أخف، ومدربك وصله خبر يراجعها.')
        : L.t('Welcome back — the first two weeks are lighter.',
            'أهلاً برجعتك — أول أسبوعين أخف.'),
  );
  // A break for an injury: the health check is where its movements are
  // kept out of the plan.
  if (a.reason == 'injury') {
    await openPlanQuestionnaire(context, mode: QuestionnaireMode.review);
  }
}

class _CheckCard extends StatelessWidget {
  const _CheckCard({
    required this.icon,
    required this.tone,
    required this.title,
    required this.body,
    this.action,
    this.onTap,
    this.secondary,
    this.onSecondary,
  });

  final DuoIcon icon;
  final _Tone tone;
  final String title;
  final String body;

  /// The main button; none for a card that only informs.
  final String? action;
  final VoidCallback? onTap;

  /// A quieter second choice under it ("no, keep my level").
  final String? secondary;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (tone) {
      _Tone.orange => (Hp.orangeText, Hp.orangeBg),
      _Tone.blue => (Hp.blueText, Hp.blueBg),
      _Tone.warn => (Hp.warn, Hp.warnBg),
    };
    // Tinted by its tone, so a note reads as a note and not as one more
    // white card in the stack; the buttons are pills under the text.
    return Container(
      margin: EdgeInsets.fromLTRB(4.4.w, 0, 4.4.w, 1.4.h),
      padding: EdgeInsets.all(3.8.w),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4.5.w),
        border: Border.all(color: fg.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 9.w,
            height: 9.w,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: AppGlyph(icon, size: 15.sp, color: fg),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  body,
                  style: Hp.caption.copyWith(
                    color: Hp.inkSoft,
                    height: 1.5,
                  ),
                ),
                if (action != null || secondary != null) ...[
                  SizedBox(height: 1.2.h),
                  Wrap(
                    spacing: 2.w,
                    runSpacing: 0.8.h,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (action != null)
                        GestureDetector(
                          onTap: onTap,
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4.w,
                              vertical: 0.9.h,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: Hp.line),
                            ),
                            child: Text(
                              action!,
                              style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w900,
                                color: fg,
                              ),
                            ),
                          ),
                        ),
                      if (secondary != null)
                        GestureDetector(
                          onTap: onSecondary,
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 1.w,
                              vertical: 0.9.h,
                            ),
                            child: Text(
                              secondary!,
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.inkSoft,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Weekly check-in ─────────────────────────────────────────────────────────

Future<void> showWeeklyReviewSheet(BuildContext context, DateTime saturday) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _WeeklyReviewSheet(saturday: saturday),
  );
}

class _WeeklyReviewSheet extends ConsumerStatefulWidget {
  const _WeeklyReviewSheet({required this.saturday});

  final DateTime saturday;

  @override
  ConsumerState<_WeeklyReviewSheet> createState() => _WeeklyReviewSheetState();
}

class _WeeklyReviewSheetState extends ConsumerState<_WeeklyReviewSheet> {
  static const _areas = ['chest', 'back', 'shoulders', 'legs', 'arms'];

  int _sleep = -1;
  int _energy = 0;
  final Map<String, int> _sore = {};
  String? _pain; // null = not answered, '' = none
  // «كيف إصابتك؟» — asked while the plan trains around an injury.
  bool _injured = false;
  String _injury = ''; // 'better' | 'same' | 'worse', '' = not answered
  bool _saving = false;

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  bool get _ready =>
      _sleep >= 0 &&
      _energy > 0 &&
      _pain != null &&
      (!_injured || _injury.isNotEmpty);

  String _areaLabel(String a) => switch (a) {
        'chest' => L.t('Chest', 'الصدر'),
        'back' => L.t('Back', 'الظهر'),
        'shoulders' => L.t('Shoulders', 'الأكتاف'),
        'legs' => L.t('Legs', 'الأرجل'),
        _ => L.t('Arms', 'الذراعين'),
      };

  Future<void> _save(
    ({int done, String trend, Map<String, MuscleWeek> muscles}) log,
    int planned,
  ) async {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null || !_ready) return;
    setState(() => _saving = true);
    final soreness = {for (final a in _areas) a: _sore[a] ?? 0};
    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = Navigator.of(context);
    try {
      await ref.read(weeklyReviewRepositoryProvider).save(
            uid,
            saturday: widget.saturday,
            sleepBucket: _sleep,
            energy: _energy,
            soreness: soreness,
            painRegion: _pain ?? '',
            sessionsDone: log.done,
            sessionsPlanned: planned,
            trend: log.trend,
            muscles: log.muscles,
            injuryStatus: _injured ? _injury : '',
          );
      if ((_pain ?? '').isNotEmpty) {
        await ref.read(exercisePrefsRepositoryProvider).avoidRegion(uid, _pain!);
      }
      final tired = WeeklyReview.isFatigued(
        sleepBucket: _sleep,
        energy: _energy,
        soreness: soreness,
      );
      nav.pop();
      // Worse: the plan can't fix that — a doctor or physio should see it,
      // and the coach has been told (functions: onWeeklyReviewWritten).
      if (_injured && _injury == 'worse') {
        messenger?.showSnackBar(SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(L.t(
            'Saved. An injury getting worse needs a doctor or a physiotherapist — please see one. Your coach has been told, and your plan keeps working around it.',
            'انحفظت. إصابة عم تسوء بدها دكتور أو أخصائي علاج طبيعي — راجع حدا لو سمحت. مدربك وصله تنبيه، وخطتك بتضل ماشية حواليها.',
          )),
        ));
        return;
      }
      messenger?.showSnackBar(SnackBar(
        content: Text(tired
            ? L.t(
                'Got it — the coming week is a little lighter so you recover.',
                'تمام — الأسبوع الجاي أخف شوي عشان تتعافى.',
              )
            : L.t('Saved. Keep it up!', 'انحفظت. كمّل هيك!')),
      ));
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.check_card');
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.show(
        context,
        L.t('Couldn\'t save — try again.', 'ما انحفظت، جرّب كمان مرة.'),
        type: SnackType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = ref.watch(splitSetupDataProvider).value;
    final prefs =
        ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs();
    final history = ref.watch(workoutHistoryProvider);
    final catalog =
        ref.watch(firebaseExerciseCatalogProvider).value ?? const {};
    final log = weekFromLog(
      history,
      widget.saturday,
      muscleOf: {
        for (final e in catalog.entries)
          for (final ex in e.value) ex.name: e.key,
      },
    );
    final planned = prefs.isCoach ? 0 : (setup?.daysPerWeek ?? 0);
    final injuries =
        ref.watch(healthScreenProvider).asData?.value.knownInjuryAreas ??
            const <String>[];
    _injured = injuries.isNotEmpty;
    final injuryNames = [
      for (final id in injuries) injuryLabel(id, ar: _isAr),
    ].join(_isAr ? '، ' : ', ');

    final trendText = switch (log.trend) {
      'up' => L.t('Your lifts went up', 'أوزانك طلعت'),
      'down' => L.t('Your lifts slipped a little', 'أوزانك نزلت شوي'),
      'flat' => L.t('Your lifts held', 'أوزانك ثابتة'),
      _ => L.t('Not enough sessions to compare yet',
          'لسا ما في جلسات كفاية للمقارنة'),
    };
    final doneText = planned > 0
        ? L.t('${log.done} of $planned sessions', '${log.done} من $planned حصص')
        : L.t('${log.done} sessions', '${log.done} حصص');

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
        children: [
          Text(L.t('Your week', 'أسبوعك'), style: Hp.title),
          SizedBox(height: 0.4.h),
          Text(_rangeLabel(), style: Hp.caption),
          SizedBox(height: 1.6.h),
          Container(
            padding: EdgeInsets.all(3.6.w),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(3.5.w),
            ),
            child: Row(
              children: [
                AppGlyph(PhosphorIconsDuotone.chartLineUp, size: 17.sp, color: Hp.orangeText),
                SizedBox(width: 2.6.w),
                Expanded(
                  child: Text(
                    '$doneText · $trendText',
                    style: Hp.body.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          _q(L.t('How much did you sleep on average?',
              'كم نمت بالمعدل هالأسبوع؟')),
          _chips<int>(
            selected: _sleep,
            options: {
              0: L.t('Under 6 h', 'أقل من 6'),
              1: L.t('6–7 h', '6–7'),
              2: L.t('7–8 h', '7–8'),
              3: L.t('8 h+', 'أكثر من 8'),
            },
            onTap: (v) => setState(() => _sleep = v),
          ),
          _q(L.t('Your energy in training?', 'طاقتك بالتمرين؟')),
          _chips<int>(
            selected: _energy,
            options: {
              1: L.t('1 · drained', '1 · مهدود'),
              2: '2',
              3: '3',
              4: '4',
              5: L.t('5 · great', '5 · نار'),
            },
            onTap: (v) => setState(() => _energy = v),
          ),
          _q(L.t('Soreness left over?', 'في تعب أو شد باقي؟')),
          for (final a in _areas)
            Padding(
              padding: EdgeInsets.only(bottom: 1.h),
              child: Row(
                children: [
                  SizedBox(
                    width: 22.w,
                    child: Text(
                      _areaLabel(a),
                      style: Hp.body.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Expanded(
                    child: _chips<int>(
                      selected: _sore[a] ?? 0,
                      options: {
                        0: L.t('None', 'لا'),
                        1: L.t('Some', 'شوي'),
                        2: L.t('A lot', 'كثير'),
                      },
                      onTap: (v) => setState(() => _sore[a] = v),
                    ),
                  ),
                ],
              ),
            ),
          _q(L.t('Any new pain this week?', 'في ألم جديد هالأسبوع؟')),
          _chips<String>(
            selected: _pain,
            options: {
              '': L.t('No', 'لا'),
              for (final r in kPainRegions) r.id: _isAr ? r.ar : r.en,
            },
            onTap: (v) => setState(() => _pain = v),
          ),
          if ((_pain ?? '').isNotEmpty) ...[
            SizedBox(height: 1.h),
            Text(
              L.t(
                'Exercises that load this area are left out for two weeks. If the pain is sharp or lasts, see a doctor.',
                'التمارين اللي بتضغط على هالمنطقة بتطلع من خطتك أسبوعين. إذا الألم حاد أو مستمر، راجع دكتور.',
              ),
              style: Hp.caption.copyWith(
                color: Hp.warn,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ],
          if (_injured) ...[
            _q(L.t('How is your injury? ($injuryNames)',
                'كيف إصابتك؟ ($injuryNames)')),
            _chips<String>(
              selected: _injury,
              options: {
                'better': L.t('Better', 'أحسن'),
                'same': L.t('The same', 'نفس الشي'),
                'worse': L.t('Worse', 'أسوأ'),
              },
              onTap: (v) => setState(() => _injury = v),
            ),
            if (_injury == 'worse') ...[
              SizedBox(height: 1.h),
              Text(
                L.t(
                  'Please see a doctor or a physiotherapist. Your coach gets a notification.',
                  'راجع دكتور أو أخصائي علاج طبيعي لو سمحت. ومدربك بيوصله تنبيه.',
                ),
                style: Hp.caption.copyWith(
                  color: Hp.warn,
                  fontWeight: FontWeight.w700,
                  height: 1.45,
                ),
              ),
            ],
          ],
          SizedBox(height: 3.h),
          ElevatedButton(
            onPressed: _ready && !_saving ? () => _save(log, planned) : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: Hp.orange,
              disabledBackgroundColor: Hp.line,
              padding: EdgeInsets.symmetric(vertical: 2.h),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            child: _saving
                ? SizedBox(
                    width: 5.w,
                    height: 5.w,
                    child: const CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    L.t('Save', 'احفظ'),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: _ready ? Hp.onOrange : Hp.muted,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  String _rangeLabel() {
    final end = widget.saturday.add(const Duration(days: 6));
    String d(DateTime x) => '${x.day}/${x.month}';
    return L.t('Sat ${d(widget.saturday)} – Fri ${d(end)}',
        'السبت ${d(widget.saturday)} – الجمعة ${d(end)}');
  }

  Widget _q(String text) => Padding(
        padding: EdgeInsets.only(top: 2.4.h, bottom: 1.h),
        child: Text(text, style: Hp.heading),
      );

  Widget _chips<T>({
    required T? selected,
    required Map<T, String> options,
    required ValueChanged<T> onTap,
  }) {
    return Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        for (final e in options.entries)
          GestureDetector(
            onTap: () => onTap(e.key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding:
                  EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: selected == e.key ? Hp.orange : Hp.fill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                e.value,
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: selected == e.key ? Hp.onOrange : Hp.inkSoft,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
