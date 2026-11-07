part of '../vendor_dashboard_screen.dart';

/// This account's vendorId, read from its own user document.
///
/// Not cached in the auth notifier: it is read once per session by one screen,
/// and putting it in global auth state would mean every other screen carries a
/// field that only a kitchen ever uses.
final _myVendorIdProvider = FutureProvider.autoDispose<String?>((ref) async {
  final uid = ref.read(authRepositoryProvider).currentUser?.uid;
  if (uid == null) return null;
  final doc = await ref.read(userRepositoryProvider).getUserDoc(uid);
  return doc?['vendorId'] as String?;
});

final _vendorProvider = StreamProvider.autoDispose.family<MealVendor?, String>((
  ref,
  vid,
) {
  return ref.watch(mealVendorRepositoryProvider).watchVendor(vid);
});

/// Every order for THIS kitchen.
///
/// The `where` is not a filter for convenience — it is what makes the query
/// legal. Firestore evaluates the rules against every document a query would
/// return, so an unconstrained read of `mealOrders` is refused outright
/// rather than quietly trimmed.
final _vendorOrdersProvider = StreamProvider.autoDispose
    .family<List<MealOrder>, String>((ref, vid) {
      return ref.watch(mealVendorRepositoryProvider).watchVendorOrders(vid);
    });

/// What the pass and the list both read from one sort of the orders.
typedef _BoardCounts = ({
  List<MealOrder> list,
  int fresh,
  int cooking,
  int doneToday,
});

/// Which slice of the orders the list shows. Null means every order still
/// in progress (new + active).
enum _Filter { fresh, cooking, done }

/// Dishes this kitchen has switched on — the empty state's question is
/// "can anyone order from you at all?".
final _activeDishCountProvider = StreamProvider.autoDispose.family<int, String>(
  (ref, vid) {
    return ref.watch(mealVendorRepositoryProvider).watchActiveProductCount(vid);
  },
);
