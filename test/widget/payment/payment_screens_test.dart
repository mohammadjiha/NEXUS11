// test/widget/payment/payment_screens_test.dart
//
// Widget tests for the payment screens themselves, not only the money maths
// behind them (that lives in test/unit/repositories and test/unit/utils).
//
// Covered
// ───────
//  • Club finance → "Record a payment": a wrong amount is refused and nothing is
//    written; a real amount is written with the chosen method, the player's
//    paid / remaining totals move, and the sheet closes.
//  • Commission dialog (before adding a player): shows the right rate and
//    amount, "Cancel" returns not-paid, and a gym in free trial skips it.
//  • Bulk import commission dialog: totals every player's commission.
//  • Subscription checkout: plan → checkout → pay → "You're all set!".
//
// Firestore is FakeFirebaseFirestore; nothing reaches the network.

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/providers/shared_preferences_provider.dart';
import 'package:nexus/src/features/admin/data/admin_repository.dart';
import 'package:nexus/src/features/admin/presentation/views/admin_finance_view.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/payment/commission_payment_dialog.dart';
import 'package:nexus/src/features/payment/presentation/screens/payment_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../helpers/test_helpers.dart';

const _gym = 'gym_1';
const _playerUid = 'player_1';

Future<FakeFirebaseFirestore> _seedClub() async {
  final db = FakeFirebaseFirestore();
  await db.collection('users').doc(_playerUid).set({
    'uid': _playerUid,
    'email': 'ali@nexus.app',
    'firstName': 'Ali',
    'lastName': 'Saleh',
    'role': 'player',
    'gymId': _gym,
    'subscriptionPlan': 'Monthly',
    'totalAmount': 100.0,
    'amountPaid': 40.0,
    'amountRemaining': 60.0,
  });
  return db;
}

Future<Map<String, dynamic>> _player(FakeFirebaseFirestore db) async =>
    (await db.collection('users').doc(_playerUid).get()).data()!;

Future<List<Map<String, dynamic>>> _payments(FakeFirebaseFirestore db) async =>
    (await db.collection('users').doc(_playerUid).collection('payments').get())
        .docs
        .map((d) => d.data())
        .toList();

Future<void> _settle(WidgetTester tester, {int frames = 6}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await _settle(tester);
}

/// The finance view as the club's admin sees it, on [db].
Future<Widget> _adminApp(Widget child, FakeFirebaseFirestore db) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final admin = fakeUser(role: 'admin', gymId: _gym);
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authStateProvider.overrideWith((_) => const Stream.empty()),
      currentUserModelProvider.overrideWith((_) => Stream.value(admin)),
      currentGymIdProvider.overrideWith((_) => _gym),
      currentUserRoleProvider.overrideWith((_) => 'admin'),
      adminRepositoryProvider.overrideWithValue(AdminRepository(firestore: db)),
    ],
    child: Sizer(
      builder: (_, _, _) => MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: child,
      ),
    ),
  );
}

/// A button that opens [open] with this test's context and keeps what it
/// returned in [result].
class _Launcher extends StatelessWidget {
  const _Launcher(this.open, this.result);
  final Future<bool> Function(BuildContext) open;
  final List<bool> result;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () async => result.add(await open(context)),
            child: const Text('open'),
          ),
        ),
      );
}

