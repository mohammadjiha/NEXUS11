import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/features/app_tour/tour_practice.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/player/presentation/screens/player_dashboard_screen.dart'
    show bottomNavIndexProvider;
import 'package:nexus/src/features/user/models/user_model.dart';
import 'package:sizer/sizer.dart';

/// The app as the tour sees it: every section the tour lights in one
/// scrolling page — but [missing] — and a bottom bar of five tabs that
/// switch the tab when tapped.
Future<ProviderContainer> _pump(WidgetTester t,
    {bool coach = false, Set<TourPractice> missing = const {}}) async {
  final c = ProviderContainer(overrides: [
    authStateProvider.overrideWith((_) => const Stream.empty()),
    currentUserModelProvider.overrideWith((_) => Stream.value(UserModel(
          uid: 'u',
          email: 'u@t.io',
          role: 'player',
          assignedCoachUid: coach ? 'c1' : null,
          createdAt: DateTime(2026, 10, 18),
        ))),
  ]);
  addTearDown(c.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: Sizer(
      builder: (_, _, _) => MaterialApp(
        home: Scaffold(
          body: Stack(fit: StackFit.expand, children: [
            SingleChildScrollView(
              child: Column(children: [
                for (final e in tourSectionKeys.entries)
                  if (!missing.contains(e.key)) SizedBox(key: e.value, height: 120),
              ]),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Row(children: [
                for (var i = 0; i < 5; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => c.read(bottomNavIndexProvider.notifier).setIndex(i),
                      child: SizedBox(key: tourTabKeys[i], height: 60),
                    ),
                  ),
              ]),
            ),
            const TourWorkoutCoach(),
          ]),
        ),
      ),
    ),
  ));
  await t.pump();
  return c;
}

/// Lets a step find its section and scroll to it.
Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('the whole walk: sections with «التالي», tabs by tapping them', (t) async {
    L.code = 'ar';
    final c = await _pump(t);
    c.read(tourPracticeProvider.notifier).show(kTourSteps.first);
    await _settle(t);
    for (final s in kTourSteps) {
      expect(c.read(tourPracticeProvider), s);
      expect(t.takeException(), isNull, reason: s.name);
      if (tourStepIsTap(s)) {
        // The real tab is lit and takes the tap.
        expect(c.read(bottomNavIndexProvider), isNot(tourStepTab(s)));
        await t.tap(find.byKey(tourTabKeys[tourStepTab(s)]));
      } else {
        expect(c.read(bottomNavIndexProvider), tourStepTab(s), reason: s.name);
        // Scrolled into view before it is lit.
        final r = t.getRect(find.byKey(tourSectionKeys[s]!));
        expect(r.top >= 0 && r.bottom <= 600, isTrue, reason: '${s.name} at $r');
        await t.tap(find.text(s == kTourSteps.last ? 'يلا نبلّش' : 'التالي'));
      }
      await _settle(t);
    }
    // The end: seen, and off to the Workout tab to start.
    expect(c.read(tourPracticeProvider), TourPractice.off);
    expect(c.read(bottomNavIndexProvider), 1);
  });

  testWidgets('a section this player does not have is passed over', (t) async {
    L.code = 'ar';
    final c = await _pump(t, missing: {TourPractice.wEdit, TourPractice.wIntro});
    c.read(tourPracticeProvider.notifier).show(TourPractice.wLog);
    await _settle(t);
    expect(find.text('سجلّك'), findsOneWidget);
    await t.tap(find.text('التالي'));
    await _settle(t);
    expect(c.read(tourPracticeProvider), TourPractice.wWeek);
    expect(find.text('أسبوعك'), findsOneWidget);
    c.read(tourPracticeProvider.notifier).show(TourPractice.wBlock);
    await _settle(t);
    await t.tap(find.text('التالي'));
    await _settle(t);
    expect(c.read(tourPracticeProvider), TourPractice.wScan);
  });

  testWidgets('the coach is mentioned only when there is one', (t) async {
    L.code = 'ar';
    var c = await _pump(t);
    c.read(tourPracticeProvider.notifier).show(TourPractice.homeCoaches);
    await _settle(t);
    expect(find.text('المدرب الذكي بيرد على أسئلتك بأي وقت.'), findsOneWidget);
    c = await _pump(t, coach: true);
    c.read(tourPracticeProvider.notifier).show(TourPractice.homeCoaches);
    await _settle(t);
    expect(
        find.text('المدرب الذكي بيرد عليك بأي وقت، ومدربك على بعد كبسة.'),
        findsOneWidget);
  });

  testWidgets('skip ends the tour', (t) async {
    L.code = 'ar';
    final c = await _pump(t);
    c.read(tourPracticeProvider.notifier).show(TourPractice.nTools);
    await _settle(t);
    await t.tap(find.text('تخطّي الجولة'));
    await t.pump();
    expect(c.read(tourPracticeProvider), TourPractice.off);
    expect(find.text('تخطّي الجولة'), findsNothing);
  });
}
