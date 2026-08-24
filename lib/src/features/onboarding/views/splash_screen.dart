import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';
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

    // The status bar sits directly on the orange, so its icons have to be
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
      backgroundColor: kBrandOrange,
      body: SizedBox.expand(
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
                    // The mark is drawn white so it reads as a cut-out of the
                    // orange, matching the reference.
                    color: Colors.white,
                    // A missing asset must not leave a blank orange screen with
                    // no way to tell what went wrong.
                    errorBuilder: (_, _, _) => Icon(
                      Icons.fitness_center_rounded,
                      size: 20.w,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 3.h),
                  Text(
                    'NEXUS',
                    style: TextStyle(
                      fontSize: 30.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: 1.5,
                      height: 1.1,
                    ),
                  ),
                  SizedBox(height: 1.2.h),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8.w),
                    child: Text(
                      'Never Ending Xcellence Until Success',
                      textAlign: TextAlign.center,
                      // The tagline is a backronym of the name, so it stays in
                      // English in both locales — translating it would break
                      // the N-E-X-U-S initials it spells out.
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.92),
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
