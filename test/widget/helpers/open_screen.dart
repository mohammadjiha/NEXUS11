import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';

import 'test_helpers.dart';

/// Opens [screen] on a signed-in account ([role], gym `g1`), with Firestore
/// and Auth replaced by fakes, lets it settle for half a second and checks
/// that it is showing. Then closes it, so its timers and streams end inside
/// the test.
///
/// Pass [db] to seed data the screen should find.
Future<void> openScreen(
  WidgetTester tester,
  Widget screen, {
  String role = 'player',
  FakeFirebaseFirestore? db,
}) async {
  setPhoneViewport(tester);
  final auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'test_uid'));
  await tester.pumpWidget(await makeTestApp(
    screen,
    authUser: auth.currentUser,
    user: fakeUser(role: role, gymId: 'g1'),
    extraOverrides: [
      firestoreProvider.overrideWithValue(db ?? FakeFirebaseFirestore()),
      firebaseAuthProvider.overrideWithValue(auth),
    ],
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.byType(screen.runtimeType), findsOneWidget);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

/// Shows [widget] on its own in a page (scrollable unless [scroll] is
/// false, for a widget that fills the screen itself), the way [openScreen]
/// shows a screen, and checks it built.
Future<void> openWidget(
  WidgetTester tester,
  Widget widget, {
  String role = 'player',
  FakeFirebaseFirestore? db,
  bool scroll = true,
}) async {
  await openScreen(
    tester,
    TestPage(scroll: scroll, child: widget),
    role: role,
    db: db,
  );
}

/// A page holding one widget, scrollable unless [scroll] is false.
class TestPage extends StatelessWidget {
  /// Shows [child] in a page.
  const TestPage({super.key, required this.scroll, required this.child});
  final bool scroll;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: scroll ? SingleChildScrollView(child: child) : child,
      );
}
