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

/// «جولة NEXUS», on the live app — no slides. Everything it points at is the
/// real thing, lit by a spotlight (tour_spotlight.dart):
///  1. «التمرين»: the player taps the real tab, and the real workout screen
///     opens on a practice exercise ([tourPracticeRoutine],
///     ActiveSessionScreen.practice) where they log one set. Nothing of it
///     is saved.
///  2. Back on the Workout tab, its sections one by one — the log, the plan
///     settings, the week, NEXUS Scan, the plan's cards, today's workout,
///     what's next and the history. The most of the tour.
///  3. Then each other tab: the player taps it on the real bottom bar, and
///     its sections are lit the same way — Home, Nutrition, Community. Home
///     ends on its bar as it is once scrolled («اسأل المدرب الذكي») and on
///     the «+», where the Hub's tools live now.
/// Each section is scrolled into view before it is lit; one the player's
/// screen doesn't have (no plan yet, a coach's plan, nothing to warn about)
/// is passed over. The last «يلا نبلّش» marks the tour seen and opens the
/// Workout tab; «تخطّي الجولة» on any step ends it (also marked seen).

/// Where the tour is.
enum TourPractice {
  off,
  tapWorkout,
  // The Workout tab.
  wLog,
  wEdit,
  wWeek,
  // In the tab's order, top to bottom.
  wChecks,
  wToday,
  wBlock,
  wIntro,
  wScan,
  wVolume,
  wUpcoming,
  wHistory,
  // Home.
  tapHome,
  homeHeader,
  homePills,
  homeRings,
  homeMetrics,
  homeCoaches,
  homeAsk,
  homePlus,
  // Hub.
  tapHub,
  hubAi,
  hubLife,
  hubSupport,
  // Nutrition.
  tapNutrition,
  nPlan,
  nTools,
  nMacros,
  nMeals,
  // Community.
  tapCommunity,
  cSwitch,
  cTabs,
  cAdd,
}

/// The steps after the practice set, in order. The Hub's steps are left
/// out: it has no tab in the bar any more (its tools are in the «+»).
final kTourSteps = TourPractice.values
    .sublist(2)
    .where((s) => !const {
          TourPractice.tapHub,
          TourPractice.hubAi,
          TourPractice.hubLife,
          TourPractice.hubSupport,
          // The home bar no longer collapses on scroll.
          TourPractice.homeAsk,
        }.contains(s))
    .toList();

/// A step where the player taps a tab on the real bottom bar.
bool tourStepIsTap(TourPractice s) => const {
      TourPractice.tapWorkout,
      TourPractice.tapHome,
      TourPractice.tapHub,
      TourPractice.tapNutrition,
      TourPractice.tapCommunity,
    }.contains(s);

/// The bottom-bar tab a step is on (or, for a tap step, the one to tap).
int tourStepTab(TourPractice s) {
  final i = s.index;
  if (i < TourPractice.tapHome.index) return 1;
  if (i < TourPractice.tapHub.index) return 0;
  if (i < TourPractice.tapNutrition.index) return 2;
  if (i < TourPractice.tapCommunity.index) return 3;
  return 4;
}

/// After [s]; null after the last one.
TourPractice? nextTourStep(TourPractice s) {
  final i = kTourSteps.indexOf(s);
  return i < 0 || i == kTourSteps.length - 1 ? null : kTourSteps[i + 1];
}

/// The tour's state, and how it moves.
class TourPracticeNotifier extends Notifier<TourPractice> {
  @override
  TourPractice build() => TourPractice.off;

  void set(TourPractice s) => state = s;

  /// Moves to [s]. A section step opens its tab, waits for the section to
  /// be on screen, scrolls it into view — the spotlight holds the touches
  /// that would scroll — or passes over it when this player's screen
  /// doesn't have it.
  void show(TourPractice s) {
    final from = state;
    state = s;
    if (tourStepIsTap(s)) return;
    ref.read(bottomNavIndexProvider.notifier).setIndex(tourStepTab(s));
    // A tab that has just opened may still be loading: give it a moment.
    // The next section on the same tab is either there or not.
    final fresh = tourStepIsTap(from) || tourStepTab(from) != tourStepTab(s);
    unawaited(_reveal(s, tries: fresh ? 30 : 3));
  }

  Future<void> _reveal(TourPractice s, {required int tries}) async {
    for (var i = 0; i < tries; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (state != s) return;
      final at = tourSectionKeys[s]?.currentContext;
      final box = at?.findRenderObject();
      if (at != null &&
          at.mounted &&
          box is RenderBox &&
          box.hasSize &&
          box.size.height >= 8) {
        await Scrollable.ensureVisible(at,
            alignment: 0.1, duration: const Duration(milliseconds: 350));
        return;
      }
    }
    if (state == s) next();
  }

