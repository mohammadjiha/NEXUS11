import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/utils/image_decode.dart';
import '../../user/data/user_repository.dart'
    show pendingGymCodeProvider, pendingGymIdProvider;

/// One onboarding page: a full-bleed photo with copy over its dark lower half.
class _Slide {
  final String image;
  final String titleEn;
  final String titleAr;
  final String descEn;
  final String descAr;

  const _Slide(
    this.image,
    this.titleEn,
    this.titleAr,
    this.descEn,
    this.descAr,
  );
}

class OnboardingView extends StatefulWidget {
  const OnboardingView({super.key});

  @override
  State<OnboardingView> createState() => _OnboardingViewState();
}

class _OnboardingViewState extends State<OnboardingView> {
  final _pageController = PageController();
  int _currentPage = 0;

  /// Page 0 is the welcome screen; the rest are feature pages.
  ///
  /// The counts in the copy are real — 1,180+ comes from all_exercises.json,
  /// 90 from 90_detailed_diet_plans.json. Inflated numbers in onboarding are
  /// the easiest promise in an app to check and disprove.
  static const _slides = <_Slide>[
    _Slide(
      'assets/images/onboarding/onboarding_welcome.webp',
      'NEXUS',
      'NEXUS',
      'Never Ending Xcellence Until Success',
      'Never Ending Xcellence Until Success',
    ),
    _Slide(
      'assets/images/onboarding/onboarding_plans.webp',
      'Plans built around you',
      'خطط مبنية على قياسك',
      'Workout splits generated from your goal, level and schedule — and '
          'adjusted as you progress.',
      'برامج تُولَّد من هدفك ومستواك وأيامك، وتتعدّل مع تقدّمك.',
    ),
    _Slide(
      'assets/images/onboarding/onboarding_exercises.webp',
      'Over 1,180 exercises',
      'أكثر من 1,180 تمريناً',
      'Every movement with a video, target muscles and technique notes.',
      'كل حركة بفيديو وعضلاتها المستهدفة وملاحظات أدائها.',
    ),
    _Slide(
      'assets/images/onboarding/onboarding_tracking.webp',
      'Your camera counts the reps',
      'كاميرتك تعدّ تكراراتك',
      'Joint tracking scores your form live and tells you what to fix.',
      'تتبّع المفاصل يقيّم حركتك لحظياً ويخبرك بما تصحّحه.',
    ),
    _Slide(
      'assets/images/onboarding/onboarding_nutrition.webp',
      '90 nutrition plans',
      '90 خطة غذائية',
      'Follow a plan or build your own — and scan a meal to log it from a '
          'photo.',
      'اتبع خطة أو ابنِ خطتك، وامسح وجبتك بالكاميرا لتسجيلها من صورة.',
    ),
    _Slide(
      'assets/images/onboarding/onboarding_ai.webp',
      'A coach that never sleeps',
      'مدرّب لا ينام',
      'Ask anything, get a plan, read your progress — powered by AI, backed by '
          'your real coach.',
      'اسأل ما شئت، واحصل على خطة، واقرأ تقدّمك — بالذكاء الاصطناعي، ومدرّبك '
          'الحقيقي معك.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    // Every page is a dark photo, so the status bar needs light icons for the
    // whole flow — not just on one screen.
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
    );
  }

