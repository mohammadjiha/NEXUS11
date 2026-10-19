import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/nexus_athletic.dart';
import '../auth/data/auth_repository.dart';
import '../player/presentation/screens/player_dashboard_screen.dart'
    show bottomNavIndexProvider;
import '../smart_workout/models/routine_model.dart';
import 'app_tour_state.dart';
import 'tour_spotlight.dart';

/// «جولة NEXUS», on the live app — no slides. The real bottom bar lights up
/// on home, one tab at a time:
///  1. «التمرين»: the player taps it, and the real workout screen opens on a
///     practice exercise ([tourPracticeRoutine], ActiveSessionScreen.practice)
///     where they log one set. Nothing of it is saved.
///  2. Back on home, the other tabs are shown from outside — «الرئيسية»,
///     «التغذية», «المركز», «المجتمع» — each lit with a line on what is in
///     it and «التالي», without opening it.
/// Then it is marked seen and the player lands on the Workout tab to start.
/// «تخطّي الجولة» on every step ends it (also marked seen).

/// Where the tour is.
enum TourPractice { off, tapWorkout, home, nutrition, hub, community }

/// The tabs shown from outside, in order, and their bottom-bar index.
const kTourTabSteps = [
  (step: TourPractice.home, tab: 0),
  (step: TourPractice.nutrition, tab: 3),
  (step: TourPractice.hub, tab: 2),
  (step: TourPractice.community, tab: 4),
];

/// After [s] in the walk of the tabs; null after the last one.
TourPractice? nextTourTab(TourPractice s) {
  final i = kTourTabSteps.indexWhere((e) => e.step == s);
  return i < 0 || i == kTourTabSteps.length - 1 ? null : kTourTabSteps[i + 1].step;
}

class TourPracticeNotifier extends Notifier<TourPractice> {
  @override
  TourPractice build() => TourPractice.off;

  void set(TourPractice s) => state = s;
}

final tourPracticeProvider =
    NotifierProvider<TourPracticeNotifier, TourPractice>(TourPracticeNotifier.new);

/// The bottom bar's tabs by index — what the spotlight lights.
final tourTabKeys = List.generate(5, (i) => GlobalKey(debugLabel: 'tourTab$i'));

/// The exercise practised on. Its id starts with neither gen_ nor custom_,
/// so the session's plan rules leave it alone.
RoutineModel tourPracticeRoutine() => RoutineModel(
  id: 'tour_practice',
  category: 'tour',
  routineName: L.t('Practice', 'تجربة'),
  description: '',
  exercises: [
    RoutineExercise(
      name: 'Flat Bench Press',
      displayName: L.t('Bench press', 'ضغط صدر'),
      muscleGroup: 'Chest',
      sets: 3,
      reps: '8-12',
      weight: 20,
      restTime: 90,
      targetRir: 2,
    ),
  ],
);

/// Starts the tour: home, with the Workout tab lit. From anywhere — the
/// dashboard's first frame, the home card, settings.
void startTour(BuildContext context, WidgetRef ref) {
  ref.read(bottomNavIndexProvider.notifier).setIndex(0);
  ref.read(tourPracticeProvider.notifier).set(TourPractice.tapWorkout);
  context.go('/dashboard');
}

/// Finished or skipped.
Future<void> markTourSeen(WidgetRef ref) async {
  final uid = ref.read(authStateProvider).asData?.value?.uid;
  if (uid == null) return;
  try {
    await ref.read(appTourRepositoryProvider).markSeen(uid);
  } catch (_) {}
}

/// On the dashboard, over everything: lights the real Workout tab while the
/// tour waits for the tap, opens the practice workout, then walks the other
/// tabs. Draws nothing otherwise.
class TourWorkoutCoach extends ConsumerWidget {
  const TourWorkoutCoach({super.key});

  Future<void> _practice(BuildContext context, WidgetRef ref) async {
    // false: they skipped the tour from the workout screen.
    final goOn = await context.push<bool>('/tour_practice');
    if (goOn == false) {
      unawaited(markTourSeen(ref));
      return;
    }
    if (!context.mounted) return;
    ref.read(bottomNavIndexProvider.notifier).setIndex(0);
    ref.read(tourPracticeProvider.notifier).set(kTourTabSteps.first.step);
  }