void main() {
  // ── Club finance: record a payment ───────────────────────────────────────
  group('Club finance — record a payment', () {
    Future<FakeFirebaseFirestore> openSheet(WidgetTester tester) async {
      setPhoneViewport(tester);
      final db = await _seedClub();
      await tester.pumpWidget(await _adminApp(
        const Scaffold(body: AdminFinanceView()),
        db,
      ));
      await _settle(tester);

      await _tap(tester, find.text('Players'));
      await _tap(tester, find.text('Ali Saleh'));
      expect(find.text('Record a payment'), findsOneWidget);
      return db;
    }

    testWidgets('a missing amount is refused and nothing is written',
        (tester) async {
      final db = await openSheet(tester);

      await _tap(tester, find.text('Record payment'));

      expect(find.text('Enter a valid amount'), findsOneWidget);
      expect(find.text('Record a payment'), findsOneWidget, reason: 'sheet stays');
      expect(await _payments(db), isEmpty);
      expect((await _player(db))['amountPaid'], 40.0);
    });

    testWidgets('a real amount is saved with the chosen method',
        (tester) async {
      final db = await openSheet(tester);

      await tester.enterText(find.byType(TextField).last, '25');
      await _tap(tester, find.text('Card'));
      await _tap(tester, find.text('Record payment'));

      final payments = await _payments(db);
      expect(payments, hasLength(1));
      expect(payments.single['amount'], 25.0);
      expect(payments.single['paymentMethod'], 'Card');
      expect(payments.single['gymId'], _gym);

      final player = await _player(db);
      expect(player['amountPaid'], 65.0);
      expect(player['amountRemaining'], 35.0);

      expect(find.text('Record a payment'), findsNothing, reason: 'sheet closed');
      expect(find.text('Payment recorded'), findsOneWidget);
    });
  });

  // ── Commission before adding a player ─────────────────────────────────────
  group('Commission dialog', () {
    testWidgets('shows the rate and amount; "Cancel" means not paid',
        (tester) async {
      setPhoneViewport(tester);
      final result = <bool>[];
      await tester.pumpWidget(await makeTestApp(_Launcher(
        (ctx) => showCommissionPaymentDialog(
          context: ctx,
          monthlyPrice: 30,
          months: 3,
          gymId: '',
          playerName: 'Ali Saleh',
          operationType: 'new_player',
        ),
        result,
      )));
      await _settle(tester);

      await _tap(tester, find.text('open'));

      expect(find.text('Confirm payment'), findsOneWidget);
      // 3 months → 5%: 30 × 3 = 90.00, commission 4.500.
      expect(find.text('90.00 JD'), findsOneWidget);
      expect(find.text('Platform commission (5%)'), findsOneWidget);
      expect(find.text('4.500 JD'), findsOneWidget);

      await _tap(tester, find.text('Cancel'));
      expect(find.text('Confirm payment'), findsNothing);
      expect(result, [false]);
    });

    testWidgets('the dialog follows the app language', (tester) async {
      L.code = 'ar';
      addTearDown(() => L.code = 'en');
      setPhoneViewport(tester);
      final result = <bool>[];
      await tester.pumpWidget(await makeTestApp(_Launcher(
        (ctx) => showCommissionPaymentDialog(
          context: ctx,
          monthlyPrice: 30,
          months: 3,
          gymId: '',
          playerName: 'Ali Saleh',
          operationType: 'new_player',
        ),
        result,
      )));
      await _settle(tester);

      await _tap(tester, find.text('open'));

      expect(find.text('تأكيد الدفع'), findsOneWidget);
      expect(find.text('عمولة المنصة (5%)'), findsOneWidget);
      expect(find.text('4.500 د.أ'), findsOneWidget);
      expect(find.text('Confirm payment'), findsNothing);

      await _tap(tester, find.text('إلغاء'));
      expect(result, [false]);
    });

    testWidgets('a gym in free trial is not asked to pay', (tester) async {
      setPhoneViewport(tester);
      final db = FakeFirebaseFirestore();
      await db.collection('gyms').doc(_gym).set({'commissionEnabled': false});
      final result = <bool>[];
      await tester.pumpWidget(await makeTestApp(_Launcher(
        (ctx) => showCommissionPaymentDialog(
          context: ctx,
          monthlyPrice: 30,
          months: 1,
          gymId: _gym,
          playerName: 'Ali Saleh',
          operationType: 'new_player',
          firestore: db,
        ),
        result,
      )));
      await _settle(tester);

      await _tap(tester, find.text('open'));

      expect(find.text('Confirm payment'), findsNothing);
      expect(result, [true]);
    });

    testWidgets('bulk import totals every player\'s commission',
        (tester) async {
      setPhoneViewport(tester);
      final result = <bool>[];
      await tester.pumpWidget(await makeTestApp(_Launcher(
        (ctx) => showBulkCommissionPaymentDialog(
          context: ctx,
          gymId: '',
          players: [
            {'monthlyPrice': 30, 'months': 1}, // 7%  → 2.100
            {'monthlyPrice': 25, 'months': 6}, // 3%  → 4.500
          ],
        ),
        result,
      )));
      await _settle(tester);

      await _tap(tester, find.text('open'));

      expect(find.text('Import commission'), findsOneWidget);
      expect(find.text('2 players'), findsOneWidget);
      expect(find.text('6.600 JD'), findsOneWidget);

      await _tap(tester, find.text('Cancel'));
      expect(result, [false]);
    });
  });

  // ── Subscription checkout ─────────────────────────────────────────────────
  group('Subscription checkout', () {
    testWidgets('plan → checkout → pay → all set', (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(await makeTestApp(const PaymentScreen()));
      await _settle(tester);

      expect(find.text('Choose Plan'), findsOneWidget);

      await _tap(tester, find.text('Monthly'));
      await _tap(tester, find.text('ELITE ✨'));
      await _tap(tester, find.text('Continue with Elite'));

      expect(find.text('Checkout'), findsOneWidget);
      expect(find.textContaining('NEXUS Elite — Monthly'), findsOneWidget);

      await _tap(tester, find.textContaining('CliQ').first);
      final pay = find.textContaining('13.91 JD with CliQ');
      expect(pay, findsOneWidget);

      await _tap(tester, pay);
      // The button shows its spinner while the payment goes through.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await _settle(tester);
      expect(find.text("You're all set!"), findsOneWidget);
      expect(find.text('Start Training 💪'), findsOneWidget);
    });
  });
}
