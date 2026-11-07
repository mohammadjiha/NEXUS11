part of '../meal_market_screen.dart';

/// A listing plus the bits of its kitchen the player needs to judge it.
/// A listing paired with the kitchen selling it.
///
/// WHY THE WHOLE VENDOR AND NOT TWO FIELDS OF IT
/// ─────────────────────────────────────────────
/// This used to copy out `name` and `commissionPercent` and drop the rest,
/// which meant the detail screen could not show a logo, a delivery area or a
/// minimum order without fetching the kitchen a second time — for a document
/// the provider below had already built and thrown away.
///
/// The two old fields stay as getters so every call site reads the same.
class _MarketRow {
  const _MarketRow({required this.product, required this.vendor});

  final VendorProduct product;
  final MealVendor vendor;

  String get vendorName => vendor.name;
  double get commissionPercent => vendor.commissionPercent;
}

final _meProvider = StreamProvider.autoDispose<UserModel?>((ref) {
  final uid = ref.read(authRepositoryProvider).currentUser?.uid;
  if (uid == null) return Stream.value(null);
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .snapshots()
      .map(
        (d) => d.exists ? UserModel.fromMap({...d.data()!, 'uid': d.id}) : null,
      );
});

/// The player's daily calorie target, from the coach's plan.
///
/// Zero when there is no plan, and the screen then drops the ranking entirely
/// rather than sorting against a made-up number — a menu ordered by a target
/// nobody set is worse than one in no order at all, because it looks
/// deliberate.
final mealCalorieTargetProvider = StreamProvider.autoDispose<int>((ref) {
  final uid = ref.read(authRepositoryProvider).currentUser?.uid;
  if (uid == null) return Stream.value(0);
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      // users/{uid}/coachNutritionPlan/current — verified against
      // coach_nutrition_repository, not assumed. The first draft guessed
      // appData/coach_nutrition_plan, which exists nowhere: it would have
      // returned 0 forever and silently disabled the ranking, with the screen
      // looking entirely healthy.
      .collection('coachNutritionPlan')
      .doc('current')
      .snapshots()
      .map((d) => (d.data()?['totalCalories'] as num?)?.toInt() ?? 0);
});

/// Every active listing from every active kitchen.
///
/// Two reads, not one per product: vendors are few, and joining in the client
/// avoids denormalising the kitchen's name onto every listing — which would
/// go stale the day a kitchen is renamed.
/// A kitchen plus the two numbers that decide whether it is worth opening.
class _KitchenRow {
  const _KitchenRow({
    required this.vendor,
    required this.itemCount,
    required this.cheapest,
  });

  final MealVendor vendor;
  final int itemCount;
  final double cheapest;
}

/// Every kitchen that is switched on AND has something to sell.
///
/// WHY A KITCHEN WITH AN EMPTY MENU IS HIDDEN
/// ──────────────────────────────────────────
/// It would otherwise sit in the list looking open, take a tap, and show
/// "nothing listed yet". That is a dead end dressed as a choice — and the
/// first one a player meets, since a kitchen's first day is exactly when its
/// menu is empty.
///
/// Sorted by how much they have, most first. Not by name, which would freeze
/// the order alphabetically forever, and not by newest, which would reward
/// signing up rather than cooking.
final _kitchensProvider = StreamProvider.autoDispose<List<_KitchenRow>>((ref) {
  final db = FirebaseFirestore.instance;
  return db.collection('vendors').snapshots().asyncMap((vs) async {
    // isLive, not just isActive: a kitchen still in its activation journey
    // (pending_setup / pending_review) stays out of the market.
    final vendors = {
      for (final v in vs.docs.map((d) => MealVendor.fromMap(d.id, d.data())))
        if (v.isLive) v.id: v,
    };
    if (vendors.isEmpty) return <_KitchenRow>[];

    final ps = await db
        .collection('vendorProducts')
        .where('isActive', isEqualTo: true)
        .get();

    final counts = <String, int>{};
    final cheapest = <String, double>{};
    for (final d in ps.docs) {
      final p = VendorProduct.fromMap(d.id, d.data());
      // A listing whose kitchen is paused must not count towards a kitchen
      // that is open — nor resurrect the paused one into the list.
      if (!vendors.containsKey(p.vendorId)) continue;
      counts[p.vendorId] = (counts[p.vendorId] ?? 0) + 1;
      final c = cheapest[p.vendorId];
      if (c == null || p.price < c) cheapest[p.vendorId] = p.price;
    }

    final rows = vendors.values
        .where((v) => (counts[v.id] ?? 0) > 0)
        .map(
          (v) => _KitchenRow(
            vendor: v,
            itemCount: counts[v.id] ?? 0,
            cheapest: cheapest[v.id] ?? 0,
          ),
        )
        .toList();
    rows.sort((a, b) => b.itemCount.compareTo(a.itemCount));
    return rows;
  });
});

final _marketProvider = StreamProvider.autoDispose<List<_MarketRow>>((ref) {
  final db = FirebaseFirestore.instance;
  return db.collection('vendors').snapshots().asyncMap((vs) async {
    // isLive, not just isActive: a kitchen still in its activation journey
    // (pending_setup / pending_review) stays out of the market.
    final vendors = {
      for (final v in vs.docs.map((d) => MealVendor.fromMap(d.id, d.data())))
        if (v.isLive) v.id: v,
    };
    if (vendors.isEmpty) return <_MarketRow>[];

    final ps = await db
        .collection('vendorProducts')
        .where('isActive', isEqualTo: true)
        .get();

    return ps.docs
        .map((d) => VendorProduct.fromMap(d.id, d.data()))
        // A listing whose kitchen was switched off must vanish with it,
        // otherwise pausing a vendor leaves its menu orderable.
        .where((p) => vendors.containsKey(p.vendorId))
        .map((p) => _MarketRow(product: p, vendor: vendors[p.vendorId]!))
        .toList();
  });
});


// ── Closing offers ────────────────────────────────────────────────────────────

/// Live limited offers from live kitchens: price, portions left, the time it
/// ends, and whether delivery or pickup applies. Filtered on the device by
/// time; the server refuses anything that slipped past it.
final _liveOffersProvider = StreamProvider.autoDispose<List<(VendorOffer, MealVendor)>>((ref) {
  final db = FirebaseFirestore.instance;
  return db
      .collection('vendorOffers')
      .where('active', isEqualTo: true)
      .snapshots()
      .asyncMap((q) async {
        final now = DateTime.now();
        final offers = q.docs
            .map((d) => VendorOffer.fromMap(d.id, d.data()))
            .where((o) => o.liveAt(now))
            .toList();
        if (offers.isEmpty) return <(VendorOffer, MealVendor)>[];
        final ids = offers.map((o) => o.vendorId).toSet();
        // One read per vendor, but all in flight at once — awaiting them in
        // a loop made the banner wait for N round trips back to back.
        final snaps = await Future.wait(
            [for (final id in ids) db.collection('vendors').doc(id).get()]);
        final vendors = <String, MealVendor>{
          for (final v in snaps)
            if (v.exists) v.id: MealVendor.fromMap(v.id, v.data()!),
        };
        return [
          for (final o in offers)
            if (vendors[o.vendorId]?.isLive ?? false) (o, vendors[o.vendorId]!),
        ]..sort((a, b) => a.$1.endsAt!.compareTo(b.$1.endsAt!));
      });
});
