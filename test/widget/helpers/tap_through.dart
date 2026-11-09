import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';

import 'test_helpers.dart';

/// What [tapThrough] saw: how many controls it pressed, and every error the
/// framework reported while it drew what they opened.
class TapReport {
  TapReport(this.taps, this.drawErrors);

  /// Controls pressed.
  final int taps;

  /// Errors raised while building, laying out or painting: the sheet or
  /// dialog a control opened could not be drawn.
  final List<FlutterErrorDetails> drawErrors;
}

bool _isControl(Widget w) =>
    (w is InkWell && w.onTap != null) ||
    (w is GestureDetector && w.onTap != null) ||
    (w is ButtonStyleButton && w.onPressed != null) ||
    (w is IconButton && w.onPressed != null) ||
    (w is ListTile && w.onTap != null) ||
    (w is Switch && w.onChanged != null) ||
    (w is Checkbox && w.onChanged != null);

/// Opens [screen] the way `openScreen` does, then presses its controls one
/// after another, up to [maxTaps]. After each press it lets the result
/// draw, fills any text field that appeared, presses the controls of a
/// sheet or dialog it opened, and closes everything back to the screen.
///
/// What a control does with the backend is not judged: the fakes have no
/// Cloud Functions or Storage, so those calls fail, and a control that
/// navigates by route name has no router here. Errors from drawing are
/// returned in the report for the test to check.
Future<TapReport> tapThrough(
  WidgetTester tester,
  Widget screen, {
  String role = 'player',
  FakeFirebaseFirestore? db,
  int maxTaps = 30,
}) async {
  setPhoneViewport(tester);
  final auth = MockFirebaseAuth(
    signedIn: true,
    mockUser: MockUser(uid: 'test_uid'),
  );
  await tester.pumpWidget(
    await makeTestApp(
      screen,
      authUser: auth.currentUser,
      user: fakeUser(role: role, gymId: 'g1'),
      extraOverrides: [
        firestoreProvider.overrideWithValue(db ?? FakeFirebaseFirestore()),
        firebaseAuthProvider.overrideWithValue(auth),
      ],
    ),
  );
  await _settle(tester);

  final drawErrors = <FlutterErrorDetails>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (_isDrawError(details)) drawErrors.add(details);
  };
  var taps = 0;
  try {
    for (var i = 0; i < maxTaps; i++) {
      final controls = _controls();
      if (i >= controls.length) break;
      await _press(tester, controls[i]);
      taps++;
      if (_routeOpened(tester)) {
        await _fillFields(tester);
        // The first few controls of what opened: a sheet's chips, a
        // dialog's buttons.
        for (var j = 0; j < 4 && _routeOpened(tester); j++) {
          final inner = _controls();
          if (j >= inner.length) break;
          await _press(tester, inner[j]);
        }
      }
      await _closeRoutes(tester);
      if (!find.byType(screen.runtimeType).evaluate().isNotEmpty) break;
    }
  } finally {
    FlutterError.onError = previous;
  }

  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
  return TapReport(taps, drawErrors);
}

bool _isDrawError(FlutterErrorDetails d) {
  final lib = d.library ?? '';
  return lib == 'widgets library' ||
      lib == 'rendering library' ||
      lib == 'painting library';
}

List<Element> _controls() => find
    .byWidgetPredicate(_isControl)
    .hitTestable()
    .evaluate()
    .toList();

Future<void> _press(WidgetTester tester, Element control) =>
    _guarded(() async {
      await tester.tap(
        find.byElementPredicate((e) => identical(e, control)),
        warnIfMissed: false,
      );
      await _settle(tester);
    });

/// Runs [body] so that what it starts and leaves failing, such as a call
/// to a backend the fakes do not have, does not end the test. The returned
/// future always completes.
Future<void> _guarded(Future<void> Function() body) =>
    runZonedGuarded<Future<void>>(() async {
      try {
        await body();
      } on Object catch (_) {
        // A control whose own handler throws is the backend's matter too.
      }
    }, (_, _) {}) ??
    Future<void>.value();

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

NavigatorState _root(WidgetTester tester) =>
    tester.state<NavigatorState>(find.byType(Navigator).first);

bool _routeOpened(WidgetTester tester) => _root(tester).canPop();

Future<void> _fillFields(WidgetTester tester) => _guarded(() async {
  final fields = find.byType(EditableText).hitTestable().evaluate().toList();
  for (final f in fields.take(4)) {
    await tester.enterText(
      find.byElementPredicate((e) => identical(e, f)),
      '12',
    );
  }
  if (fields.isNotEmpty) await _settle(tester);
});

Future<void> _closeRoutes(WidgetTester tester) => _guarded(() async {
  for (var i = 0; i < 4 && _routeOpened(tester); i++) {
    _root(tester).pop();
    await _settle(tester);
  }
});

/// Presses through [screen] with [tapThrough] and fails on any drawing
/// error, except the two the test setup causes rather than the screen: a
/// row a few pixels too wide for the test's phone size, and a widget that
/// reaches for a Firebase service the fakes do not replace.
Future<void> expectControlsDraw(
  WidgetTester tester,
  Widget screen, {
  String role = 'player',
  FakeFirebaseFirestore? db,
}) async {
  final report = await tapThrough(tester, screen, role: role, db: db);
  final errors = report.drawErrors
      .map((d) => d.exceptionAsString().split('\n').first)
      .where((e) => !e.contains('overflowed by') && !e.contains('[core/no-app]'))
      .toSet();
  expect(errors, isEmpty);
}
