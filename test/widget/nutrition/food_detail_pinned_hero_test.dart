import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/food_detail_screen.dart';
import 'package:nexus/src/features/nutrition/providers/food_image_provider.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';

import '../helpers/sample_models.dart';
import '../helpers/test_helpers.dart';

void main() {
  testWidgets('food detail hero stays pinned while the page scrolls under it',
      (tester) async {
    setPhoneViewport(tester);
    // Overflow errors are silenced by setPhoneViewport; catch them here so a
    // hero that no longer fits its fixed height still fails this test.
    final overflows = <String>[];
    final silenced = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.toString().contains('overflowed')) {
        overflows.add(details.toString());
      }
      silenced?.call(details);
    };
    addTearDown(() => FlutterError.onError = silenced);

    final auth =
        MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'test_uid'));
    await tester.pumpWidget(await makeTestApp(
      FoodDetailScreen(
        navigatorKey: GlobalKey<NavigatorState>(),
        food: sampleFood,
      ),
      authUser: auth.currentUser,
      user: fakeUser(gymId: 'g1'),
      extraOverrides: [
        firestoreProvider.overrideWithValue(FakeFirebaseFirestore()),
        firebaseAuthProvider.overrideWithValue(auth),
      ],
    ));
    await tester.pump(const Duration(milliseconds: 300));

    final disc = find.byType(FoodImage);
    expect(disc, findsOneWidget);
    final discBefore = tester.getTopLeft(disc);

    final title = find.text(sampleFood.name);
    final titleBefore = tester.getTopLeft(title);

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300));
    await tester.pump(const Duration(milliseconds: 300));

    // The hero has not moved…
    expect(tester.getTopLeft(disc), discBefore);
    // …while the content under it has.
    expect(tester.getTopLeft(title).dy, lessThan(titleBefore.dy - 100));
    expect(overflows, isEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
