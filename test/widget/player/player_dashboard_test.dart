// test/widget/player/player_dashboard_test.dart
//
// Detailed widget tests for PlayerDashboardScreen.
//
// ⚠️ Tests inside the group "BUGS — assert intended behaviour" assert what the
// screen SHOULD do. Failures there document real bugs (see the report).

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/design/app_glyph.dart';
import 'package:nexus/src/core/providers/shared_preferences_provider.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/player/presentation/screens/player_dashboard_screen.dart';
import 'package:nexus/src/features/user/models/user_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../helpers/test_helpers.dart';

UserModel _player({
  DateTime? subscriptionEnd,
  DateTime? subscriptionStart,
  double amountRemaining = 0,
  String role = 'player',
  String? assignedCoachUid,
  String? assignedCoachName,
  bool isActive = true,
}) =>
    UserModel(
      uid: 'p1',
      email: 'player@nexus.app',
      firstName: 'Sami',
      lastName: 'Ali',
      role: role,
      emailVerified: true,
      createdAt: DateTime(2024),
      subscriptionStart: subscriptionStart ?? DateTime(2024),
      subscriptionEnd: subscriptionEnd,
      amountRemaining: amountRemaining,
      assignedCoachUid: assignedCoachUid,
      assignedCoachName: assignedCoachName,
      isActive: isActive,
    );

Widget _wrap(SharedPreferences prefs, UserModel user) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const PlayerDashboardScreen()),
      GoRoute(
        path: '/admin',
        builder: (_, _) => const Scaffold(body: Text('ADMIN_ROUTE')),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (_, _) => const Scaffold(body: Text('ONBOARDING_ROUTE')),
      ),
      GoRoute(
        path: '/account_suspended',
        builder: (_, _) => const Scaffold(body: Text('SUSPENDED_ROUTE')),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authStateProvider.overrideWith((_) => const Stream.empty()),
      currentUserModelProvider.overrideWith((_) => Stream.value(user)),
      // Derives from the Firebase auth user (empty stream here) — override
      // directly so the greeting shows the model's first name.
      currentUserFirstNameProvider.overrideWith((_) => user.firstName),
    ],
    child: Sizer(
      builder: (_, _, _) => MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
      ),
    ),
  );
}

/// Settles the dashboard, then runs out the plan-questionnaire prompt's
/// 1.8 s start-up delay so no timer is left pending when the test ends.
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}

