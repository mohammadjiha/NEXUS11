import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/providers/locale_provider.dart';
import '../../core/design/home_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/role_utils.dart';
import '../../core/widgets/root_messenger.dart';
import '../admin/presentation/screens/admin_dashboard_screen.dart';
import '../auth/data/auth_repository.dart';
import '../feedback/presentation/contact_developer_screen.dart';
import '../user/models/user_model.dart';
import 'admin_desktop_login_screen.dart';

/// Widest the admin screens are drawn on a desktop window.
///
/// Every admin screen sizes itself with Sizer — paddings, fonts and icons are
/// a percentage of the screen. Drawn across a 1920px monitor they would be
/// enormous, so the screens are laid out in a centred column of this width,
/// exactly as on a large phone, and the rest of the window is background.
const double kAdminDesktopMaxWidth = 500;

/// Roles allowed into the desktop admin program.
bool isClubAdminRole(String? role) {
  final r = role?.toLowerCase();
  return r == AppRole.admin || r == AppRole.owner || r == AppRole.gymAdmin;
}

/// The whole desktop program: a phone-width column in the middle of the
/// window, running the app's theme, languages and an admin-only router.
///
/// MaterialApp sits INSIDE the column on purpose. WidgetsApp only creates a
/// MediaQuery from the window when none exists above it, so the one built
/// here (the column's size) is what every screen, dialog and bottom sheet
/// sees — including dialogs on the root navigator, which would otherwise be
/// drawn across the whole window.
class AdminDesktopApp extends ConsumerStatefulWidget {
  const AdminDesktopApp({super.key, this.firebaseError});

  final Object? firebaseError;

  @override
  ConsumerState<AdminDesktopApp> createState() => _AdminDesktopAppState();
}

class _AdminDesktopAppState extends ConsumerState<AdminDesktopApp> {
  late final _AuthListenable _auth = _AuthListenable(ref);
  late final GoRouter _router = _buildRouter(_auth);

  @override
  void dispose() {
    _auth.dispose();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = ref.watch(localeProvider);
    L.code = locale.languageCode;

    return MediaQuery.fromView(
      view: View.of(context),
      child: ColoredBox(
        color: Hp.ink,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth < kAdminDesktopMaxWidth
                ? constraints.maxWidth
                : kAdminDesktopMaxWidth;
            final height = constraints.maxHeight;
            final mq = MediaQuery.of(context);
            return Center(
              child: SizedBox(
                width: width,
                height: height,
                child: MediaQuery(
                  data: mq.copyWith(
                    size: Size(width, height),
                    padding: EdgeInsets.zero,
                    viewPadding: EdgeInsets.zero,
                  ),
                  child: ClipRect(
                    child: Sizer(
                      builder: (context, orientation, deviceType) =>
                          _app(locale),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _app(Locale locale) {
    const delegates = [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ];
    const locales = [Locale('en', ''), Locale('ar', '')];
    Widget wrap(BuildContext context, Widget? child) => Directionality(
      textDirection:
          locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      child: child ?? const SizedBox.shrink(),
    );

    if (widget.firebaseError != null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        locale: locale,
        supportedLocales: locales,
        localizationsDelegates: delegates,
        builder: wrap,
        home: _FatalScreen(error: widget.firebaseError!),
      );
    }
    return MaterialApp.router(
      title: 'NEXUS Admin',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.light,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.lightTheme,
      scaffoldMessengerKey: rootMessengerKey,
      locale: locale,
      supportedLocales: locales,
      localizationsDelegates: delegates,
      routerConfig: _router,
      builder: wrap,
    );
  }
}

GoRouter _buildRouter(_AuthListenable auth) {
  return GoRouter(
    initialLocation: '/admin',
    refreshListenable: auth,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      if (!auth.ready) return null;
      if (!auth.signedIn) return loc == '/login' ? null : '/login';
      if (loc == '/login' || loc == '/dashboard') return '/admin';
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (_, _) => const AdminDesktopLoginScreen(),
      ),
      GoRoute(
        path: '/admin',
        builder: (_, _) => const _AdminGate(),
      ),
      // The phone app's home. Admin screens send a non-admin there; here the
      // redirect above turns it back into /admin, whose gate refuses them.
      GoRoute(
        path: '/dashboard',
        builder: (_, _) => const _AdminGate(),
      ),
      GoRoute(
        path: '/contact_developer',
        builder: (_, _) => const ContactDeveloperScreen(),
      ),
    ],
    errorBuilder: (context, state) => const _AdminGate(),
  );
}

/// Turns Firebase Auth's sign-in state into something GoRouter can listen to.
class _AuthListenable extends ChangeNotifier {
  _AuthListenable(WidgetRef ref) {
    _sub = ref.read(authRepositoryProvider).authStateChanges().listen((user) {
      ready = true;
      signedIn = user != null;
      notifyListeners();
    });
  }

  late final StreamSubscription<Object?> _sub;
  bool ready = false;
  bool signedIn = false;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

/// Shows the admin dashboard only to a club owner/admin, and signs anyone
/// else straight back out.
class _AdminGate extends ConsumerWidget {
  const _AdminGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(currentUserModelProvider);
    return userAsync.when(
      loading: () => const _Loading(),
      error: (e, _) => _Refused(
        message: L.t(
          'Could not load your account: $e',
          'تعذّر تحميل حسابك: $e',
        ),
      ),
      data: (UserModel? user) {
        if (user == null) return const _Loading();
        if (!isClubAdminRole(user.role)) {
          return _Refused(
            message: L.t(
              'This program is for club owners and admins only. '
                  'Players and coaches use the NEXUS phone app.',
              'هذا البرنامج لمالك النادي والإدارة فقط. '
                  'اللاعبين والمدربين يستخدموا تطبيق NEXUS على الموبايل.',
            ),
          );
        }
        if (!user.isActive) {
          return _Refused(
            message: L.t(
              'This account is disabled.',
              'هذا الحساب موقوف.',
            ),
          );
        }
        return const AdminDashboardScreen();
      },
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: Hp.ground,
    body: Center(child: CircularProgressIndicator(color: Hp.orange)),
  );
}

class _Refused extends ConsumerWidget {
  const _Refused({required this.message});

  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: Hp.ground,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 48, color: Hp.ink),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, color: Hp.ink),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => ref.read(authRepositoryProvider).endSession(),
                child: Text(L.t('Sign out', 'تسجيل خروج')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FatalScreen extends StatelessWidget {
  const _FatalScreen({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Hp.ground,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            L.t(
              'Could not connect to NEXUS. Check the internet connection '
                  'and open the program again.\n\n$error',
              'ما قدرنا نتصل بـ NEXUS. تأكد من الإنترنت وافتح البرنامج '
                  'مرة ثانية.\n\n$error',
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
