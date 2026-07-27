import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';

class OnboardingView extends StatefulWidget {
  const OnboardingView({super.key});

  @override
  State<OnboardingView> createState() => _OnboardingViewState();
}

class _OnboardingSlide {
  final String titleEn;
  final String titleAr;
  final String descEn;
  final String descAr;
  const _OnboardingSlide(
      this.titleEn, this.titleAr, this.descEn, this.descAr);
}

class _OnboardingViewState extends State<OnboardingView> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  static const _slides = <_OnboardingSlide>[
    _OnboardingSlide(
      'All your club in one app',
      'كل ناديك في تطبيق واحد',
      'A system linking the player, coach, club owner and management in one '
          'place — subscriptions, attendance, workouts and nutrition.',
      'منظومة تربط اللاعب والمدرب وصاحب النادي والإدارة في مكان واحد — '
          'اشتراكات، حضور، وتمرين، وتغذية.',
    ),
    _OnboardingSlide(
      'Training & nutrition built for you',
      'تمرين وتغذية مصمّمة لك',
      'Plans auto-generated for your goal, a clear calories & macros ring, and '
          'a food scanner that reads your plate from a photo.',
      'خطط تُولَد تلقائياً حسب هدفك، حلقة سعرات وماكروز واضحة، وماسح طعام يقرأ '
          'صحنك من صورة.',
    ),
    _OnboardingSlide(
      'Analyze your form with the camera',
      'حلّل حركتك بالكاميرا',
      'Joint tracking counts your reps and rates every move in real time, with '
          'instant form corrections and a performance score.',
      'تتبع للمفاصل يعد التكرارات ويقيّم كل حركة لحظياً، مع ملاحظات تصحيح فورية '
          'ودرجة أداء.',
    ),
    _OnboardingSlide(
      'Challenge yourself and your community',
      'تحدَّ نفسك ومجتمعك',
      'Challenges and leaderboards, auto achievement posts with your session '
          'stats, and points and cups for your consistency.',
      'تحديات ولوحات ترتيب، منشورات إنجاز تلقائية بإحصاءات جلستك، ونقاط وكؤوس '
          'على التزامك.',
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  bool get _isLast => _currentPage == _slides.length - 1;

  void _onNext() {
    if (_isLast) {
      context.push('/onboarding_gym');
    } else {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // Soft pink glow at the top, fading into white.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 45.h,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFFCE7EA), Colors.white],
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                // NEXUS logo mark.
                Padding(
                  padding: EdgeInsets.only(top: 3.h, bottom: 1.h),
                  child: Image.asset(
                    'assets/images/nexus_logo.png',
                    width: 13.w,
                    height: 13.w,
                    color: const Color(0xFF0D0D0F),
                    errorBuilder: (c, e, s) => Icon(
                      Icons.change_history,
                      size: 13.w,
                      color: const Color(0xFF0D0D0F),
                    ),
                  ),
                ),

                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    onPageChanged: (index) =>
                        setState(() => _currentPage = index),
                    itemCount: _slides.length,
                    itemBuilder: (context, index) {
                      final s = _slides[index];
                      return Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8.w),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              isAr ? s.titleAr : s.titleEn,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 28.sp,
                                fontWeight: FontWeight.w900,
                                height: 1.25,
                                letterSpacing: -0.5,
                                color: const Color(0xFF0D0D0F),
                              ),
                            ),
                            SizedBox(height: 2.5.h),
                            Text(
                              isAr ? s.descAr : s.descEn,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14.5.sp,
                                height: 1.7,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF8A8A90),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                // Page indicators.
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(
                    _slides.length,
                    (index) => AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      margin: EdgeInsets.symmetric(horizontal: 1.w),
                      width: _currentPage == index ? 7.w : 2.2.w,
                      height: 2.2.w,
                      decoration: BoxDecoration(
                        color: _currentPage == index
                            ? const Color(0xFFFA4D5E)
                            : const Color(0xFFD8DBDF),
                        borderRadius: BorderRadius.circular(2.w),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 3.h),

                // Next / Get started button.
                Padding(
                  padding: EdgeInsets.fromLTRB(6.w, 0, 6.w, 2.5.h),
                  child: SizedBox(
                    width: double.infinity,
                    height: 7.h,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFA4D5E),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99),
                        ),
                        elevation: 0,
                      ),
                      onPressed: _onNext,
                      child: Text(
                        _isLast
                            ? 'onboarding_get_started'.tr(context)
                            : 'onboarding_next'.tr(context),
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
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
}
