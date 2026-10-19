import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/providers/shared_preferences_provider.dart';
import 'package:nexus/src/features/achievements/models/achievement.dart';
import 'package:nexus/src/features/achievements/presentation/achievement_card_screen.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/user/models/user_model.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

Future<Widget> _app(Achievement a) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        currentUserModelProvider.overrideWith(
          (ref) => Stream.value(UserModel(
              uid: 'u', email: 'u@t.io', firstName: 'Salim', createdAt: DateTime(2024))),
        ),
      ],
      child: Sizer(
        builder: (_, _, _) => MaterialApp(home: AchievementCardScreen(achievement: a)),
      ),
    );
}

void main() {
  const cards = [
    Achievement(kind: AchievementKind.workouts, count: 100),
    Achievement(kind: AchievementKind.pr, exercise: 'ضغط صدر بالبار على بنش مستوي', kg: 102.5),
    Achievement(kind: AchievementKind.streak, count: 30),
    Achievement(kind: AchievementKind.level, level: 'diamond'),
    Achievement(kind: AchievementKind.buddyGoal, count: 3),
  ];

  for (final ar in [true, false]) {
    for (final a in cards) {
      testWidgets('${a.id} renders without overflow (${ar ? 'ar' : 'en'})', (t) async {
        L.code = ar ? 'ar' : 'en';
        t.view.physicalSize = const Size(1170, 2532);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        await t.pumpWidget(await _app(a));
        await t.pumpAndSettle();
        // Every design, both sizes, with the number shown where there is one.
        for (final style in ['With the number', 'With my photo', 'Simple']) {
          final chip = find.text(ar ? {'With the number': 'مع الرقم', 'With my photo': 'مع صورتي', 'Simple': 'بسيطة'}[style]! : style);
          await t.tap(chip);
          await t.pump();
          for (final size in ['Post', 'Story']) {
            await t.tap(find.text(ar ? {'Post': 'منشور', 'Story': 'قصة'}[size]! : size));
            await t.pump();
            expect(t.takeException(), isNull, reason: '$style $size');
          }
        }
        expect(find.text(a.headline(ar: ar)), findsOneWidget);
        // The weight stays off until asked.
        if (a.hasPrivateNumber) {
          expect(find.textContaining('102.5'), findsNothing);
        }
      });
    }
  }
}
