import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../user/data/user_repository.dart' show firestoreProvider;
import '../domain/models/meal_vendor_models.dart';

final mealVendorRepositoryProvider = Provider<MealVendorRepository>(
  (ref) => MealVendorRepository(ref.watch(firestoreProvider)),
);

/// One raw document: its id and its fields.
typedef VendorDoc = ({String id, Map<String, dynamic> data});

/// Kitchens, their dishes, offers, costs and settlements, and the meal
/// orders players place with them.
class MealVendorRepository {
  MealVendorRepository(this._db, {FirebaseFunctions? functions})
      : _functionsOverride = functions;

  final FirebaseFirestore _db;
  final FirebaseFunctions? _functionsOverride;

  // Looked up on first use, so tests that never call a function don't need
  // Firebase initialised.
  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  CollectionReference<Map<String, dynamic>> get _vendors =>
      _db.collection('vendors');
  CollectionReference<Map<String, dynamic>> get _products =>
      _db.collection('vendorProducts');
  CollectionReference<Map<String, dynamic>> get _offers =>
      _db.collection('vendorOffers');
  CollectionReference<Map<String, dynamic>> get _orders =>
      _db.collection('mealOrders');

  static MealVendor? _vendorOrNull(DocumentSnapshot<Map<String, dynamic>> d) =>
      d.exists ? MealVendor.fromMap(d.id, d.data()!) : null;

  // ── Kitchens ──────────────────────────────────────────────────────────────

  /// Whether [code] is a kitchen sign-up code.
  Future<bool> vendorCodeExists(String code) async {
    final doc = await _db
        .collection('vendorCodes')
        .doc(code)
        .get()
        .timeout(const Duration(seconds: 8));
    return doc.exists;
  }

  /// Every kitchen, live, whatever its state.
  Stream<List<MealVendor>> watchAllVendors() => _vendors.snapshots().map(
        (q) => q.docs.map((d) => MealVendor.fromMap(d.id, d.data())).toList(),
      );

  /// Every kitchen's raw fields, live, with whether the answer came from
  /// the device's cache (an empty cache looks like an empty collection).
  Stream<({List<Map<String, dynamic>> docs, bool fromCache, bool pendingWrites})>
      watchVendorDocs() => _vendors.snapshots().map((q) => (
            docs: [for (final d in q.docs) d.data()],
            fromCache: q.metadata.isFromCache,
            pendingWrites: q.metadata.hasPendingWrites,
          ));

  /// One kitchen, live: null when there is none.
  Stream<MealVendor?> watchVendor(String vendorId) =>
      _vendors.doc(vendorId).snapshots().map(_vendorOrNull);

  /// One kitchen, read once: null when there is none.
  Future<MealVendor?> getVendor(String vendorId) async =>
      _vendorOrNull(await _vendors.doc(vendorId).get());

  /// Writes [fields] onto kitchen [vendorId].
  Future<void> updateVendor(String vendorId, Map<String, dynamic> fields) =>
      _vendors.doc(vendorId).update(fields);

  /// Deletes kitchen [vendorId] and its account through the deleteMealVendor
  /// function; [confirmName] is the name the owner typed to confirm.
  Future<void> deleteVendor(String vendorId, String confirmName) => _functions
      .httpsCallable('deleteMealVendor')
      .call<dynamic>({'vendorId': vendorId, 'confirmName': confirmName});

  /// Who [phone] belongs to before a kitchen sign-in code is sent: 'vendor'
  /// when it is a kitchen's, something else when it is not.
  Future<String> checkVendorLoginPhone(String phone) async {
    final r = await _functions
        .httpsCallable('checkVendorLoginPhone')
        .call<dynamic>({'phone': phone});
    return '${(r.data as Map?)?['status'] ?? 'vendor'}';
  }

