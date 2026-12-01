part of '../player_dashboard_screen.dart';

// ── Home, after the 2026 mockup ──────────────────────────────────────────────
//
// One scrolling page: a dark hero panel (greeting, date and today's workout
// over a photograph), then white cards on a pale lavender ground — the week,
// today's three rings, the body, food, prepared meals and the coaches.
//
// Every number comes from a provider the app already had; nothing here
// writes anything. Where a value is missing the card says so instead of
// inventing one.

/// The hero panel's two navy-violet stops.
const Color _kHeroTop = Color(0xFF15133A);
const Color _kHeroBottom = Color(0xFF2B2575);

/// The mockup's violet: buttons, ticks, today, the active tab.
const Color _kViolet = Color(0xFF5B47E8);
const Color _kVioletSoft = Color(0xFFEDEAFF);
const LinearGradient _kVioletGradient = LinearGradient(
  begin: AlignmentDirectional.centerStart,
  end: AlignmentDirectional.centerEnd,
  colors: [Color(0xFF7B61FF), Color(0xFF5B47E8)],
);

/// The page under the cards.
const Color _kLavender = Color(0xFFF4F3FB);

/// The hero photograph for today's workout. The dumbbell still life from the
/// mockup is preferred when it is in the bundle; otherwise the photograph for
/// the workout's muscle group, and then nothing but the panel's gradient.
const String _kHomeHeroAsset = 'assets/images/workouts/home_hero.webp';

String _workoutImageFor(RoutineModel? routine) {
  if (routine == null) return 'assets/images/workouts/default.webp';
  final n = '${routine.routineName} ${routine.category}'.toLowerCase();
  const keys = [
    ('chest', 'chest'),
    ('صدر', 'chest'),
    ('back', 'back'),
    ('ظهر', 'back'),
    ('leg', 'legs'),
    ('رجل', 'legs'),
    ('أرجل', 'legs'),
    ('shoulder', 'shoulders'),
    ('كتف', 'shoulders'),
    ('arm', 'arms'),
    ('ذراع', 'arms'),
    ('push', 'push'),
    ('pull', 'pull'),
    ('upper', 'upper_body'),
    ('lower', 'lower_body'),
    ('full', 'full_body'),
    ('core', 'core'),
    ('cardio', 'cardio'),
  ];
  for (final (k, file) in keys) {
    if (n.contains(k)) return 'assets/images/workouts/$file.webp';
  }
  return 'assets/images/workouts/default.webp';
}

/// Rough length of a routine: each set as 45 s of work plus its rest,
/// rounded to five minutes. Null when the routine has no exercises.
int? _estimateMinutes(RoutineModel routine) {
  var seconds = 0;
  for (final e in routine.exercises) {
    final rest = e.restTime > 0 ? e.restTime : 90;
    seconds += e.sets * (45 + rest);
  }
  if (seconds <= 0) return null;
  final minutes = (seconds / 60 / 5).round() * 5;
  return minutes < 5 ? 5 : minutes;
}

String _levelLabel(String level) => switch (level.toLowerCase().trim()) {
  'beginner' => L.t('Beginner', 'مستوى مبتدئ'),
  'advanced' => L.t('Advanced', 'مستوى متقدم'),
  _ => L.t('Intermediate', 'مستوى متوسط'),
};

// ── The hero panel ───────────────────────────────────────────────────────────

/// Header (avatar, greeting, bell, date) and today's workout, on one dark
/// panel that runs behind the status bar.
class _HomeHero extends ConsumerWidget {
  const _HomeHero({required this.header});

  /// The header row, built by the screen (it owns the notifications sheet
  /// and the profile route).
  final Widget header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(todayWorkoutStateProvider);
    final routine = ref.watch(todaysRoutineProvider);
    final level = ref.watch(
      bodyMetricsProvider.select((m) => m.value?.experienceLevel ?? ''),
    );
    final locale = Localizations.localeOf(context).languageCode;
    void toWorkout() => ref.read(bottomNavIndexProvider.notifier).setIndex(1);

