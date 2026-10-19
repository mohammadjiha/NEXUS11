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

  test('after the workout: home in detail, the other tabs, then the end', () {
    expect(kTourSteps.first, TourPractice.home);
    expect(kTourSteps.last, TourPractice.community);
    expect([for (final s in kTourSteps) tourStepTab(s)], [0, null, null, null, null, 3, 2, 4]);
    // Every home section has its own key on the home screen.
    for (final s in kTourSteps) {
      if (tourStepTab(s) == null) expect(tourHomeKeys[s], isNotNull, reason: s.name);
    }
    expect(nextTourStep(TourPractice.home), TourPractice.homeHeader);
    expect(nextTourStep(TourPractice.homeCoaches), TourPractice.nutrition);
    expect(nextTourStep(TourPractice.community), isNull);
  });
}
