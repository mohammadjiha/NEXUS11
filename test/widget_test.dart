// test/widget_test.dart
//
// Nexus — widget smoke-tests.
//
// Run:  flutter test
//
// Strategy
// --------
// • Each test pumps a single screen in isolation inside a lightweight
//   ProviderScope that replaces every Firebase-backed provider with a
//   safe stub.  No real network traffic is made.
// • Tests verify that key UI elements render correctly and that the
//   widget tree builds without throwing.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/design/app_glyph.dart';
import 'package:nexus/src/core/providers/shared_preferences_provider.dart';
import 'package:nexus/src/features/admin/presentation/screens/admin_dashboard_screen.dart';
import 'package:nexus/src/features/admin/presentation/views/admin_overview_view.dart';
import 'package:nexus/src/features/admin/providers/admin_provider.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/auth/presentation/screens/login_screen.dart';
import 'package:nexus/src/features/auth/presentation/screens/signup_screen.dart';
import 'package:nexus/src/features/onboarding/views/onboarding_view.dart';
import 'package:nexus/src/features/user/presentation/screens/account_suspended_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import 'helpers/test_helpers.dart';

/// Finds the [AppGlyph] showing [icon].
Finder findGlyph(DuoIcon icon) =>
    find.byWidgetPredicate((w) => w is AppGlyph && w.icon == icon);