    final (String title, String sub, String cta) = switch (state) {
      TodayWorkoutState.scheduled => (
        routine == null
            ? 'todays_workout'.tr(context)
            : localizeWorkoutLabel(routine.routineName, locale),
        [
          if (routine != null && _estimateMinutes(routine) != null)
            L.t(
              '${_estimateMinutes(routine)} min',
              '${_estimateMinutes(routine)} دقيقة',
            ),
          _levelLabel(level),
        ].join('  •  '),
        L.t('Start workout', 'ابدأ التمرين'),
      ),
      TodayWorkoutState.restDay => (
        L.t('Rest day', 'يوم راحة'),
        L.t('Recovery is part of the plan', 'الراحة جزء من الخطة'),
        L.t('View my plan', 'شوف خطتك'),
      ),
      TodayWorkoutState.coachEmpty => (
        L.t('Nothing today', 'ما في تمرين اليوم'),
        L.t('From your coach', 'من مدرّبك'),
        L.t('View my plan', 'شوف خطتك'),
      ),
      TodayWorkoutState.noPlan => (
        L.t('No plan yet', 'لسّا ما في خطة'),
        L.t('Build one in a minute', 'ابنِها بدقيقة'),
        L.t('Build my plan', 'ابنِ خطتك'),
      ),
      TodayWorkoutState.loading => ('…', '', L.t('Workout', 'التمرين')),
    };
    final fallback = state == TodayWorkoutState.restDay
        ? 'assets/images/workouts/rest.webp'
        : _workoutImageFor(routine);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_kHeroTop, _kHeroBottom],
          ),
        ),
        child: Stack(
          children: [
            // The photograph fills the end half of the panel and fades into
            // it towards the words, so the text never sits on the picture.
            PositionedDirectional(
              top: 0,
              bottom: 0,
              end: 0,
              width: 68.w,
              child: ExcludeSemantics(
                child: ShaderMask(
                  shaderCallback: (rect) => LinearGradient(
                    begin: AlignmentDirectional.centerEnd.resolve(
                      Directionality.of(context),
                    ),
                    end: AlignmentDirectional.centerStart.resolve(
                      Directionality.of(context),
                    ),
                    colors: const [
                      Colors.white,
                      Colors.white,
                      Colors.transparent,
                    ],
                    stops: const [0, 0.45, 1],
                  ).createShader(rect),
                  blendMode: BlendMode.dstIn,
                  child: Image.asset(
                    _kHomeHeroAsset,
                    fit: BoxFit.cover,
                    alignment: AlignmentDirectional.centerEnd.resolve(
                      Directionality.of(context),
                    ),
                    cacheWidth: decodePx(context, 68.w),
                    errorBuilder: (_, _, _) => Image.asset(
                      fallback,
                      fit: BoxFit.cover,
                      cacheWidth: decodePx(context, 68.w),
                      color: Colors.black.withValues(alpha: 0.25),
                      colorBlendMode: BlendMode.darken,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: NxSpace.gutter,
                end: NxSpace.gutter,
                top: MediaQuery.paddingOf(context).top + NxSpace.xs,
                // Room for the lavender sheet that overlaps the panel.
                bottom: NxSpace.xxl + NxSpace.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KeyedSubtree(
                    key: tourSectionKeys[TourPractice.homeHeader],
                    child: header,
                  ),
                  SizedBox(height: 14.w),
                  KeyedSubtree(
                    key: tourSectionKeys[TourPractice.homePills],
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 58.w,
                          child: Text(
                            title,
                            maxLines: 2,
                            style: NxType.display.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              height: 1.15,
                            ),
                          ),
                        ),
                        if (sub.isNotEmpty) ...[
                          SizedBox(height: NxSpace.xs),
                          Text(
                            sub,
                            style: NxType.body.copyWith(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontWeight: NxType.emphasis,
                            ),
                          ),
                        ],
                        SizedBox(height: NxSpace.lg),
                        _VioletButton(
                          label: cta,
                          icon: PhosphorIconsDuotone.play,
                          onTap: toWorkout,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The mockup's violet pill: an icon disc and a label.
class _VioletButton extends StatelessWidget {
  const _VioletButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final DuoIcon icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Pressable(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        padding: EdgeInsetsDirectional.only(
          start: NxSpace.xl,
          end: NxSpace.lg,
          top: NxSpace.sm,
          bottom: NxSpace.sm,
        ),
        decoration: BoxDecoration(
          gradient: _kVioletGradient,
          borderRadius: BorderRadius.circular(99),
          boxShadow: [
            BoxShadow(
              color: _kViolet.withValues(alpha: 0.45),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: NxType.heading.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(width: NxSpace.sm),
            AppGlyph(
              icon,
              size: NxIconSize.md,
              color: Colors.white,
              filled: true,
            ),
          ],
        ),
      ),
    ),
  );
}

// ── Section titles and cards ─────────────────────────────────────────────────

/// A section title: violet icon, bold words, and an optional round arrow.
Widget _homeSectionTitle({
  required DuoIcon icon,
  required String title,
  VoidCallback? onTap,
  String? linkLabel,
}) {
  return Padding(
    padding: EdgeInsets.only(bottom: NxSpace.sm),
    child: Row(
      children: [
        AppGlyph(icon, size: NxIconSize.md, color: _kViolet, filled: true),
        SizedBox(width: NxSpace.xs),
        Expanded(
          child: Text(
            title,
            style: NxType.title.copyWith(
              color: _kInk,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        if (onTap != null)
          Semantics(
            button: true,
            label: linkLabel ?? title,
            excludeSemantics: true,
            child: Pressable(
              onTap: onTap,
              child: Container(
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: _kCardShadow,
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.caretRight,
                  matchTextDirection: true,
                  size: NxIconSize.sm,
                  color: _kInk,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// The white card every section sits in.
BoxDecoration get _homeCard => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(5.w),
  boxShadow: [
    BoxShadow(
      color: _kViolet.withValues(alpha: 0.06),
      blurRadius: 24,
      offset: const Offset(0, 10),
    ),
  ],
);

// ── This week ────────────────────────────────────────────────────────────────

/// Saturday to Friday from the workout tab's week pool: a violet tick for a
/// day trained, a ring for today, grey for the rest.
class _WeeklyProgressCard extends ConsumerWidget {
  const _WeeklyProgressCard();

  static const _arDays = ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج'];
  static const _enDays = ['S', 'S', 'M', 'T', 'W', 'T', 'F'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final week = ref.watch(weekPoolProvider);
    final labels = L.code == 'ar' ? _arDays : _enDays;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = DateTime(
      week.weekStart.year,
      week.weekStart.month,
      week.weekStart.day,
    );
    final todayIndex = today.difference(start).inHours ~/ 24;
    void open() => ref.read(bottomNavIndexProvider.notifier).setIndex(1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _homeSectionTitle(
          icon: PhosphorIconsDuotone.chartBar,
          title: L.t('Your week', 'تقدمك الأسبوعي'),
          linkLabel: L.t('Full plan', 'الخطة كاملة'),
          onTap: open,
        ),
        Pressable(
          scale: 0.98,
          onTap: open,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: NxSpace.sm,
              vertical: NxSpace.md,
            ),
            decoration: _homeCard,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < 7; i++)
                  _day(
                    labels[i],
                    i < week.days.length
                        ? week.days[i].outcome
                        : DayOutcome.upcoming,
                    isToday: i == todayIndex,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _day(String label, DayOutcome outcome, {required bool isToday}) {
    final done = outcome == DayOutcome.done;
    final missed = outcome == DayOutcome.rest;
    final size = 10.5.w;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: done ? _kVioletGradient : null,
            color: done
                ? null
                : isToday
                ? _kVioletSoft
                : const Color(0xFFEFEFF5),
            border: isToday && !done
                ? Border.all(color: _kViolet, width: 2)
                : null,
            boxShadow: done
                ? [
                    BoxShadow(
                      color: _kViolet.withValues(alpha: 0.30),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: done
              ? AppGlyph(
                  PhosphorIconsDuotone.check,
                  size: NxIconSize.sm,
                  color: Colors.white,
                )
              : missed
              ? AppGlyph(
                  PhosphorIconsDuotone.x,
                  size: NxIconSize.xs,
                  color: _kMuted.withValues(alpha: 0.6),
                )
              : null,
        ),
        SizedBox(height: NxSpace.xs),
        Text(
          label,
          style: NxType.body.copyWith(
            color: isToday ? _kViolet : _kMuted,
            fontWeight: isToday ? FontWeight.w900 : NxType.emphasis,
          ),
        ),
      ],
    );
  }
}

// ── Today's metrics ──────────────────────────────────────────────────────────

/// Water, steps and calories, each a ring with an icon in it and the figure
/// against its goal underneath. Each opens the place its number lives.
class _TodayMetricsRow extends ConsumerWidget {
  const _TodayMetricsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nutrition = ref.watch(nutritionTodayProvider);
    final cKcal = nutrition['cKcal'] ?? 0;
    final tKcal = nutrition['tKcal'] ?? 0;

    final steps = ref.watch(stepsProvider).asData?.value ?? 0;
    final stepGoal = ref.watch(stepGoalProvider);

    final waterMl = ref.watch(waterTodayProvider).asData?.value ?? 0;
    final waterGoalMl = ref.watch(waterGoalProvider);
    String litres(int ml) {
      final l = ml / 1000;
      return l == l.roundToDouble()
          ? l.toStringAsFixed(1)
          : l.toStringAsFixed(1);
    }

    double frac(int v, int goal) => goal > 0 ? (v / goal).clamp(0.0, 1.0) : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _homeSectionTitle(
          icon: PhosphorIconsDuotone.target,
          title: L.t("Today's metrics", 'مقاييس اليوم'),
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _MetricRingTile(
                  label: L.t('Water', 'الماء'),
                  icon: PhosphorIconsDuotone.drop,
                  color: const Color(0xFF3B82F6),
                  fraction: frac(waterMl, waterGoalMl),
                  value: litres(waterMl),
                  goal: '/ ${litres(waterGoalMl)}',
                  unit: L.t('litres', 'لتر'),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const WaterDetailScreen(),
                    ),
                  ),
                ),
              ),
              SizedBox(width: NxSpace.sm),
              Expanded(
                child: _MetricRingTile(
                  label: L.t('Steps', 'الخطوات'),
                  icon: PhosphorIconsDuotone.footprints,
                  color: _kViolet,
                  fraction: frac(steps, stepGoal),
                  value: _groupedInt(steps),
                  goal: '/ ${_groupedInt(stepGoal)}',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const StepsDetailScreen(),
                    ),
                  ),
                ),
              ),
              SizedBox(width: NxSpace.sm),
              Expanded(
                child: _MetricRingTile(
                  label: L.t('Calories', 'السعرات'),
                  icon: PhosphorIconsDuotone.fire,
                  color: const Color(0xFFF97316),
                  fraction: frac(cKcal, tKcal),
                  value: _groupedInt(cKcal),
                  goal: tKcal > 0 ? '/ ${_groupedInt(tKcal)}' : '',
                  unit: tKcal > 0
                      ? null
                      : 'kcal_upper'.tr(context).toLowerCase(),
                  onTap: () =>
                      ref.read(bottomNavIndexProvider.notifier).setIndex(3),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricRingTile extends StatelessWidget {
  const _MetricRingTile({
    required this.label,
    required this.icon,
    required this.color,
    required this.fraction,
    required this.value,
    required this.goal,
    required this.onTap,
    this.unit,
  });

  final String label;
  final DuoIcon icon;
  final Color color;
  final double fraction;
  final String value;
  final String goal;
  final String? unit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: NxSpace.xs,
          vertical: NxSpace.md,
        ),
        decoration: _homeCard,
        child: Column(
          children: [
            SizedBox(
              width: 18.w,
              height: 18.w,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox.expand(
                    child: CircularProgressIndicator(
                      value: fraction,
                      strokeWidth: 1.6.w,
                      backgroundColor: color.withValues(alpha: 0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                      strokeCap: StrokeCap.round,
                    ),
                  ),
                  AppGlyph(
                    icon,
                    size: NxIconSize.lg,
                    color: color,
                    filled: true,
                  ),
                ],
              ),
            ),
            SizedBox(height: NxSpace.sm),
            Text(
              label,
              style: NxType.caption.copyWith(
                color: _kInk,
                fontWeight: NxType.emphasis,
              ),
            ),
            SizedBox(height: NxSpace.xxs),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: value,
                      style: NxType.title.copyWith(
                        color: _kInk,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (goal.isNotEmpty)
                      TextSpan(
                        text: ' $goal',
                        style: NxType.caption.copyWith(color: _kMuted),
                      ),
                  ],
                ),
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (unit != null)
              Text(unit!, style: NxType.caption.copyWith(color: _kMuted)),
          ],
        ),
      ),
    );
  }
}

// ── Body: weight and the watch ───────────────────────────────────────────────

/// «مؤشراتك»: the weight with its change over the last 30 days and a line of
/// the weigh-ins behind it, then the watch's link state.
class _IndicatorsCard extends ConsumerWidget {
  const _IndicatorsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(bodyMetricsProvider).value ?? const BodyMetrics();
    final history = ref.watch(metricHistoryProvider).asData?.value ?? const [];
    final linked =
        ref.watch(connectedWearableProvider) ||
        (ref.watch(wearableLinkedProvider).asData?.value ?? false);

    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    final recent = history.where((d) => d.date.isAfter(cutoff)).toList();
    final points = [for (final d in recent) d.weight];
    final weight = metrics.weight > 0
        ? metrics.weight
        : (points.isNotEmpty ? points.last : 0.0);
    final change = points.length >= 2 ? weight - points.first : null;
    final kg = L.t('kg', 'كغم');

    void openDevices() => Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const ConnectDeviceScreen()),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _homeSectionTitle(
          icon: PhosphorIconsDuotone.chartBar,
          title: L.t('Your numbers', 'مؤشراتك'),
          linkLabel: L.t('All metrics', 'كل المؤشرات'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const FitnessScoreScreen()),
          ),
        ),
        Container(
          padding: EdgeInsets.all(NxSpace.md),
          decoration: _homeCard,
          child: Column(
            children: [
              Pressable(
                scale: 0.98,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const ProfileScreen(),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 7.w,
                                height: 7.w,
                                decoration: BoxDecoration(
                                  color: _kVioletSoft,
                                  borderRadius: BorderRadius.circular(2.w),
                                ),
                                child: AppGlyph(
                                  PhosphorIconsDuotone.scales,
                                  size: NxIconSize.xs,
                                  color: _kViolet,
                                ),
                              ),
                              SizedBox(width: NxSpace.xs),
                              Flexible(
                                child: Text(
                                  'dash_body_weight'.tr(context),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NxType.heading.copyWith(color: _kInk),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: NxSpace.sm),
                          Text(
                            weight > 0 ? weight.toStringAsFixed(1) : '—',
                            textDirection: TextDirection.ltr,
                            style: NxType.numeral.copyWith(
                              color: _kInk,
                              fontSize: NxType.display.fontSize! * 1.25,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            weight > 0
                                ? kg
                                : L.t('Add your weight', 'سجّل وزنك'),
                            style: NxType.caption.copyWith(
                              color: _kViolet,
                              fontWeight: NxType.emphasis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: NxSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (change != null) ...[
                            Text(
                              '\u202A${change > 0
                                  ? '+'
                                  : change < 0
                                  ? '−'
                                  : ''}'
                              '${change.abs().toStringAsFixed(1)}\u202C $kg',
                              style: NxType.body.copyWith(
                                // Direction only: down green, up orange.
                                color: change <= 0
                                    ? Hp.good
                                    : const Color(0xFFF97316),
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              L.t('in 30 days', 'خلال 30 يوما'),
                              style: NxType.caption.copyWith(color: _kMuted),
                            ),
                          ] else
                            Text(
                              L.t(
                                'Weigh in to see a trend',
                                'سجّل وزنك لتشوف التغيّر',
                              ),
                              textAlign: TextAlign.end,
                              style: NxType.caption.copyWith(color: _kMuted),
                            ),
                          SizedBox(height: NxSpace.xs),
                          SizedBox(
                            height: 15.w,
                            width: double.infinity,
                            child: CustomPaint(
                              painter: _SparkPainter(
                                points: points.length >= 2 ? points : const [],
                                color: _kViolet,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: NxSpace.md),
              // The watch: linked or not, and the way to link it.
              Pressable(
                scale: 0.98,
                onTap: openDevices,
                child: Container(
                  padding: EdgeInsets.all(NxSpace.sm),
                  decoration: BoxDecoration(
                    color: _kLavender,
                    borderRadius: BorderRadius.circular(4.w),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 11.w,
                        height: 11.w,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        child: AppGlyph(
                          PhosphorIconsDuotone.watch,
                          size: NxIconSize.md,
                          color: _kInk,
                        ),
                      ),
                      SizedBox(width: NxSpace.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              L.t('Your watch', 'ساعتك الرياضية'),
                              style: NxType.body.copyWith(
                                color: _kInk,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              L.t(
                                'Activity and heart rate sync on their own',
                                'مزامنة تلقائية للنشاط والنبض',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NxType.caption.copyWith(color: _kMuted),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: NxSpace.xs),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: NxSpace.xs,
                          vertical: NxSpace.xxs,
                        ),
                        decoration: BoxDecoration(
                          color: linked ? Hp.goodBg : _kVioletSoft,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppGlyph(
                              linked
                                  ? PhosphorIconsDuotone.check
                                  : PhosphorIconsDuotone.plus,
                              size: NxIconSize.xs,
                              color: linked ? Hp.goodText : _kViolet,
                            ),
                            SizedBox(width: NxSpace.xxs),
                            Text(
                              linked
                                  ? L.t('Connected', 'متصل')
                                  : L.t('Connect', 'اربط'),
                              style: NxType.caption.copyWith(
                                color: linked ? Hp.goodText : _kViolet,
                                fontWeight: NxType.emphasis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The weigh-ins as a soft violet line with a fill under it and a dot on
/// each point. Draws nothing for fewer than two points.
class _SparkPainter extends CustomPainter {
  const _SparkPainter({required this.points, required this.color});

  final List<double> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    var lo = points.reduce((a, b) => a < b ? a : b);
    var hi = points.reduce((a, b) => a > b ? a : b);
    if (hi - lo < 0.5) {
      lo -= 0.5;
      hi += 0.5;
    }
    final pad = size.height * 0.12;
    Offset at(int i) => Offset(
      size.width * i / (points.length - 1),
      pad + (size.height - 2 * pad) * (1 - (points[i] - lo) / (hi - lo)),
    );

    final line = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < points.length; i++) {
      final p0 = at(i - 1);
      final p1 = at(i);
      final mx = (p0.dx + p1.dx) / 2;
      line.cubicTo(mx, p0.dy, mx, p1.dy, p1.dx, p1.dy);
    }
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    // A dot on a few points, not on every daily weigh-in.
    final step = (points.length / 5).ceil().clamp(1, points.length);
    for (var i = 0; i < points.length; i += step) {
      canvas.drawCircle(at(i), 3, Paint()..color = color);
    }
    canvas.drawCircle(at(points.length - 1), 3.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      !listEquals(old.points, points) || old.color != color;
}

// ── Nutrition ────────────────────────────────────────────────────────────────

/// Today's protein, carbs and fat against the day's plan, as three bars.
/// The targets are the sum of today's planned meals; with no plan the bar
/// shows grams eaten alone.
class _NutritionMacrosCard extends ConsumerWidget {
  const _NutritionMacrosCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eaten = ref.watch(macroTotalsProvider(KcalRange.day));
    final meals = ref.watch(todaysMealsProvider);
    var tP = 0, tC = 0, tF = 0;
    for (final m in meals) {
      tP += m.protein;
      tC += m.carbs;
      tF += m.fat;
    }
    final g = L.t('g', 'غ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _homeSectionTitle(
          icon: PhosphorIconsDuotone.forkKnife,
          title: L.t('Nutrition', 'التغذية'),
          linkLabel: L.t('All nutrition', 'كل التغذية'),
          onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(3),
        ),
        Pressable(
          scale: 0.98,
          onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(3),
          child: Container(
            padding: EdgeInsets.all(NxSpace.md),
            decoration: _homeCard,
            child: Column(
              children: [
                _macroRow(
                  L.t('Protein', 'البروتين'),
                  PhosphorIconsDuotone.egg,
                  eaten.protein,
                  tP,
                  g,
                ),
                SizedBox(height: NxSpace.md),
                _macroRow(
                  L.t('Carbs', 'الكربوهيدرات'),
                  PhosphorIconsDuotone.grains,
                  eaten.carbs,
                  tC,
                  g,
                ),
                SizedBox(height: NxSpace.md),
                _macroRow(
                  L.t('Fat', 'الدهون'),
                  PhosphorIconsDuotone.dropHalf,
                  eaten.fat,
                  tF,
                  g,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _macroRow(
    String label,
    DuoIcon icon,
    int grams,
    int target,
    String g,
  ) {
    final fraction = target > 0 ? (grams / target).clamp(0.0, 1.0) : 0.0;
    return Row(
      children: [
        AppGlyph(icon, size: NxIconSize.sm, color: _kInk),
        SizedBox(width: NxSpace.xs),
        SizedBox(
          width: 24.w,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NxType.body.copyWith(
              color: _kInk,
              fontWeight: NxType.emphasis,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 2.w,
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: ColoredBox(color: Color(0xFFECEBF5)),
                  ),
                  FractionallySizedBox(
                    widthFactor: fraction.toDouble(),
                    alignment: AlignmentDirectional.centerStart,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(gradient: _kVioletGradient),
                      child: SizedBox.expand(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(width: NxSpace.sm),
        SizedBox(
          width: 18.w,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$grams',
                  style: NxType.body.copyWith(
                    color: _kInk,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (target > 0)
                  TextSpan(
                    text: ' / $target',
                    style: NxType.caption.copyWith(color: _kMuted),
                  ),
                TextSpan(
                  text: ' $g',
                  style: NxType.caption.copyWith(color: _kMuted),
                ),
              ],
            ),
            textAlign: TextAlign.end,
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}

// ── Prepared meals ───────────────────────────────────────────────────────────

/// «وجبات جاهزة توصلك» on the meal photograph, with «اطلب الآن». Shown only
/// while a kitchen is open for orders, like MealMarketEntry.
class _MealPromoBanner extends ConsumerWidget {
  const _MealPromoBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(mealMarketAvailableProvider).asData?.value != true) {
      return const SizedBox.shrink();
    }
    final dir = Directionality.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: NxSpace.xl),
      child: Pressable(
        scale: 0.98,
        onTap: () => context.push('/meal_market'),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5.w),
          child: SizedBox(
            height: 46.w,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xFF1B1A22)),
                // The plate sits on the photograph's left; in English the
                // words go left, so the photograph is mirrored.
                Transform.flip(
                  flipX: dir == TextDirection.ltr,
                  child: Image.asset(
                    MealMarketEntry.bannerAsset,
                    fit: BoxFit.cover,
                    alignment: Alignment.centerLeft,
                    cacheWidth: decodePx(context, 100.w),
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: [
                        Color(0xE6101018),
                        Color(0x99101018),
                        Color(0x00101018),
                      ],
                      stops: [0, 0.45, 0.75],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(NxSpace.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 44.w,
                        child: Text(
                          L.t('Prepared meals, delivered', 'وجبات جاهزة توصلك'),
                          style: NxType.title.copyWith(
                            fontSize: NxType.title.fontSize! * 1.15,
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            height: 1.15,
                          ),
                        ),
                      ),
                      SizedBox(height: NxSpace.xxs),
                      Text(
                        L.t('Balanced for your goal', 'متوازنة حسب هدفك'),
                        style: NxType.body.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                      SizedBox(height: NxSpace.sm),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: NxSpace.md,
                          vertical: NxSpace.xs,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              L.t('Order now', 'اطلب الآن'),
                              style: NxType.body.copyWith(
                                color: _kInk,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(width: NxSpace.xs),
                            AppGlyph(
                              PhosphorIconsDuotone.arrowRight,
                              matchTextDirection: true,
                              size: NxIconSize.sm,
                              color: _kInk,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Coaches ──────────────────────────────────────────────────────────────────

/// One coach tile: picture with a presence dot, name, one line under it.
class _CoachTile extends StatelessWidget {
  const _CoachTile({
    required this.picture,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.dot,
  });

  final Widget picture;
  final String title;
  final String subtitle;
  final Color? dot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(NxSpace.sm),
        decoration: _homeCard,
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                SizedBox(
                  width: 12.w,
                  height: 12.w,
                  child: ClipOval(child: picture),
                ),
                if (dot != null)
                  PositionedDirectional(
                    bottom: 0,
                    start: 0,
                    child: Container(
                      width: 3.4.w,
                      height: 3.4.w,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(width: NxSpace.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.body.copyWith(
                      color: _kInk,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.caption.copyWith(color: _kMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
