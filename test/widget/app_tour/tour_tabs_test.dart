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

/// A bottom bar of five keyed tabs under the tour's coach, at [step].
Future<ProviderContainer> _pump(WidgetTester t, TourPractice step, {bool coach = false}) async {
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
  c.read(tourPracticeProvider.notifier).set(step);
  await t.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: Sizer(
      builder: (_, _, _) => MaterialApp(
        home: Scaffold(
          body: Stack(fit: StackFit.expand, children: [
            Align(
              alignment: Alignment.bottomCenter,
              child: Row(children: [
                for (var i = 0; i < 5; i++)
                  Expanded(child: SizedBox(key: tourTabKeys[i], height: 60)),
              ]),
            ),
            const TourWorkoutCoach(),
          ]),
        ),
      ),
    ),
  ));
  await t.pump();
  await t.pump();
  return c;
}

void main() {
  testWidgets('home, nutrition, hub, community — from outside, in order', (t) async {
    L.code = 'ar';
    final c = await _pump(t, TourPractice.home);
    for (final (title, step) in [
      ('الرئيسية · 1 من 4', TourPractice.home),
      ('التغذية · 2 من 4', TourPractice.nutrition),
      ('المركز · 3 من 4', TourPractice.hub),
    ]) {
      expect(find.text(title), findsOneWidget);
      expect(c.read(tourPracticeProvider), step);
      await t.tap(find.text('التالي'));
      await t.pump();
      await t.pump();
    }
    expect(find.text('المجتمع · 4 من 4'), findsOneWidget);
    expect(find.text('يلا نبلّش'), findsOneWidget);
    expect(t.takeException(), isNull);
    // The end: off to the Workout tab to start.
    await t.tap(find.text('يلا نبلّش'));
    await t.pump();
    expect(c.read(tourPracticeProvider), TourPractice.off);
    expect(c.read(bottomNavIndexProvider), 1);
  });

  testWidgets('the coach is mentioned only when there is one', (t) async {
    L.code = 'ar';
    await _pump(t, TourPractice.hub);
    expect(find.textContaining('راسل مدربك'), findsNothing);
    await _pump(t, TourPractice.hub, coach: true);
    expect(find.textContaining('راسل مدربك'), findsOneWidget);
  });

  testWidgets('skip ends the walk', (t) async {
    L.code = 'ar';
    final c = await _pump(t, TourPractice.nutrition);
    await t.tap(find.text('تخطّي الجولة'));
    await t.pump();
    expect(c.read(tourPracticeProvider), TourPractice.off);
    expect(find.text('التغذية · 2 من 4'), findsNothing);
  });
}
