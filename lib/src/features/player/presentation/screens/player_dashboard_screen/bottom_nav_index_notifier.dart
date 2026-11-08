part of '../player_dashboard_screen.dart';

// ── Dashboard palette — "clean athletic" ─────────────────────────────────────
// The player's own identity, distinct from the kitchen's warm cream: an ice
// ground, white cards, deep navy for text and for the ONE dark surface on the
// page (today's workout), and the NEXUS orange kept for actions and for
// food. Blue means body (weight). Measured on white: ink 16:1, muted 5.4:1,
// link blue 5.7:1, orange-ink 5.2:1; navy on the orange button 6.0:1.
const Color _kInk = Hp.ink; // deep navy — text, icons, the header

const Color _kMuted = Hp.muted; // secondary text

const Color _kLine = Hp.line; // hairlines, empty bars

const Color _kFill = Hp.fill; // insets, chips, quiet buttons

const Color _kGround = Hp.ground; // the page

const Color _kBlue = Hp.blue; // body metrics — fills and lines

const Color _kBlueText = Hp.blue; // indigo as text on white

const Color _kBlueBg = Hp.blueBg;

const Color _kAccentInk = Hp.blue; // indigo as text on white

const Color _kAccent = Hp.blue; // indigo — buttons, today, active tab

const Color _kOnHeroMuted = Hp.onHeroMuted; // quiet text on the navy header

const Color _kNavInactive = Color(0xFF9CA3AF); // bottom bar, tabs not open

// One colour per stat: calories orange, steps indigo, workout green.
const Color _kCalories = Color(0xFFF59E0B);

const Color _kSteps = Hp.blue;

const Color _kWorkout = Hp.good;

const Color _kWater = Color(0xFF2563EB); // the water screen's blue

const Color _kMissed = Color(0xFFF87171); // a soft red for missed days

const Color _kOnline = Hp.good;

const Color _kWarn = Hp.warn;

const Color _kWarnBg = Hp.warnBg;

const Color _kDanger = Color(0xFFB42318);

const Color _kDangerBg = Color(0xFFFEECEB);

// Macro colours, mirroring NexusPalette.protein/carbs/fat so the chart here
// and the nutrition tab agree.
const Color _kProtein = Color(0xFF147C8C);

const Color _kCarbs = Color(0xFFB8730E);

const Color _kFat = Color(0xFFC7433F);

// Shadows tinted navy rather than black — two layers, contact and ambient.
final List<BoxShadow> _kCardShadow = [
  BoxShadow(
    color: _kInk.withValues(alpha: 0.04),
    blurRadius: 2,
    offset: const Offset(0, 1),
  ),
  BoxShadow(
    color: _kInk.withValues(alpha: 0.06),
    blurRadius: 18,
    offset: const Offset(0, 8),
  ),
];

BoxDecoration get _cardDecoration => BoxDecoration(
  color: Colors.white,
  borderRadius: NxRadius.lgAll,
  boxShadow: _kCardShadow,
);

// Type, in the player's navy — sizes from the shared scale.
TextStyle get _title => NxType.title.copyWith(color: _kInk);

TextStyle get _label => NxType.caption.copyWith(color: _kMuted);

TextStyle get _number => NxType.display.copyWith(
  color: _kInk,
  fontFeatures: const [FontFeature.tabularFigures()],
);

TextStyle get _unit => NxType.caption.copyWith(
  color: _kMuted,
  fontWeight: NxType.emphasis,
  letterSpacing: 0,
);

class BottomNavIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

  /// One selection tick per real tab change — not on a re-tap of the tab
  /// already showing, and not from code that moves the tab for the player.
  void select(int index) {
    if (index == state) return;
    HapticFeedback.selectionClick();
    state = index;
  }

  void setIndex(int index) => state = index;
}

final bottomNavIndexProvider = NotifierProvider<BottomNavIndexNotifier, int>(
  BottomNavIndexNotifier.new,
);