  @override
  void dispose() {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
    );
    _pageController.dispose();
    super.dispose();
  }

  bool get _isWelcome => _currentPage == 0;
  bool get _isLast => _currentPage == _slides.length - 1;

  void _finish() => context.push('/onboarding_gym');

  void _goTo(int page) => _pageController.animateToPage(
    page,
    duration: const Duration(milliseconds: 380),
    curve: Curves.easeInOutCubic,
  );

  void _next() => _isLast ? _finish() : _goTo(_currentPage + 1);
  void _back() => _goTo(_currentPage - 1);

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    return Scaffold(
      backgroundColor: Hp.ink,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ── Photo layer ──────────────────────────────────────────────────
          PageView.builder(
            controller: _pageController,
            onPageChanged: (i) => setState(() => _currentPage = i),
            itemCount: _slides.length,
            itemBuilder: (context, index) => _SlideImage(_slides[index].image),
          ),

          // ── Readability scrim ────────────────────────────────────────────
          // The photos are already dark at the bottom; this only guarantees it.
          // Without it a lighter image (the food one runs brightest) would put
          // white text on a mid-grey background.
          //
          // Navy, not black: the pages fade into the splash screen's colour,
          // so splash → onboarding reads as one continuous brand surface.
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.4, 0.66, 1.0],
                  colors: [
                    Hp.ink.withValues(alpha: 0.55),
                    Hp.ink.withValues(alpha: 0),
                    Hp.ink.withValues(alpha: 0.85),
                    Hp.ink,
                  ],
                ),
              ),
            ),
          ),

          // ── Content ──────────────────────────────────────────────────────
          SafeArea(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 7.w),
              child: Column(
                children: [
                  SizedBox(height: 2.h),
                  // Skip shares the progress bar's row. It used to be pinned
                  // over the top corner on its own, where it landed on the
                  // first segments of the bar and read as a smudge on it.
                  SizedBox(
                    height: 5.h,
                    child: Row(
                      children: [
                        Expanded(
                          child: _ProgressBar(
                            count: _slides.length,
                            current: _currentPage,
                          ),
                        ),
                        if (!_isWelcome) ...[
                          SizedBox(width: 3.w),
                          _SkipPill(
                            label: isAr ? 'تخطّي' : 'Skip',
                            onTap: _finish,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Spacer(),

                  // The welcome page carries the logo above its wordmark.
                  if (_isWelcome) ...[
                    Image.asset(
                      'assets/images/nexus_logo_circle_white.png',
                      width: 18.w,
                      height: 18.w,
                      cacheWidth: decodePx(context, 18.w),
                      // The round mark, as on the splash screen. No tint: a
                      // colour would flatten its two tones into one.
                      errorBuilder: (_, _, _) => AppGlyph(
                        PhosphorIconsDuotone.barbell,
                        size: 14.w,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 2.5.h),
                  ],

                  _SlideCopy(
                    slide: _slides[_currentPage],
                    isAr: isAr,
                    isWelcome: _isWelcome,
                  ),

                  SizedBox(height: 4.h),
                  _isWelcome
                      ? _WelcomeActions(onStart: _next)
                      : _PagerControls(
                          onBack: _back,
                          onNext: _next,
                          isLast: _isLast,
                        ),
                  SizedBox(height: 2.h),
                ],
              ),
            ),
          ),

        ],
      ),
    );
  }
}

/// Full-bleed photo, faded in so a cold decode doesn't flash black.
class _SlideImage extends StatelessWidget {
  const _SlideImage(this.path);
  final String path;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      path,
      fit: BoxFit.cover,
      // These are 1170×2532 source files. Decoding them at the device's real
      // width instead of full resolution keeps six of them off the heap at
      // full size while the user swipes.
      cacheWidth: (MediaQuery.sizeOf(context).width *
              MediaQuery.devicePixelRatioOf(context))
          .round(),
      frameBuilder: (context, child, frame, wasSyncLoaded) {
        if (wasSyncLoaded) return child;
        return AnimatedOpacity(
          opacity: frame == null ? 0 : 1,
          duration: const Duration(milliseconds: 250),
          child: child,
        );
      },
      // A missing file must not leave a blank screen with unreadable text.
      errorBuilder: (_, _, _) => const ColoredBox(color: Hp.ink),
    );
  }
}

/// The segmented progress bar across the top.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.count, required this.current});
  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(count, (i) {
        final done = i <= current;
        return Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            height: 0.45.h,
            margin: EdgeInsets.symmetric(horizontal: 0.6.w),
            decoration: BoxDecoration(
              color: done
                  ? Hp.onHeroAccent
                  : Colors.white.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        );
      }),
    );
  }
}

/// Title + description, centred on the welcome page and leading elsewhere.
class _SlideCopy extends StatelessWidget {
  const _SlideCopy({
    required this.slide,
    required this.isAr,
    required this.isWelcome,
  });

  final _Slide slide;
  final bool isAr;
  final bool isWelcome;

  @override
  Widget build(BuildContext context) {
    if (isWelcome) return const _WelcomeWordmark();

    const align = TextAlign.start;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isAr ? slide.titleAr : slide.titleEn,
          textAlign: align,
          style: TextStyle(
            fontSize: 26.sp,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            height: 1.2,
            letterSpacing: -0.3,
          ),
        ),
        SizedBox(height: 1.2.h),
        // The splash screen's accent rule, carried onto every page.
        Container(
          width: 10.w,
          height: 3.5,
          decoration: BoxDecoration(
            color: Hp.onHeroAccent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        SizedBox(height: 1.4.h),
        Text(
          isAr ? slide.descAr : slide.descEn,
          textAlign: align,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w500,
            height: 1.65,
            color: Colors.white.withValues(alpha: 0.84),
          ),
        ),
      ],
    );
  }
}

