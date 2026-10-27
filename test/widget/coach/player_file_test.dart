// flutter test test/widget/coach/player_file_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/providers/shared_preferences_provider.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/coaching/services/player_file.dart';
import 'package:nexus/src/features/nutrition/data/water_repository.dart';
import 'package:nexus/src/features/player/providers/dashboard_providers.dart';
import 'package:nexus/src/features/user/models/user_model.dart';
import 'package:nexus/src/features/wearables/providers/wearables_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the player file carries what the app knows and skips the rest',
      (tester) async {
    final today = DateTime.now();
    final user = UserModel(
      uid: 'test_uid',
      email: 'test@nexus.app',
      createdAt: DateTime(2024),
      subscriptionPlan: 'monthly',
      subscriptionEnd: DateTime(today.year, today.month, today.day + 10),
      amountRemaining: 20,
      allergies: 'peanuts',
      currentStreak: 3,
      longestStreak: 9,
    );
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    late WidgetRef captured;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authStateProvider.overrideWith((_) => const Stream.empty()),
        currentUserModelProvider.overrideWith((_) => Stream.value(user)),
        nutritionTodayProvider.overrideWithValue({'cKcal': 1200, 'tKcal': 2000}),
        waterTodayProvider.overrideWith((_) => Stream.value(1500)),
        stepsProvider.overrideWith((_) => Stream.value(6400)),
        wearableLinkedProvider.overrideWith((_) async => false),
        sleepSummaryProvider.overrideWith((_) async => null),
        heartRateProvider.overrideWith((_) async => null),
        heartRateRangeProvider.overrideWith((_) async => null),
        activeEnergyProvider.overrideWith((_) async => 0),
      ],
      child: Consumer(builder: (context, ref, _) {
        captured = ref;
        return const SizedBox();
      }),
    ));

    final file = await tester.runAsync(() => buildPlayerFile(captured));

    expect(file, startsWith('\nFULL PLAYER FILE'));
    expect(file, contains('Food: 1200 / 2000 kcal'));
    expect(file, contains('Water: 1500 / 2000 ml'));
    expect(file, contains('Steps: 6400 /'));
    expect(file, contains('Watch/health app linked: no'));
    expect(file, contains('Food allergies: peanuts'));
    expect(file, contains('Subscription monthly, ends'));
    expect(file, contains('(10 days left)'));
    expect(file, contains('still owes 20 JOD'));
    expect(file, contains('Streak 3 (best 9)'));
    // Nothing logged, nothing said: no sleep or heart-rate lines.
    expect(file, isNot(contains('sleep:')));
    expect(file, isNot(contains('Heart rate')));
  });
}