  void next() {
    final n = nextTourStep(state);
    if (n != null) {
      show(n);
    } else {
      // Done: on to their plan.
      skip();
      ref.read(bottomNavIndexProvider.notifier).setIndex(1);
    }
  }

  /// Ended, finished or skipped: it doesn't open by itself again.
  void skip() {
    state = TourPractice.off;
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return;
    unawaited(ref
        .read(appTourRepositoryProvider)
        .markSeen(uid)
        .catchError((Object _) {}));
  }
}

final tourPracticeProvider =
    NotifierProvider<TourPracticeNotifier, TourPractice>(TourPracticeNotifier.new);

/// The bottom bar's tabs by index — what the tap steps light.
final tourTabKeys = List.generate(5, (i) => GlobalKey(debugLabel: 'tourTab$i'));

/// The sections the tour lights, by step — put on the real widgets with
/// [KeyedSubtree] or `key:`.
final tourSectionKeys = {
  for (final s in kTourSteps)
    if (!tourStepIsTap(s)) s: GlobalKey(debugLabel: 'tour-${s.name}'),
};

/// [s]'s key for a screen that can be stacked twice in a navigator (the
/// nutrition tab's): only the one on top carries it, so it stays unique.
GlobalKey? tourKeyIfTop(BuildContext context, TourPractice s) =>
    (ModalRoute.of(context)?.isCurrent ?? true) ? tourSectionKeys[s] : null;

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

/// On the dashboard, over everything: the tour's spotlight and its card.
/// Draws nothing when the tour is off.
class TourWorkoutCoach extends ConsumerWidget {
  const TourWorkoutCoach({super.key});

  Future<void> _practice(BuildContext context, WidgetRef ref) async {
    final tour = ref.read(tourPracticeProvider.notifier);
    // false: they skipped the tour from the workout screen.
    final goOn = await context.push<bool>('/tour_practice');
    if (goOn == false) {
      tour.skip();
      return;
    }
    tour.show(kTourSteps.first);
  }

