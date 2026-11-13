import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart'
    show firebaseAuthProvider;
import 'package:nexus/src/features/super_admin/presentation/shell/sa_add_player.dart';
import 'package:nexus/src/features/user/data/user_repository.dart'
    show firestoreProvider;
import 'package:sizer/sizer.dart';

Widget _host(
  FakeFirebaseFirestore db,
  void Function(BuildContext, WidgetRef) onOpen,
) =>
    ProviderScope(
      overrides: [
        firestoreProvider.overrideWithValue(db),
        firebaseAuthProvider.overrideWithValue(MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: 'sa', email: 'sa@nexus.com'),
        )),
      ],
      child: Sizer(
        builder: (_, _, _) => MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => onOpen(context, ref),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  // Regression: the club-code and allow-email dialogs disposed their text
  // controllers as soon as showDialog returned, while the dialog was still
  // animating out — the TextField then read a disposed controller and the
  // app's error screen ("حدث خطأ ما") took over.
  testWidgets('club-code dialog closes without using a disposed controller',
      (tester) async {
    await tester.pumpWidget(
        _host(FakeFirebaseFirestore(), (c, r) => saAddPlayerByCode(c, r)));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '999999');
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets(
      'allow-email asks for the email only and lets that email join '
      'the club as a player', (tester) async {
    final db = FakeFirebaseFirestore();
    await db.collection('gyms').doc('G1').set({'name': 'Alpha'});
    await tester.pumpWidget(_host(
        db, (c, r) => saInvitePlayerEmail(c, r, gymId: 'G1', gymName: 'Alpha')));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    await tester.enterText(find.byType(TextField), ' New.Player@Example.com ');
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final invite = await db
        .collection('gyms')
        .doc('G1')
        .collection('memberEmails')
        .doc('new.player@example.com')
        .get();
    expect(invite.exists, isTrue);
    expect(invite.data()?['role'], 'player');
    expect(invite.data()?['status'], 'active');
    expect(invite.data()?['addedBy'], 'sa');
  });

  testWidgets('allow-email refuses an email that already has an account',
      (tester) async {
    final db = FakeFirebaseFirestore();
    await db
        .collection('users')
        .doc('u1')
        .set({'email': 'taken@example.com', 'gymId': 'OTHER'});
    await tester.pumpWidget(_host(
        db, (c, r) => saInvitePlayerEmail(c, r, gymId: 'G1', gymName: 'Alpha')));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'taken@example.com');
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();

    final invites =
        await db.collection('gyms').doc('G1').collection('memberEmails').get();
    expect(invites.docs, isEmpty);
  });
}