/// Finds the [AppGlyph] showing [icon].
Finder findGlyph(DuoIcon icon) =>
    find.byWidgetPredicate((w) => w is AppGlyph && w.icon == icon);

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  group('PlayerDashboardScreen — rendering', () {
    testWidgets('renders greeting with first name, plan card and day stats',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player()));
      await _settle(tester);

      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('Sami'), findsOneWidget);
      // No plan set up yet: the plan card invites the player to build one.
      expect(find.text('No plan yet'), findsOneWidget);
      expect(find.text('Calories'), findsWidgets);
      expect(find.text('Steps'), findsOneWidget);
      expect(find.text('Water'), findsOneWidget);
    });

    testWidgets('shows the week with seven day cells', (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player()));
      await _settle(tester);
      expect(find.text('Your week'), findsOneWidget);
      // Saturday to Friday: S S M T W T F.
      expect(find.text('S'), findsNWidgets(2));
      expect(find.text('M'), findsOneWidget);
      expect(find.text('F'), findsOneWidget);
      // Nothing logged yet, so no day carries a tick.
      expect(findGlyph(PhosphorIconsDuotone.check), findsNothing);
    });

    testWidgets('no admin shortcut for player role', (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player()));
      await _settle(tester);
      expect(findGlyph(PhosphorIconsDuotone.shieldCheck), findsNothing);
    });

    testWidgets(
        'no admin shortcut for coach role (S3 fix — coach is privileged but '
        'not admin-level; the button used to show then AdminDashboardScreen '
        'would immediately bounce the coach back to /dashboard)',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player(role: 'coach')));
      await _settle(tester);
      expect(findGlyph(PhosphorIconsDuotone.shieldCheck), findsNothing);
    });

    testWidgets('admin shortcut visible for admin-level roles (owner/admin/gym_admin)',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player(role: 'owner')));
      await _settle(tester);
      expect(findGlyph(PhosphorIconsDuotone.shieldCheck), findsOneWidget);
    });
  });

  group('PlayerDashboardScreen — subscription & payments', () {
    testWidgets(
        'expired subscription: no local blocking dialog/AbsorbPointer '
        '(S2 fix — the screen used to duplicate this with a broken '
        'AbsorbPointer + dialog + banner; blocking now relies entirely on '
        "app_router.dart's redirect to /subscription_expired, a proper "
        'full-screen block that this isolated widget test cannot reach '
        'since it builds PlayerDashboardScreen directly without going '
        'through the real router)', (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(
        prefs,
        _player(subscriptionEnd: DateTime.now().subtract(const Duration(days: 10))),
      ));
      await _settle(tester);

      expect(find.text('Subscription Expired'), findsNothing,
          reason: 'The local AlertDialog was removed — the router owns this now');
      // The screen no longer wraps its content in its OWN absorbing
      // AbsorbPointer. Don't assert zero AbsorbPointer ancestors outright —
      // Flutter's own Material/Scaffold internals legitimately include a
      // non-absorbing AbsorbPointer(absorbing: false) ancestor here, which
      // is harmless and unrelated to the removed blocking overlay. Assert
      // none of them are actually absorbing instead (same check as the
      // "active subscription" test below).
      final absorbers = tester.widgetList<AbsorbPointer>(find.ancestor(
        of: find.text('ACTIVE DAYS'),
        matching: find.byType(AbsorbPointer),
      ));
      expect(absorbers.any((w) => w.absorbing), isFalse,
          reason: 'Screen no longer wraps its content in its own '
              'absorbing AbsorbPointer');
    });

    testWidgets('active subscription: no dialog, content not absorbed',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(
        prefs,
        _player(subscriptionEnd: DateTime.now().add(const Duration(days: 30))),
      ));
      await _settle(tester);

      expect(find.text('Subscription Expired'), findsNothing);
      final absorbers = tester.widgetList<AbsorbPointer>(find.ancestor(
        of: find.text('ACTIVE DAYS'),
        matching: find.byType(AbsorbPointer),
      ));
      expect(absorbers.any((w) => w.absorbing), isFalse,
          reason: 'Active subscription must not be blocked');
    });

    testWidgets('warning banner appears when ≤ 7 days remain', (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(
        prefs,
        _player(subscriptionEnd: DateTime.now().add(const Duration(days: 5))),
      ));
      await _settle(tester);
      expect(find.text('Your subscription ends in 5 days'), findsOneWidget);
    });

    testWidgets('outstanding balance banner appears when amountRemaining > 0',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player(amountRemaining: 150)));
      await _settle(tester);
      expect(findGlyph(PhosphorIconsDuotone.money), findsOneWidget);
      expect(find.textContaining('150.00 JOD outstanding'), findsOneWidget);
    });

    testWidgets('no balance banner when amountRemaining == 0', (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player()));
      await _settle(tester);
      expect(findGlyph(PhosphorIconsDuotone.money), findsNothing);
    });

    testWidgets(
        'suspended account: no local redirect call (enforcement moved to '
        "the router — the screen's own ref.listen that called "
        "context.go('/account_suspended') on every stream emission was "
        'removed as redundant with app_router.dart, which already watches '
        'the same isActive field via _authNotifier.userSuspended; this '
        'isolated widget test builds PlayerDashboardScreen directly, '
        "without the real router, so it can no longer reach '/account_"
        "suspended' from here)", (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player(isActive: false)));
      await _settle(tester);
      expect(find.text('SUSPENDED_ROUTE'), findsNothing);
      // The dashboard itself still renders normally — it doesn't crash or
      // block on a suspended model; the router is solely responsible for
      // keeping a suspended player off this screen in the first place.
      expect(find.text('Calories'), findsWidgets);
    });
  });

  group('PlayerDashboardScreen — coach card', () {
    testWidgets('tapping human coach card without a coach shows SnackBar',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player()));
      await _settle(tester);

      await tester.dragUntilVisible(
        find.text('Assigned Coach'),
        find.byType(SingleChildScrollView).first,
        const Offset(0, -300),
      );
      await tester.tap(find.text('Assigned Coach'));
      await tester.pump();
      expect(find.text('No coach assigned yet.'), findsOneWidget);
    });

    testWidgets('assignedCoachName is used as card title when set',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(
        prefs,
        _player(assignedCoachUid: 'c9', assignedCoachName: 'Captain Omar'),
      ));
      await _settle(tester);
      await tester.dragUntilVisible(
        find.text('Captain Omar'),
        find.byType(SingleChildScrollView).first,
        const Offset(0, -300),
      );
      expect(find.text('Captain Omar'), findsOneWidget);
    });
  });

  // ─── BUGS — regressions guards for bugs that were fixed ────
  group('BUGS — assert intended behaviour', () {
    testWidgets(
        'BUG-5: sub that expired hours ago must show "expired", not '
        '"expires in 0 days"', (tester) async {
      // isExpired uses isBefore(now) → true, but the inline card uses
      // difference().inDays which truncates to 0 → shows the ORANGE
      // "expires in 0 days" warning alongside the RED expired overlay.
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(
        prefs,
        _player(subscriptionEnd: DateTime.now().subtract(const Duration(hours: 3))),
      ));
      await _settle(tester);

      // Only the inline stats card shows this now — the top red banner was
      // removed in the S2 fix (it duplicated the router's own full-screen
      // /subscription_expired block, and never worked correctly anyway).
      expect(
        find.textContaining('Your subscription has ended'),
        findsOneWidget,
        reason: 'Expired sub must show the expired message',
      );
      expect(
        find.textContaining('ends in 0'),
        findsNothing,
        reason: 'Must not claim the sub is still active for 0 more days',
      );
    });

    testWidgets(
        'BUG-6: hardcoded fake health metrics (148 bpm / 7.2 hrs sleep) '
        'should not be presented as real data', (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player()));
      await _settle(tester);
      // No wearable is connected in this test — showing literal values is
      // misleading. Expect placeholders instead.
      expect(find.text('148'), findsNothing,
          reason: 'Avg HR is hardcoded to 148 regardless of any device');
      expect(find.text('7.2'), findsNothing,
          reason: 'Sleep is hardcoded to 7.2 hrs regardless of any device');
    });

    testWidgets(
        'BUG-7: AI coach badge count is hardcoded to 3 unread messages',
        (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(_wrap(prefs, _player()));
      await _settle(tester);
      await tester.dragUntilVisible(
        find.text('Smart Coach'),
        find.byType(SingleChildScrollView).first,
        const Offset(0, -300),
      );
      // Scope to the AI coach card so calendar date numbers don't collide.
      final aiCard = find
          .ancestor(
            of: find.text('Smart Coach'),
            matching: find.byType(GestureDetector),
          )
          .first;
      expect(
        find.descendant(of: aiCard, matching: find.text('3')),
        findsNothing,
        reason: 'Badge shows "3" even when there are zero AI messages',
      );
    });
  });
}