  ({String title, String body}) _text(TourPractice s, bool coach) =>
      switch (s) {
        TourPractice.wLog => (
            title: L.t('Your log', 'سجلّك'),
            body: L.t(
              'Every workout you have finished, set by set.',
              'كل تمرين خلّصته، جولة جولة.'),
          ),
        TourPractice.wEdit => (
            title: L.t('Your plan settings', 'إعدادات خطتك'),
            body: L.t(
              'Change your days, your goal or your equipment, and your plan is built again.',
              'غيّر أيامك أو هدفك أو أجهزتك، وخطتك بتنبنى من جديد.'),
          ),
        TourPractice.wWeek => (
            title: L.t('Your week', 'أسبوعك'),
            body: L.t(
              'The days of this week: today in orange, and a mark under each day you trained.',
              'أيام هالأسبوع: اليوم بالبرتقالي، وتحت كل يوم تمرّنت فيه علامة.'),
          ),
        TourPractice.wScan => (
            title: 'NEXUS Scan',
            body: L.t(
              'Scan the machine in front of you at the gym: its exercises and a video of how to use it.',
              'امسح الجهاز اللي قدامك بالنادي: بيفرجيك تمارينه وفيديو طريقة استعماله.'),
          ),
        TourPractice.wChecks => (
            title: L.t('Notes on your plan', 'تنبيهات خطتك'),
            body: L.t(
              'An injury the plan works around, questions left to answer, the weekly check-in — they show up here when there is something to know.',
              'إصابة الخطة ماشية حواليها، أسئلة باقية، أو مراجعة الأسبوع — بتطلع هون لما في شي لازم تعرفه.'),
          ),
        TourPractice.wIntro => (
            title: L.t('Your first week', 'أسبوع التعرّف'),
            body: L.t(
              'Easy weights to start. Log your reps and how many you had left — from next week the weights come from what you actually did.',
              'أوزان مريحة للبداية. سجّل العدّات وقديش ضل فيك — من الأسبوع الجاي الأوزان بتنحسب من أدائك الحقيقي.'),
          ),
        TourPractice.wBlock => (
            title: L.t('Your cycle', 'دورتك'),
            body: L.t(
              'Your plan runs in 5-week cycles with one lighter week. This is where you are in it.',
              'خطتك ماشية بدورات 5 أسابيع، فيها أسبوع أخف. هون بتشوف وين وصلت.'),
          ),
        TourPractice.wVolume => (
            title: L.t('Sets per muscle', 'جولات كل عضلة'),
            body: L.t(
              'How many sets each muscle got this week, next to what your plan asks for.',
              'قديش جولة أخدت كل عضلة هالأسبوع، جنب اللي بتطلبه خطتك.'),
          ),
        TourPractice.wToday => (
            title: L.t('Today\'s workout', 'تمرين اليوم'),
            body: L.t(
              'Pick any workout left this week and start it. Inside, you log the weight and reps of each set — just like you tried.',
              'اختار أي تمرين باقي هالأسبوع وابدأه. جوّا بتسجّل وزن وعدّات كل جولة — متل ما جرّبت.'),
          ),
        TourPractice.wUpcoming => (
            title: L.t('Coming up', 'الجاي'),
            body: L.t(
              'The workouts left this week. Tap one for its exercises.',
              'التمارين الباقية هالأسبوع. اضغط على أي واحد لتشوف تمارينه.'),
          ),
        TourPractice.wHistory => (
            title: L.t('Your last workouts', 'آخر تمارينك'),
            body: L.t(
              'Your recent sessions at a glance — the whole log is behind the clock button at the top.',
              'جلساتك الأخيرة بلمحة — والسجل الكامل من زر الساعة فوق.'),
          ),
        TourPractice.tapHome => (
            title: L.t('Tap «Home»', 'اضغط على «الرئيسية»'),
            body: L.t('Now your home screen.', 'هلأ صفحتك الرئيسية.'),
          ),
        TourPractice.homeHeader => (
            title: L.t('Today', 'اليوم'),
            body: L.t(
              'Your home is about today. Your picture opens your profile, and the bell your notifications.',
              'صفحتك الرئيسية عن يومك. صورتك بتفتح ملفك، والجرس إشعاراتك.'),
          ),
        TourPractice.homePills => (
            title: L.t('Today\'s workout', 'تمرين اليوم'),
            body: L.t(
              'What today is in your plan — a training day or a rest day. «Start workout» takes you straight to it.',
              'شو اليوم بخطتك — يوم تمرين ولا راحة. و«ابدأ التمرين» بتوديك عليه على طول.'),
          ),
        TourPractice.homeRings => (
            title: L.t('Today\'s metrics', 'مقاييس اليوم'),
            body: L.t(
              'Water, steps and calories against today\'s goals. Above them your week: a tick on each day you trained.',
              'الماء والخطوات والسعرات مقابل هدف اليوم. وفوقها أسبوعك: علامة على كل يوم تمرّنت فيه.'),
          ),
        TourPractice.homeMetrics => (
            title: L.t('Your numbers', 'مؤشراتك'),
            body: L.t(
              'Your weight and how it moved this month, and your watch. The arrow opens your fitness score.',
              'وزنك وكيف تغيّر هالشهر، وساعتك. والسهم بيفتح تقييم لياقتك.'),
          ),
        TourPractice.homeCoaches => (
            title: L.t('Your coaches', 'مدرّبينك'),
            body: coach
                ? L.t(
                    'The smart coach answers any time, and your coach is one tap away.',
                    'المدرب الذكي بيرد عليك بأي وقت، ومدربك على بعد كبسة.')
                : L.t(
                    'The smart coach answers your questions any time.',
                    'المدرب الذكي بيرد على أسئلتك بأي وقت.'),
          ),
        TourPractice.homeAsk => (
            title: L.t('Scrolled down', 'لما تنزل لتحت'),
            body: L.t(
              'The bar gets smaller: the house takes you back to the top, and «Ask the smart coach» opens the chat.',
              'الشريط بيصغر: البيت بيرجعك لفوق، و«اسأل المدرب الذكي» بتفتحلك الشات.'),
          ),
        TourPractice.homePlus => (
            title: L.t('«More»', '«المزيد»'),
            body: L.t(
              'All your tools: the food scanner, the form coach, AI tracking, the exercise library and the NEXUS shop.',
              'أدواتك كلها هون: ماسح الطعام، مدرب الأداء، التتبع الذكي، التمارين، ومتجر نكسوس.'),
          ),
        TourPractice.tapHub => (
            title: L.t('Tap «Hub»', 'اضغط على «المركز»'),
            body: L.t('All your tools in one place.', 'كل أدواتك بمكان واحد.'),
          ),
        TourPractice.hubAi => (
            title: L.t('AI tools', 'أدوات الذكاء'),
            body: L.t(
              'The food scanner reads a meal from a photo, the form coach watches your lifts, and the assistant answers anything.',
              'ماسح الأكل بيقرا الوجبة من صورة، ومدرب الأداء بيراقب حركتك، والمساعد بيجاوبك عن أي شي.'),
          ),
        TourPractice.hubLife => (
            title: L.t('Yours', 'إلك'),
            body: L.t(
              'Your profile, the NEXUS shop, and the library of every exercise.',
              'ملفك، متجر NEXUS، ومكتبة كل التمارين.'),
          ),
        TourPractice.hubSupport => (
            title: L.t('Your coach', 'مدربك'),
            body: coach
                ? L.t('Message your coach from here.', 'راسل مدربك من هون.')
                : L.t(
                    'Ask for a coach from here when you want one.',
                    'اطلب مدرب من هون وقت ما بدك.'),
          ),
        TourPractice.tapNutrition => (
            title: L.t('Tap «Nutrition»', 'اضغط على «التغذية»'),
            body: L.t('Your food and your meal plan.', 'أكلك وخطتك الغذائية.'),
          ),
        TourPractice.nPlan => (
            title: L.t('Your meal plan', 'خطتك الغذائية'),
            body: L.t(
              'Pick one: the smart plan, your coach\'s, or build your own. You can switch any time.',
              'اختار وحدة: الخطة الذكية، خطة مدربك، أو بنيها بنفسك. وبتقدر تغيّر بأي وقت.'),
          ),
        TourPractice.nTools => (
            title: L.t('Tools', 'أدوات'),
            body: L.t(
              'Your supplements, and a search for any food.',
              'مكمّلاتك، والبحث عن أي أكلة.'),
          ),
        TourPractice.nMacros => (
            title: L.t('Today so far', 'لليوم لهلأ'),
            body: L.t(
              'Calories, protein, carbs and fat — what you have eaten against your target.',
              'السعرات والبروتين والكربوهيدرات والدهون — قديش أكلت من هدفك.'),
          ),
        TourPractice.nMeals => (
            title: L.t('Your meals', 'وجباتك'),
            body: L.t(
              'The meals of your plan for today — mark what you ate.',
              'وجبات خطتك لليوم — علّم اللي أكلته.'),
          ),
        TourPractice.tapCommunity => (
            title: L.t('Tap «Community»', 'اضغط على «المجتمع»'),
            body: L.t(
              'Your gym and the people you train with.',
              'ناديك والناس اللي بتتمرّن معهم.'),
          ),
        TourPractice.cSwitch => (
            title: L.t('Community and Library', 'المجتمع والمكتبة'),
            body: L.t(
              'Posts from your gym here, and articles and videos in the Library.',
              'منشورات ناديك من هون، والمقالات والفيديوهات بالمكتبة.'),
          ),
        TourPractice.cTabs => (
            title: L.t('The feed', 'المنشورات'),
            body: L.t(
              'Everyone, the people you follow, your gym\'s challenges, and the rankings.',
              'الكل، اللي بتتابعهم، تحديات ناديك، والترتيب.'),
          ),
        _ => (
            title: L.t('Share', 'شارك'),
            body: L.t(
              'Write a post or share an achievement. On Challenges, join your gym\'s challenge.',
              'اكتب منشور أو شارك إنجاز. ومن التحديات انضم لتحدي ناديك.'),
          ),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(bottomNavIndexProvider, (_, tab) {
      final s = ref.read(tourPracticeProvider);
      if (s == TourPractice.tapWorkout && tab == 1) {
        ref.read(tourPracticeProvider.notifier).set(TourPractice.off);
        unawaited(_practice(context, ref));
      } else if (tourStepIsTap(s) && tab == tourStepTab(s)) {
        ref.read(tourPracticeProvider.notifier).next();
      }
    });
    final s = ref.watch(tourPracticeProvider);
    if (s == TourPractice.off) return const SizedBox.shrink();
    final tour = ref.read(tourPracticeProvider.notifier);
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
          onSkip: tour.skip,
          lostAction: _button(L.t('Open it', 'افتحها'),
              () => ref.read(bottomNavIndexProvider.notifier).setIndex(1)),
        ),
      );
    }
    final coach = (ref.watch(currentUserModelProvider).asData?.value
                ?.assignedCoachUid ?? '')
        .isNotEmpty;
    final txt = _text(s, coach);
    if (tourStepIsTap(s)) {
      // The player taps the real tab; the listener above moves on.
      return Positioned.fill(
        child: TourSpotlight(
          key: ValueKey(s),
          target: tourTabKeys[tourStepTab(s)],
          title: txt.title,
          body: txt.body,
          onSkip: tour.skip,
          // The tab isn't on screen: open it from the card.
          lostAction: _button(
            L.t('Open it', 'افتحها'),
            () => ref
                .read(bottomNavIndexProvider.notifier)
                .setIndex(tourStepTab(s)),
          ),
        ),
      );
    }
    final last = nextTourStep(s) == null;
    return Positioned.fill(
      child: TourSpotlight(
        key: ValueKey(s),
        target: tourSectionKeys[s]!,
        // Shown, not opened.
        targetTappable: false,
        title: txt.title,
        body: txt.body,
        onSkip: tour.skip,
        action: _button(
            last ? L.t("Let's start", 'يلا نبلّش') : L.t('Next', 'التالي'),
            tour.next),
      ),
    );
  }

  Widget _button(String label, VoidCallback onPressed) => FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(backgroundColor: Ax.orange),
        child: Text(label,
            style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
                color: Ax.onOrange)),
      );
}
