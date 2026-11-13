import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_add_player.dart';
import 'package:nexus/src/features/user/data/user_repository.dart'
    show firestoreProvider;
import 'package:sizer/sizer.dart';

void main() {
  // Regression: the club-code and allow-email dialogs disposed their text
  // controllers as soon as showDialog returned, while the dialog was still
  // animating out — the TextField then read a disposed controller and the
  // app's error screen ("حدث خطأ ما") took over.
  testWidgets('club-code dialog closes without using a disposed controller',
      (tester) async {
    final db = FakeFirebaseFirestore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [firestoreProvider.overrideWithValue(db)],
        child: Sizer(
          builder: (_, _, _) => MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => saAddPlayerByCode(context, ref),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '999999');
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsNothing);
  });
}