/// Welcome page: a primary button plus the sign-in line.
class _WelcomeActions extends StatelessWidget {
  const _WelcomeActions({required this.onStart});
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 6.8.h,
          child: ElevatedButton(
            onPressed: onStart,
            style: ElevatedButton.styleFrom(
              backgroundColor: Hp.orange,
              // White on indigo is 6.3:1.
              foregroundColor: Hp.onOrange,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'onboarding_get_started'.tr(context),
                  style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 1.4.h),
        // «طلب تجربة NEXUS» — for someone with no club. Nothing opens by
        // asking: the request waits for the NEXUS super admin.
        SizedBox(
          width: double.infinity,
          height: 6.2.h,
          child: OutlinedButton(
            onPressed: () => context.push('/trial_request'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.6)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            child: Text(
              L.t('Request a NEXUS trial', 'طلب تجربة NEXUS'),
              style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        // A trial account belongs to no club, so it has no club code to get
        // past /onboarding_gym. It signs in here with the email and password
        // chosen in the request; login lets an account with no club in.
        TextButton(
          onPressed: () {
            final container = ProviderScope.containerOf(context, listen: false);
            container.read(pendingGymIdProvider.notifier).set(null);
            container.read(pendingGymCodeProvider.notifier).set(null);
            context.push('/login');
          },
          style: TextButton.styleFrom(
            foregroundColor: Colors.white,
            minimumSize: const Size(44, 44),
          ),
          child: Text(
            L.t('Trial approved? Sign in', 'تجربتك انقبلت؟ سجّل دخولك'),
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w700,
              decoration: TextDecoration.underline,
              decorationColor: Colors.white,
            ),
          ),
        ),
        SizedBox(height: 1.h),
      ],
    );
  }
}

/// Feature pages: circular back / next, with next widening on the last page.
class _PagerControls extends StatelessWidget {
  const _PagerControls({
    required this.onBack,
    required this.onNext,
    required this.isLast,
  });

  final VoidCallback onBack;
  final VoidCallback onNext;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    // Do NOT swap this for Arabic. Material's arrow icons carry
    // matchTextDirection, so Flutter already mirrors them under an RTL
    // Directionality. Swapping as well flipped it twice and the arrow came out
    // pointing the wrong way — which is exactly what happened here.
    return Row(
      children: [
        _CircleButton(
          icon: PhosphorIconsDuotone.arrowLeft,
          onTap: onBack,
          filled: false,
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: SizedBox(
            height: 6.4.h,
            child: ElevatedButton(
              onPressed: onNext,
              style: ElevatedButton.styleFrom(
                backgroundColor: Hp.orange,
                foregroundColor: Hp.onOrange,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              // Text only — no arrow. The label already says which way this
              // goes, and the circular button beside it is the only arrow the
              // row needs.
              child: Text(
                isLast
                    ? 'onboarding_get_started'.tr(context)
                    : 'onboarding_next'.tr(context),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onTap,
    required this.filled,
  });

  final DuoIcon icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      // 6.4.h matches the next button's height and clears the 48px minimum
      // tap target on every phone size.
      width: 14.w,
      height: 6.4.h,
      child: Material(
        color: filled ? Hp.orange : Colors.white.withValues(alpha: 0.12),
        shape: CircleBorder(
          side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: AppGlyph(icon, color: Colors.white, size: 15.sp),
        ),
      ),
    );
  }
}

/// "Skip", as a small frosted pill at the end of the progress row.
class _SkipPill extends StatelessWidget {
  const _SkipPill({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.14),
      shape: StadiumBorder(
        side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.9.h),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// The welcome page's copy: the splash screen's wordmark, rule and backronym,
/// so the first onboarding page picks up exactly where the splash left off.
class _WelcomeWordmark extends StatelessWidget {
  const _WelcomeWordmark();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'NEXUS',
          style: TextStyle(
            fontSize: 34.sp,
            fontWeight: FontWeight.w900,
            color: Colors.white,
            letterSpacing: 4,
            height: 1.05,
          ),
        ),
        SizedBox(height: 1.6.h),
        Container(
          width: 12.w,
          height: 3.5,
          decoration: BoxDecoration(
            color: Hp.onHeroAccent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        SizedBox(height: 1.6.h),
        // A backronym of the name, so it stays in English and left to right
        // in both locales; the initials in the accent spell N-E-X-U-S.
        Text.rich(
          TextSpan(
            children: [
              for (final word in const [
                'Never',
                'Ending',
                'Xcellence',
                'Until',
                'Success',
              ]) ...[
                TextSpan(
                  text: word.substring(0, 1),
                  style: const TextStyle(
                    color: Hp.onHeroAccent,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                TextSpan(
                  text: word == 'Success'
                      ? word.substring(1)
                      : '${word.substring(1)} ',
                ),
              ],
            ],
          ),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          style: TextStyle(
            fontSize: 15.sp,
            fontWeight: FontWeight.w700,
            color: Colors.white.withValues(alpha: 0.9),
            letterSpacing: 0.5,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}
