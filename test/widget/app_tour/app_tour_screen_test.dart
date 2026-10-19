import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/features/app_tour/app_tour_screen.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/machines/data/machines_repository.dart';
import 'package:nexus/src/features/machines/models/machine_models.dart';
import 'package:nexus/src/features/user/models/user_model.dart';
import 'package:sizer/sizer.dart';

Widget _app({bool coach = false, bool machines = false}) => ProviderScope(
      overrides: [
        authStateProvider.overrideWith((_) => const Stream.empty()),
        currentUserModelProvider.overrideWith((_) => Stream.value(UserModel(
              uid: 'u',
              email: 'u@t.io',
              firstName: 'Salim',
              role: 'player',
              assignedCoachUid: coach ? 'c1' : null,
              createdAt: DateTime(2026, 10, 18),
            ))),
        gymMachinesProvider.overrideWith((_) => Stream.value(machines
            ? const [
                GymMachine(id: 'm', typeId: 'leg_press', name: 'LP', code: 'LP-01', qrToken: 't'),
              ]
            : const <GymMachine>[])),
      ],
      child: Sizer(builder: (_, _, _) => const MaterialApp(home: AppTourScreen())),
    );

void main() {
  for (final ar in [true, false]) {
    for (final size in [const Size(1080, 2340), const Size(720, 1280)]) {
      testWidgets('all screens, ${ar ? 'ar' : 'en'} ${size.width.toInt()}w', (t) async {
        L.code = ar ? 'ar' : 'en';
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.pumpWidget(_app(coach: ar, machines: !ar));
        await t.pump(const Duration(milliseconds: 100));
        final next = find.text(ar ? 'التالي' : 'Next');
        // The hands-on screen: «جرّبها بنفسك», or «مش هلأ» to go on.
        final notNow = find.text(ar ? 'مش هلأ' : 'Not now');
        for (var i = 1; i <= 6; i++) {
          expect(find.text(ar ? '$i من 6' : '$i of 6'), findsOneWidget);
          expect(t.takeException(), isNull, reason: 'screen $i');
          if (i == 2) {
            expect(find.text(ar ? 'جرّبها بنفسك' : 'Try it'), findsOneWidget);
          }
          if (i < 6) {
            await t.tap(i == 2 ? notNow : next);
            await t.pump();
            await t.pump(const Duration(milliseconds: 400));
          }
        }
        // The last screen starts them, and has no skip.
        expect(find.text(ar ? 'يلا نبلّش' : "Let's start"), findsOneWidget);
        expect(find.text(ar ? 'تخطّي' : 'Skip'), findsNothing);
        // Back works.
        await t.tap(find.text(ar ? 'رجوع' : 'Back'));
        await t.pump();
            await t.pump(const Duration(milliseconds: 400));
        expect(find.text(ar ? '5 من 6' : '5 of 6'), findsOneWidget);
      });
    }
  }

  testWidgets('the coach is mentioned only when there is one', (t) async {
    L.code = 'ar';
    await t.pumpWidget(_app());
    await t.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 4; i++) {
      await t.tap(find.text(i == 1 ? 'مش هلأ' : 'التالي'));
      await t.pump();
            await t.pump(const Duration(milliseconds: 400));
    }
    expect(find.text('ناديك'), findsOneWidget);
    expect(find.text('مدربك وناديك'), findsNothing);
  });
}