  /// Reads a menu (pasted [text], or a photo or PDF as [fileBase64] of type
  /// [mimeType]) into draft dishes, through the extractMenuDraft function.
  Future<List<Object?>> extractMenuDraft({
    String? text,
    String? fileBase64,
    String? mimeType,
  }) async {
    final res = await _functions
        .httpsCallable(
          'extractMenuDraft',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 120)),
        )
        .call<dynamic>({
      'text': ?text,
      'fileBase64': ?fileBase64,
      'mimeType': ?mimeType,
    });
    return ((res.data as Map?)?['items'] as List?) ?? const [];
  }

  // ── Dishes ────────────────────────────────────────────────────────────────

  /// Every dish on sale across all kitchens.
  Future<List<VendorProduct>> getActiveProducts() async {
    final q = await _products.where('isActive', isEqualTo: true).get();
    return q.docs.map((d) => VendorProduct.fromMap(d.id, d.data())).toList();
  }

  /// Whether any kitchen has a dish on sale.
  Future<bool> hasActiveProduct() async {
    final q = await _products.where('isActive', isEqualTo: true).limit(1).get();
    return q.docs.isNotEmpty;
  }

  /// One dish: null when there is none.
  Future<VendorProduct?> getProduct(String productId) async {
    final d = await _products.doc(productId).get();
    return d.exists ? VendorProduct.fromMap(d.id, d.data()!) : null;
  }

  /// Kitchen [vendorId]'s dishes, live; only those on sale when [activeOnly].
  Stream<List<VendorProduct>> watchVendorProducts(String vendorId,
      {bool activeOnly = false}) {
    Query<Map<String, dynamic>> q = _products.where('vendorId', isEqualTo: vendorId);
    if (activeOnly) q = q.where('isActive', isEqualTo: true);
    return q.snapshots().map(
          (s) => s.docs.map((d) => VendorProduct.fromMap(d.id, d.data())).toList(),
        );
  }

  /// How many dishes kitchen [vendorId] has on sale, live.
  Stream<int> watchActiveProductCount(String vendorId) => _products
      .where('vendorId', isEqualTo: vendorId)
      .where('isActive', isEqualTo: true)
      .snapshots()
      .map((q) => q.size);

  /// Adds a dish and returns its id.
  Future<String> addProduct(Map<String, dynamic> data) async =>
      (await _products.add(data)).id;

  /// Writes [fields] onto dish [productId].
  Future<void> updateProduct(String productId, Map<String, dynamic> fields) =>
      _products.doc(productId).update(fields);

  /// Deletes dish [productId].
  Future<void> deleteProduct(String productId) =>
      _products.doc(productId).delete();

  /// Adds every dish in [products], in batches Firestore accepts.
  Future<void> addProducts(List<VendorProduct> products) async {
    for (var i = 0; i < products.length; i += 400) {
      final batch = _db.batch();
      for (final p in products.skip(i).take(400)) {
        batch.set(_products.doc(), p.toMap());
      }
      await batch.commit();
    }
  }

  /// Records a change to dish [productId]'s recipe in its history.
  Future<void> logProductChange(String productId, Map<String, dynamic> entry) =>
      _products.doc(productId).collection('history').add({
        ...entry,
        'at': FieldValue.serverTimestamp(),
      });

  // ── Costs, offers and settlements ─────────────────────────────────────────

  /// Kitchen [vendorId]'s cost entries, live, by dish id.
  Stream<List<VendorDoc>> watchCosts(String vendorId) => _vendors
      .doc(vendorId)
      .collection('costs')
      .snapshots()
      .map((q) => [for (final d in q.docs) (id: d.id, data: d.data())]);

  /// Saves what dish [productId] costs kitchen [vendorId] to make.
  Future<void> setCost(
          String vendorId, String productId, Map<String, dynamic> cost) =>
      _vendors.doc(vendorId).collection('costs').doc(productId).set({
        ...cost,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// Every live limited offer, across kitchens.
  Stream<List<VendorOffer>> watchActiveOffers() => _offers
      .where('active', isEqualTo: true)
      .snapshots()
      .map((q) => q.docs.map((d) => VendorOffer.fromMap(d.id, d.data())).toList());

  /// Kitchen [vendorId]'s offers, live.
  Stream<List<VendorOffer>> watchVendorOffers(String vendorId) => _offers
      .where('vendorId', isEqualTo: vendorId)
      .snapshots()
      .map((q) => q.docs.map((d) => VendorOffer.fromMap(d.id, d.data())).toList());

  /// Adds an offer.
  Future<void> addOffer(Map<String, dynamic> data) => _offers.add({
        ...data,
        'createdAt': FieldValue.serverTimestamp(),
      });

  /// Ends offer [offerId] early.
  Future<void> endOffer(String offerId) => _offers.doc(offerId).update({
        'active': false,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// Records a settlement paid to a kitchen (super admin).
  Future<void> addSettlement(Map<String, dynamic> data) =>
      _db.collection('vendorSettlements').add({
        ...data,
        'createdAt': FieldValue.serverTimestamp(),
      });

  /// Creates a kitchen and its sign-in on the server (super admin).
  /// Returns what createMealVendor answers.
  Future<Map<String, dynamic>> createVendor(Map<String, dynamic> data) async {
    final res = await _functions.httpsCallable('createMealVendor').call<dynamic>(data);
    final d = res.data;
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  /// Links the phone number kitchen [vendorId] signs in with (super admin).
  Future<void> setVendorLoginPhone(String vendorId, String phone) => _functions
      .httpsCallable('setVendorLoginPhone')
      .call<dynamic>({'vendorId': vendorId, 'phone': phone});

  /// Kitchens whose status is one of [statuses], live.
  Stream<List<MealVendor>> watchVendorsByStatus(List<String> statuses) =>
      _vendors.where('status', whereIn: statuses).snapshots().map(
            (q) => q.docs.map((d) => MealVendor.fromMap(d.id, d.data())).toList(),
          );

  /// Kitchen [vendorId]'s settlements with NEXUS, live.
  Stream<List<VendorDoc>> watchSettlements(String vendorId) => _db
      .collection('vendorSettlements')
      .where('vendorId', isEqualTo: vendorId)
      .snapshots()
      .map((q) => [for (final d in q.docs) (id: d.id, data: d.data())]);

  // ── Orders ────────────────────────────────────────────────────────────────

  static List<MealOrder> _ordersOf(QuerySnapshot<Map<String, dynamic>> q) =>
      q.docs.map((d) => MealOrder.fromMap(d.id, d.data())).toList();

  /// Places [order].
  Future<void> placeOrder(MealOrder order) => _orders.add(order.toMap());

  /// Writes [fields] onto order [orderId], exactly as given: the security
  /// rules allow each party only certain keys.
  Future<void> updateOrder(String orderId, Map<String, dynamic> fields) =>
      _orders.doc(orderId).update(fields);

  /// Moves every order in [orderIds] to [status], together.
  Future<void> setOrdersStatus(List<String> orderIds, String status) async {
    final batch = _db.batch();
    for (final id in orderIds) {
      batch.update(_orders.doc(id), {
        'status': status,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  /// Every disputed order across kitchens (up to 100), live.
  Stream<List<MealOrder>> watchDisputedOrders() => _orders
      .where('receipt', isEqualTo: 'disputed')
      .limit(100)
      .snapshots()
      .map(_ordersOf);

  /// Player [uid]'s latest 50 orders, newest first, live.
  Stream<List<MealOrder>> watchPlayerOrders(String uid) => _orders
      .where('uid', isEqualTo: uid)
      .orderBy('createdAt', descending: true)
      .limit(50)
      .snapshots()
      .map(_ordersOf);

  /// Kitchen [vendorId]'s latest [limit] orders, newest first, live.
  Stream<List<MealOrder>> watchVendorOrders(String vendorId, {int limit = 200}) =>
      _orders
          .where('vendorId', isEqualTo: vendorId)
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots()
          .map(_ordersOf);

  // ── Players ───────────────────────────────────────────────────────────────

  /// Player [uid]'s favourite dishes, live.
  Stream<Set<String>> watchFavoriteMeals(String uid) => _db
      .collection('users')
      .doc(uid)
      .snapshots()
      .map((d) => ((d.data()?['favoriteMeals'] as List?) ?? const [])
          .map((e) => '$e')
          .toSet());

  /// Adds dish [productId] to player [uid]'s favourites, or takes it off.
  Future<void> setMealFavorite(String uid, String productId, bool on) =>
      _db.collection('users').doc(uid).update({
        'favoriteMeals': on
            ? FieldValue.arrayUnion([productId])
            : FieldValue.arrayRemove([productId]),
      });
}
