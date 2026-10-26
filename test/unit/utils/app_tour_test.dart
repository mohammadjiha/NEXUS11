import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/app_tour/app_tour_state.dart';
import 'package:nexus/src/features/app_tour/tour_practice.dart';

void main() {
  final now = DateTime(2026, 10, 19, 12);
  const unseen = TourState(loaded: true);
  final seen = TourState(loaded: true, seenAt: DateTime(2026, 10, 18));

  test('a new player gets the tour by itself, once', () {
    expect(tourAutoOpens(state: unseen, role: 'player', accountCreated: now, now: now), isTrue);
    expect(tourAutoOpens(state: seen, role: 'player', accountCreated: now, now: now), isFalse);
  });

  test('not before we know, not for staff, not for old accounts', () {
    expect(tourAutoOpens(state: const TourState(), role: 'player', accountCreated: now, now: now), isFalse);
    expect(tourAutoOpens(state: unseen, role: 'coach', accountCreated: now, now: now), isFalse);
    expect(
      tourAutoOpens(state: unseen, role: 'player', accountCreated: now.subtract(const Duration(days: 30)), now: now),
      isFalse,
    );
  });

  test('older players get the card instead, until they take it or close it', () {
    final old = now.subtract(const Duration(days: 30));
    expect(tourCardShows(state: unseen, role: 'player', accountCreated: old, now: now), isTrue);
    expect(tourCardShows(state: seen, role: 'player', accountCreated: old, now: now), isFalse);
    expect(
      tourCardShows(
          state: TourState(loaded: true, cardDismissedAt: now), role: 'player', accountCreated: old, now: now),
      isFalse,
    );
    // A new account opens the tour, it doesn't need the card.
    expect(tourCardShows(state: unseen, role: 'player', accountCreated: now, now: now), isFalse);
  });

  test('after the practice: the Workout tab in detail, then each tab, then the end', () {
    expect(kTourSteps.first, TourPractice.wLog);
    expect(kTourSteps.last, TourPractice.cAdd);
    // Tabs: the Workout tab first and longest, then Home, Nutrition,
    // Community — each opened by tapping it. The Hub has no tab any more.
    expect([for (final s in kTourSteps) if (tourStepIsTap(s)) tourStepTab(s)], [0, 3, 4]);
    expect(kTourSteps.where((s) => tourStepTab(s) == 1).length, 11);
    expect(tourStepTab(TourPractice.homeCoaches), 0);
    expect(kTourSteps.where((s) => tourStepTab(s) == 2), isEmpty);
    expect(tourStepTab(TourPractice.nMeals), 3);
    expect(tourStepTab(TourPractice.cAdd), 4);
    // Every section has its own key on the real screen.
    for (final s in kTourSteps) {
      expect(tourSectionKeys.containsKey(s), !tourStepIsTap(s), reason: s.name);
    }
    expect(nextTourStep(TourPractice.wHistory), TourPractice.tapHome);
    // Home as it is now: the date header, the pills, the rings — and it ends
    // on the bar scrolled down and the «+» that holds the Hub's tools.
    expect(nextTourStep(TourPractice.homeHeader), TourPractice.homePills);
    expect(nextTourStep(TourPractice.homePills), TourPractice.homeRings);
    expect(nextTourStep(TourPractice.homeCoaches), TourPractice.homeAsk);
    expect(nextTourStep(TourPractice.homeAsk), TourPractice.homePlus);
    expect(nextTourStep(TourPractice.homePlus), TourPractice.tapNutrition);
    expect(nextTourStep(TourPractice.cAdd), isNull);
  });
}
