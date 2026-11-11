import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/trial/data/trial_service.dart';
import 'package:nexus/src/features/trial/presentation/trial_start_screen.dart';
import '../../helpers/test_helpers.dart';

void main() {
  testWidgets('failed activation exposes a retry in the same session', (
    tester,
  ) async {
    setPhoneViewport(tester);
    var attempts = 0;
    final app = await makeTestApp(
      const TrialStartScreen(),
      extraOverrides: [
        trialStarterProvider.overrideWithValue(() async {
          attempts++;
          if (attempts == 1) throw StateError('offline');
        }),
      ],
    );
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });
}
