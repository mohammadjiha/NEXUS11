import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/services/notification_service.dart';
import '../auth/data/auth_repository.dart';
import '../machines/data/machines_repository.dart';
import '../player/presentation/screens/player_dashboard_screen.dart'
    show bottomNavIndexProvider;
import 'app_tour_state.dart';
import 'tour_practice.dart';
import 'tour_previews.dart';

/// «جولة NEXUS» — a short, swipeable walk through the app before a new
/// player starts: on each screen a live mock of the part it explains, a
/// title and a line or two, «التالي» / «رجوع» / «تخطّي», and dots with
/// "3 of 6". On [TourSlide.workout] they try the real app instead
/// (tour_practice.dart) and come back here at [start]. The last one turns
/// notifications on and starts them on their plan. Finishing or skipping
/// marks it seen on the account.
class AppTourScreen extends ConsumerStatefulWidget {
  const AppTourScreen({super.key, this.start});

  /// Where to open — back from the hands-on step.
  final TourSlide? start;

  @override
  ConsumerState<AppTourScreen> createState() => _AppTourScreenState();
}

class _AppTourScreenState extends ConsumerState<AppTourScreen>
    with SingleTickerProviderStateMixin {
  late final _pages = PageController(initialPage: _i);
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  late int _i = widget.start == null ? 0 : kTourSlides.indexOf(widget.start!);
  bool _pushOn = true;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    NotificationService.pushAllowed().then((v) {
      if (mounted) setState(() => _pushOn = v);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Still for anyone who asked the phone to reduce motion.
    if (MediaQuery.of(context).disableAnimations) {
      _loop.stop();
      _loop.value = 0.5;
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _loop.dispose();
    super.dispose();
  }

  /// Seen — skipped or finished. [start]: on to their plan.
  Future<void> _close({bool start = false}) async {
    if (_closing) return;
    _closing = true;
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid != null) {
      try {
        await ref.read(appTourRepositoryProvider).markSeen(uid);
      } catch (_) {}
    }
    if (!mounted) return;
    if (start) ref.read(bottomNavIndexProvider.notifier).setIndex(1);
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/dashboard');
    }
  }

  /// «جرّبها بنفسك»: off the tour, onto home with the real Workout tab lit
  /// (TourWorkoutCoach). Not seen yet — it comes back after the practice.
  void _tryIt() {
    if (_closing) return;
    _closing = true;
    ref.read(bottomNavIndexProvider.notifier).setIndex(0);
    ref.read(tourPracticeProvider.notifier).set(TourPractice.tapWorkout);
    // go, not pop: the tour may have been opened from settings.
    context.go('/dashboard');
  }

  void _go(int i) => _pages.animateToPage(
        i,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );

  ({String title, String body}) _text(TourSlide s, bool coach, bool scan) =>
      switch (s) {
        TourSlide.welcome => (
            title: L.t('Welcome to NEXUS', 'أهلاً فيك بـ NEXUS'),
            body: L.t(
              'A minute to see how it works: your plan, your workouts, your progress — all in one place.',
              'دقيقة لتعرف كيف بيشتغل: خطتك، تمارينك، وتقدّمك — كلهم بمكان واحد.'),
          ),
        TourSlide.workout => (
            title: L.t('Your workout', 'تمرينك'),
            body: scan
                ? L.t(
                    'Your plan is built from your answers and waits in the Workout tab. Try it now on the app itself: tap the real tab and log one set. NEXUS Scan there reads the machine you are on.',
                    'خطتك بتنبنى من أجوبتك وبتلاقيها بتبويب «التمرين». جرّبها هلأ على التطبيق نفسه: اضغط على التبويب الحقيقي وسجّل جولة وحدة. وهناك NEXUS Scan بيعرّفك على الجهاز اللي عليه.')
                : L.t(
                    'Your plan is built from your answers and waits in the Workout tab. Try it now on the app itself: tap the real tab and log one set.',
                    'خطتك بتنبنى من أجوبتك وبتلاقيها بتبويب «التمرين». جرّبها هلأ على التطبيق نفسه: اضغط على التبويب الحقيقي وسجّل جولة وحدة.'),
          ),
        TourSlide.progress => (
            title: L.t('Your progress', 'تقدّمك'),
            body: L.t(
              'Records, your streak and trophies grow as you train — and any achievement becomes a card you can share.',
              'أرقامك وسلسلتك وكؤوسك بتكبر مع كل تمرين — وأي إنجاز بيصير بطاقة بتقدر تشاركها.'),
          ),
        TourSlide.food => (
            title: L.t('Your food', 'أكلك'),
            body: L.t(
              'Your calories and macros for the day, and the meals of your plan — log what you eat in a tap.',
              'سعراتك وموادك الغذائية لليوم، ووجبات خطتك — سجّل اللي بتاكله بكبسة.'),
          ),
        TourSlide.people => (
            title: coach
                ? L.t('Your coach and your gym', 'مدربك وناديك')
                : L.t('Your gym', 'ناديك'),
            body: coach
                ? L.t(
                    'Message your coach any time. In Community, follow your gym and pick a workout buddy to keep each other going.',
                    'راسل مدربك وقت ما بدك. وبالمجتمع، تابع ناديك واختار رفيق التزام تشجّعوا بعض.')
                : L.t(
                    'In Community, follow your gym and pick a workout buddy to keep each other going.',
                    'بالمجتمع، تابع ناديك واختار رفيق التزام تشجّعوا بعض.'),
          ),
        TourSlide.start => (
            title: L.t('Ready?', 'جاهز؟'),
            body: L.t(
              'Turn notifications on for your coach\'s replies and your reminders. Then a few questions and your plan is ready.',
              'فعّل الإشعارات لتوصلك ردود مدربك وتذكيراتك. وبعدها كم سؤال وخطتك جاهزة.'),
          ),
      };

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final coach = (me?.assignedCoachUid ?? '').isNotEmpty;
    final scan =
        (ref.watch(gymMachinesProvider).asData?.value ?? const []).isNotEmpty;
    const slides = kTourSlides;
    final last = _i == slides.length - 1;
    final tryIt = slides[_i] == TourSlide.workout;

    return Scaffold(
      backgroundColor: Ax.ground,
      body: SafeArea(
        child: Column(
          children: [
            // Top: how far, and skip.
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 1.h, 2.w, 0),
              child: Row(
                children: [
                  Text(
                    L.t('${_i + 1} of ${slides.length}', '${_i + 1} من ${slides.length}'),
                    style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.muted),
                  ),
                  const Spacer(),
                  if (!last)
                    TextButton(
                      onPressed: _close,
                      child: Text(L.t('Skip', 'تخطّي'),
                          style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800,
                              color: Ax.muted)),
                    ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: slides.length,
                onPageChanged: (i) => setState(() => _i = i),
                itemBuilder: (c, i) {
                  final s = slides[i];
                  final txt = _text(s, coach, scan);
                  return Padding(
                    padding: EdgeInsets.symmetric(horizontal: 7.w),
                    child: Column(
                      children: [
                        SizedBox(height: 1.h),
                        Expanded(
                          child: FittedBox(
                            child: AnimatedBuilder(
                              animation: _loop,
                              builder: (_, _) => TourPreview(
                                slide: s,
                                t: _loop.value,
                                name: me?.firstName ?? '',
                                hasCoach: coach,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 3.h),
                        Text(
                          txt.title,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 21.sp,
                              fontWeight: FontWeight.w900,
                              color: Ax.ink),
                        ),
                        SizedBox(height: 1.h),
                        Text(
                          txt.body,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 14.5.sp,
                              color: Ax.inkSoft,
                              height: 1.5),
                        ),
                        if (s == TourSlide.start && !_pushOn) ...[
                          SizedBox(height: 1.6.h),
                          OutlinedButton.icon(
                            onPressed: () async {
                              await NotificationService.enablePush();
                              final on = await NotificationService.pushAllowed();
                              if (mounted) setState(() => _pushOn = on);
                            },
                            icon: const Icon(Icons.notifications_active_rounded),
                            label: Text(L.t('Turn notifications on', 'فعّل الإشعارات'),
                                style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w800)),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Ax.orangeText,
                              side: const BorderSide(color: Ax.orangeText),
                            ),
                          ),
                        ],
                        if (s == TourSlide.start && _pushOn) ...[
                          SizedBox(height: 1.2.h),
                          Text(L.t('Notifications are on ✅', 'الإشعارات شغّالة ✅'),
                              style: TextStyle(
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w800,
                                  color: Ax.goodText)),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            SizedBox(height: 2.h),
            // Dots.
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var k = 0; k < slides.length; k++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: EdgeInsets.symmetric(horizontal: 1.w),
                    width: k == _i ? 6.w : 2.w,
                    height: 2.w,
                    decoration: BoxDecoration(
                      color: k == _i ? Ax.orange : Ax.line,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 2.h),
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 0, 5.w, 2.h),
              child: Row(
                children: [
                  if (_i > 0)
                    TextButton(
                      onPressed: () => _go(_i - 1),
                      child: Text(L.t('Back', 'رجوع'),
                          style: TextStyle(
                              fontSize: 14.5.sp,
                              fontWeight: FontWeight.w800,
                              color: Ax.inkSoft)),
                    ),
                  const Spacer(),
                  if (tryIt)
                    TextButton(
                      onPressed: () => _go(_i + 1),
                      child: Text(L.t('Not now', 'مش هلأ'),
                          style: TextStyle(
                              fontSize: 14.5.sp,
                              fontWeight: FontWeight.w800,
                              color: Ax.inkSoft)),
                    ),
                  Flexible(
                    child: FilledButton(
                      onPressed: last
                          ? () => _close(start: true)
                          : tryIt
                              ? _tryIt
                              : () => _go(_i + 1),
                      style: FilledButton.styleFrom(
                        backgroundColor: Ax.orange,
                        padding: EdgeInsets.symmetric(
                            horizontal: tryIt ? 5.w : 8.w, vertical: 1.7.h),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          last
                              ? L.t("Let's start", 'يلا نبلّش')
                              : tryIt
                                  ? L.t('Try it', 'جرّبها بنفسك')
                                  : L.t('Next', 'التالي'),
                          style: TextStyle(
                              fontSize: 15.5.sp,
                              fontWeight: FontWeight.w900,
                              color: Ax.onOrange),
                        ),
                      ),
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