  void _skip(WidgetRef ref) {
    ref.read(tourPracticeProvider.notifier).set(TourPractice.off);
    unawaited(markTourSeen(ref));
  }

  void _next(BuildContext context, WidgetRef ref, TourPractice s) {
    final next = nextTourTab(s);
    ref.read(tourPracticeProvider.notifier).set(next ?? TourPractice.off);
    if (next == null) {
      // Done: on to their plan.
      unawaited(markTourSeen(ref));
      ref.read(bottomNavIndexProvider.notifier).setIndex(1);
    }
  }

  ({String title, String body}) _text(TourPractice s, bool coach) =>
      switch (s) {
        TourPractice.home => (
            title: L.t('Home', 'الرئيسية'),
            body: L.t(
              'Today\'s workout, your weight and steps, your streak and records — your day at a glance.',
              'تمرين اليوم، وزنك وخطواتك، وسلسلتك وأرقامك — يومك كله بنظرة وحدة.'),
          ),
        TourPractice.nutrition => (
            title: L.t('Nutrition', 'التغذية'),
            body: L.t(
              'Your calories and macros for the day and the meals of your plan — log what you eat in a tap.',
              'سعراتك وموادك الغذائية لليوم ووجبات خطتك — سجّل اللي بتاكله بكبسة.'),
          ),
        TourPractice.hub => (
            title: L.t('Hub', 'المركز'),
            body: coach
                ? L.t(
                    'Message your coach, the AI tools — food scanner, form coach, assistant — your profile, the shop and the exercise library.',
                    'راسل مدربك، وأدوات الذكاء — ماسح الأكل، مدرب الأداء، والمساعد — وملفك والمتجر ومكتبة التمارين.')
                : L.t(
                    'The AI tools — food scanner, form coach, assistant — your profile, the shop and the exercise library.',
                    'أدوات الذكاء — ماسح الأكل، مدرب الأداء، والمساعد — وملفك والمتجر ومكتبة التمارين.'),
          ),
        _ => (
            title: L.t('Community', 'المجتمع'),
            body: L.t(
              'Follow your gym, share your achievements, and pick a workout buddy to keep each other going.',
              'تابع ناديك، شارك إنجازاتك، واختار رفيق التزام تشجّعوا بعض.'),
          ),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(bottomNavIndexProvider, (_, tab) {
      if (tab == 1 && ref.read(tourPracticeProvider) == TourPractice.tapWorkout) {
        ref.read(tourPracticeProvider.notifier).set(TourPractice.off);
        unawaited(_practice(context, ref));
      }
    });
    final s = ref.watch(tourPracticeProvider);
    if (s == TourPractice.off) return const SizedBox.shrink();
    if (s == TourPractice.tapWorkout) {
      return Positioned.fill(
        child: TourSpotlight(
          key: const ValueKey('tour-workout'),
          target: tourTabKeys[1],
          title: L.t('Welcome to NEXUS — tap «Workout»',
              'أهلاً فيك بـ NEXUS — اضغط على «التمرين»'),
          body: L.t(
            'A quick tour on the app itself. Your plan and your workouts live here — tap it, and log your first set.',
            'جولة سريعة على التطبيق نفسه. هون بتلاقي خطتك وتمارينك — اضغط عليه وسجّل أول جولة.'),
          onSkip: () => _skip(ref),
        ),
      );
    }
    final at = kTourTabSteps.indexWhere((e) => e.step == s);
    final coach = (ref.watch(currentUserModelProvider).asData?.value
                ?.assignedCoachUid ?? '')
        .isNotEmpty;
    final txt = _text(s, coach);
    final last = at == kTourTabSteps.length - 1;
    return Positioned.fill(
      child: TourSpotlight(
        key: ValueKey(s),
        target: tourTabKeys[kTourTabSteps[at].tab],
        // From outside: the tab is shown, not opened.
        targetTappable: false,
        title: '${txt.title} · ${L.t('${at + 1} of ${kTourTabSteps.length}', '${at + 1} من ${kTourTabSteps.length}')}',
        body: txt.body,
        onSkip: () => _skip(ref),
        action: FilledButton(
          onPressed: () => _next(context, ref, s),
          style: FilledButton.styleFrom(backgroundColor: Ax.orange),
          child: Text(
              last ? L.t("Let's start", 'يلا نبلّش') : L.t('Next', 'التالي'),
              style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.onOrange)),
        ),
      ),
    );
  }
}
