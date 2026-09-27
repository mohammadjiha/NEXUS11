import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/utils/image_decode.dart';

/// Brand orange, sampled from the design (#F97316).
///
/// Kept here rather than in AppTheme for now: the rest of the app is still on
/// the old light-grey/iOS-blue palette, and putting this in the shared theme
/// would recolour screens that haven't been redesigned yet.
const Color kBrandOrange = Color(0xFFF97316);

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;
  late Animation<double> _opacityAnimation;

  @override
  void initState() {
    super.initState();

    // The status bar sits directly on the navy, so its icons have to be
    // light. Without this they stay dark and are unreadable on this screen.
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light, // Android
        statusBarBrightness: Brightness.dark, // iOS
      ),
    );

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );

    _scaleAnimation = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );

    _opacityAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeIn),
    );

    _controller.forward();

    Future.delayed(const Duration(milliseconds: 2800), () {
      if (mounted) context.go('/onboarding');
    });
  }

  @override
  void dispose() {
    // Hand the status bar back to the rest of the app, which is light-themed
    // and needs dark icons. Leaving it light makes the next screen's status
    // bar invisible against white.
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
    );
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ax.ink,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        // A warm orange glow behind the mark, fading to plain navy at the
        // edges — the edges must stay exactly Ax.ink (#0B1B3F) so the
        // hand-off from the native launch screen (flutter_native_splash in
        // pubspec.yaml, same colour) shows no seam.
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.12),
            radius: 0.8,
            colors: [
              kBrandOrange.withValues(alpha: 0.22),
              kBrandOrange.withValues(alpha: 0),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return Transform.scale(
                  scale: _scaleAnimation.value,
                  child: Opacity(
                    opacity: _opacityAnimation.value,
                    child: child,
                  ),
                );
              },
              // Built once and reused by every animation tick — the logo and
              // text never change, only their scale and opacity do.
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/images/nexus_logo.png',
                    width: 28.w,
                    height: 28.w,
                    cacheWidth: decodePx(context, 28.w),
                    // The mark in brand orange on the navy: the one warm
                    // thing on the screen, above a white wordmark.
                    color: kBrandOrange,
                    // A missing asset must not leave a blank orange screen with
                    // no way to tell what went wrong.
                    errorBuilder: (_, _, _) => Icon(
                      Icons.fitness_center_rounded,
                      size: 20.w,
                      color: kBrandOrange,
                    ),
                  ),
                  SizedBox(height: 3.h),
                  Text(
                    'NEXUS',
                    style: TextStyle(
                      fontSize: 36.sp,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 4,
                      height: 1.05,
                      shadows: [
                        Shadow(
                          color: kBrandOrange.withValues(alpha: 0.25),
                          blurRadius: 28,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 1.6.h),
                  // A short rule between the wordmark and the tagline.
                  Container(
                    width: 12.w,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: kBrandOrange,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  SizedBox(height: 1.6.h),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6.w),
                    // The tagline is a backronym of the name, so it stays in
                    // English in both locales — translating it would break
                    // the N-E-X-U-S initials it spells out. The initials are
                    // set in orange so the backronym actually reads as one;
                    // the rest is a soft white, so the wordmark above stays
                    // the brightest thing on the screen.
                    child: Text.rich(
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
                                color: kBrandOrange,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            // No space after the last word, or the centred
                            // line sits half a space off-centre.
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
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.9),
                        letterSpacing: 0.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