void main() {
  // ── 1. Onboarding / splash screen ─────────────────────────────────────────

  group('OnboardingView', () {
    testWidgets('renders the NEXUS brand name', (tester) async {
      final app = await makeTestApp(const OnboardingView());
      await tester.pumpWidget(app);
      await tester.pump(); // let localizations settle

      expect(find.text('NEXUS'), findsOneWidget);
    });

    testWidgets('renders the N-E-X-U-S backronym under the wordmark',
        (tester) async {
      final app = await makeTestApp(const OnboardingView());
      await tester.pumpWidget(app);
      await tester.pump();

      // One Text.rich, the initials in the accent colour.
      expect(
        find.text('Never Ending Xcellence Until Success', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('renders the Get Started button', (tester) async {
      final app = await makeTestApp(const OnboardingView());
      await tester.pumpWidget(app);
      await tester.pump();

      expect(find.text('Get Started'), findsOneWidget);
      expect(find.byType(ElevatedButton), findsWidgets);
    });
  });

  // ── 2. Login screen ────────────────────────────────────────────────────────

  group('LoginScreen', () {
    testWidgets('renders welcome heading', (tester) async {
      setPhoneViewport(tester);
      final app = await makeTestApp(const LoginScreen());
      await tester.pumpWidget(app);
      await tester.pump();

      expect(find.text('Welcome back'), findsOneWidget);
    });

    testWidgets('renders the Email Address and Password labels',
        (tester) async {
      setPhoneViewport(tester);
      final app = await makeTestApp(const LoginScreen());
      await tester.pumpWidget(app);
      await tester.pump();

      expect(find.text('Email Address'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
    });

    testWidgets('signs in by email only: no Google or Apple buttons',
        (tester) async {
      setPhoneViewport(tester);
      final app = await makeTestApp(const LoginScreen());
      await tester.pumpWidget(app);
      await tester.pump();

      expect(find.text('Google'), findsNothing);
      expect(find.text('Apple'), findsNothing);
    });

    testWidgets('renders Forgot password link', (tester) async {
      setPhoneViewport(tester);
      final app = await makeTestApp(const LoginScreen());
      await tester.pumpWidget(app);
      await tester.pump();

      expect(find.text('Forgot password?'), findsOneWidget);
    });

    testWidgets('renders the Request a NEXUS trial link', (tester) async {
      setPhoneViewport(tester);
      final app = await makeTestApp(const LoginScreen());
      await tester.pumpWidget(app);
      await tester.pump();

      // Accounts come from a gym invite; a newcomer asks for a trial.
      expect(find.text("Don't have an account?"), findsOneWidget);
      expect(find.text('Request a NEXUS trial'), findsOneWidget);
    });

    testWidgets('password visibility toggle icon is present', (tester) async {
      setPhoneViewport(tester);
      final app = await makeTestApp(const LoginScreen());
      await tester.pumpWidget(app);
      await tester.pump();

      // Uses visibility_off_outlined (not _rounded) — eye-off = obscured by default
      expect(findGlyph(PhosphorIconsDuotone.eyeSlash), findsOneWidget);
    });
  });

  // ── 3. Signup screen ───────────────────────────────────────────────────────

  group('SignupScreen', () {
    testWidgets('renders Create account heading', (tester) async {
      setPhoneViewport(tester);
      final app = await makeTestApp(const SignupScreen());
      await tester.pumpWidget(app);
      await tester.pump();

      expect(find.text('Create account'), findsOneWidget);
    });

    testWidgets('renders FIRST and LAST name labels on step 1', (tester) async {
      setPhoneViewport(tester);
      final app = await makeTestApp(const SignupScreen());
      await tester.pumpWidget(app);
      await tester.pump();

      // Labels are uppercased via label.toUpperCase()
      expect(find.text('FIRST'), findsOneWidget);
      expect(find.text('LAST'), findsOneWidget);
    });
  });

  // ── 4. Account suspended screen ───────────────────────────────────────────

  group('AccountSuspendedScreen', () {
    testWidgets('renders block icon and heading', (tester) async {
      final app = await makeTestApp(const AccountSuspendedScreen());
      await tester.pumpWidget(app);
      await tester.pump();

      expect(findGlyph(PhosphorIconsDuotone.prohibit), findsOneWidget);
      expect(find.text('Your account is paused'), findsOneWidget);
    });

    testWidgets('renders the Logout button', (tester) async {
      final app = await makeTestApp(const AccountSuspendedScreen());
      await tester.pumpWidget(app);
      await tester.pump();

      expect(find.text('Logout'), findsOneWidget);
      expect(findGlyph(PhosphorIconsDuotone.signOut), findsOneWidget);
    });
  });

  // ── 5. Admin dashboard screen ─────────────────────────────────────────────

  group('AdminDashboardScreen', () {
    testWidgets(
      'shows "No gym assigned." when gymId is null',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              authStateProvider.overrideWith((_) => const Stream.empty()),
              currentUserModelProvider.overrideWith((_) => const Stream.empty()),
              currentGymIdProvider.overrideWith((_) => null),
              currentUserRoleProvider.overrideWith((_) => 'player'),
            ],
            child: _localizedApp(const AdminDashboardScreen()),
          ),
        );
        await tester.pump();

        expect(find.text('No gym assigned.'), findsOneWidget);
      },
    );

    testWidgets(
      'opens on the overview tab when the role is privileged and gymId is set',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              authStateProvider.overrideWith((_) => const Stream.empty()),
              currentUserModelProvider.overrideWith((_) => const Stream.empty()),
              currentGymIdProvider.overrideWith((_) => 'gym_test'),
              currentUserRoleProvider.overrideWith((_) => 'coach'),
              // Stub Firestore streams — no real network calls
              gymMembersStreamProvider.overrideWith(
                (_) => const Stream.empty(),
              ),
              gymInvitationsStreamProvider.overrideWith(
                (_) => const Stream.empty(),
              ),
            ],
            child: _localizedApp(const AdminDashboardScreen()),
          ),
        );
        await tester.pump();

        // The admin shell (a five-tab bottom bar) replaced the old screen and
        // its add button; it opens on the overview tab.
        expect(find.byType(AdminOverviewView), findsOneWidget);
        expect(find.byType(FloatingActionButton), findsNothing);
      },
    );
  });
}

// ─── Shared widget wrapper ────────────────────────────────────────────────────

/// Wraps [child] in Sizer + MaterialApp with English locale and all
/// required localization delegates.  Used when the caller controls the
/// [ProviderScope] directly (e.g. to set fine-grained overrides).
Widget _localizedApp(Widget child) {
  return Sizer(
    builder: (_, _, _) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: child,
    ),
  );
}