final todaysRoutineProvider = Provider<RoutineModel?>((ref) {
  final planPrefs = ref.watch(planSourceProvider).asData?.value;
  final now = DateTime.now();

  // ── COACH PLAN ────────────────────────────────────────────────────────────
  // A player following the coach's plan sees ONLY the coach's workout for the
  // real weekday. We deliberately do NOT look at the player's own split_setup /
  // generated plan here, so the two plans can never blend — e.g. the coach
  // routine getting mapped onto the self-plan's day/rest schedule. Full switch:
  // coach source → coach data only.
  if (planPrefs?.isCoach ?? false) {
    return ref
        .watch(coachPlanProvider)
        .asData
        ?.value
        .routineFor(_weekdayCode(now));
  }

  // ── SELF PLAN ─────────────────────────────────────────────────────────────
  // The player's own generated plan only — coach data is never consulted here.
  final hasPlan = ref.watch(splitSetupStatusProvider).value ?? false;
  if (!hasPlan) return null;

  final setupData =
      ref.watch(splitSetupDataProvider).value ??
      SplitSetupData(planStartDate: DateTime.now());
  final planStartDate = setupData.planStartDate ?? DateTime.now();
  final generatedPlan = ref.watch(generatedPlanProvider);

  final differenceInDays = DateTime(now.year, now.month, now.day)
      .difference(
        DateTime(planStartDate.year, planStartDate.month, planStartDate.day),
      )
      .inDays;
  // Plan hasn't started yet — no workout today (BUG-3 fix).
  if (differenceInDays < 0) return null;
  final todayIndex = differenceInDays % 7;

  // Guard against plans shorter than 7 days (BUG-2 fix — RangeError).
  final today = todayIndex < generatedPlan.length
      ? generatedPlan[todayIndex]
      : null;
  final routineId = today?.assignedRoutineId;

  if (today == null || today.isRest || routineId == null) {
    return null;
  }

  final generatedRoutines = ref.watch(generatedRoutinesProvider);
  final generated = generatedRoutines[routineId];
  if (generated != null) return generated;

  final routinesAsync = ref.watch(msRoutinesProvider);
  return routinesAsync.maybeWhen(
    data: (routines) {
      // Unknown routineId → show "no workout" rather than an arbitrary
      // unrelated routine (BUG-4 fix — was `routines.first`).
      try {
        return routines.firstWhere((r) => r.id == routineId);
      } catch (caught) {
        logIgnoredError(caught, 'player.bottom_nav_index_notifier');
        return null;
      }
    },
    orElse: () => null,
  );
});

/// WHY there is no workout today.
///
/// todaysRoutineProvider returns null for three unrelated reasons, and the card
/// used to print the same sentence for all of them — "No Workout Scheduled ·
/// Tap to create a smart workout plan". For a player on a REST DAY that is
/// simply wrong: they have a plan, today is deliberately off, and the app was
/// telling them to go build the thing they already built.
enum TodayWorkoutState {
  /// The plan is still arriving — say nothing about today yet.
  loading,

  /// A routine exists for today.
  scheduled,

  /// The player has never set up a plan.
  noPlan,

  /// They have a plan and today is a rest day in it.
  restDay,

  /// They follow a coach who left this weekday empty.
  coachEmpty,
}

final todayWorkoutStateProvider = Provider<TodayWorkoutState>((ref) {
  if (ref.watch(todaysRoutineProvider) != null) {
    return TodayWorkoutState.scheduled;
  }
  // todaysRoutineProvider is also null while its sources load, and a player
  // with a plan used to see «ما عندك خطة» flash on every cold start before
  // their workout replaced it. Loading is its own answer.
  final planSource = ref.watch(planSourceProvider);
  if (planSource.isLoading && !planSource.hasValue) {
    return TodayWorkoutState.loading;
  }
  final planPrefs = planSource.asData?.value;
  if (planPrefs?.isCoach ?? false) {
    final coachPlan = ref.watch(coachPlanProvider);
    if (coachPlan.isLoading && !coachPlan.hasValue) {
      return TodayWorkoutState.loading;
    }
    return TodayWorkoutState.coachEmpty;
  }

  final status = ref.watch(splitSetupStatusProvider);
  if (status.isLoading && !status.hasValue) return TodayWorkoutState.loading;
  final hasPlan = status.value ?? false;
  return hasPlan ? TodayWorkoutState.restDay : TodayWorkoutState.noPlan;
});

String _weekdayCode(DateTime date) {
  const weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  return weekdays[date.weekday - 1];
}

/// Whether the home tab is scrolled past its large date title. Drives the
/// compact «اليوم» header and Bevel's collapsed bottom bar.
final _homeScrolledProvider = NotifierProvider<_HomeScrolled, bool>(
  _HomeScrolled.new,
);

class _HomeScrolled extends Notifier<bool> {
  @override
  bool build() => false;

  void setScrolled(bool value) {
    if (state != value) state = value;
  }
}
