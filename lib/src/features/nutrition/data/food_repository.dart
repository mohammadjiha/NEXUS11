import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../domain/food_categories.dart';
import '../domain/models/food_model.dart';

final foodRepositoryProvider = Provider<FoodRepository>((ref) {
  return FoodRepository(FirebaseFirestore.instance);
});

class FoodRepository {
  final FirebaseFirestore _firestore;

  FoodRepository(this._firestore);

  CollectionReference<Map<String, dynamic>> get _foods =>
      _firestore.collection('foods');

  /// The signed-in user's private scanned-products library (barcode scans).
  CollectionReference<Map<String, dynamic>>? get _myScanned {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return null;
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('scannedFoods');
  }

  /// Loads the user's own scanned foods that match [token] (or all of them
  /// when [token] is null), so their scans surface in their own search. Best
  /// effort — returns empty on any error.
  Future<List<FoodModel>> _myScannedMatching(String? token) async {
    final col = _myScanned;
    if (col == null) return const [];
    try {
      Query<Map<String, dynamic>> q = col;
      if (token != null && token.isNotEmpty) {
        // Match either the English or Arabic prefix arrays.
        final isAr = isArabicQuery(token);
        q = col.where(
            isAr ? 'namePrefixesAr' : 'namePrefixes',
            arrayContains: token);
      }
      final snap = await q.limit(15).get();
      return snap.docs
          .map((d) => FoodModel.fromMap(d.id, d.data()))
          .toList();
    } catch (caught) {
      logIgnoredError(caught, 'nutrition.food_repository');
      return const [];
    }
  }

  Future<FoodPage> topPicks({
    int limit = 20,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    Query<Map<String, dynamic>> query = _foods
        .orderBy('gymScore', descending: true)
        .limit(limit);
    if (startAfter != null) query = query.startAfterDocument(startAfter);

    // On the first page the user's own scanned products go on top. Both
    // reads are independent, so they run together instead of one after the
    // other.
    final scannedF = startAfter == null
        ? _myScannedMatching(null)
        : Future.value(const <FoodModel>[]);
    final snapshotF = query.get();
    await Future.wait<Object?>([snapshotF, scannedF]);
    final snapshot = await snapshotF;
    final page = FoodPage.fromSnapshot(snapshot, limit: limit);

    if (startAfter == null) {
      final scanned = await scannedF;
      if (scanned.isNotEmpty) {
        return FoodPage(
          foods: [...scanned, ...page.foods],
          lastDocument: page.lastDocument,
          hasMore: page.hasMore,
        );
      }
    }
    return page;
  }

  /// Every food in a look-alike group (all rice, all chicken breasts...), so
  /// the player can switch to the exact one they ate. Best effort — returns
  /// empty on any error.
  Future<List<FoodModel>> variantsOf(String group) async {
    try {
      final snap = await _foods
          .where('variantGroup', isEqualTo: group)
          .limit(30)
          .get();
      return snap.docs
          .map((d) => FoodModel.fromMap(d.id, d.data()))
          .toList();
    } catch (caught) {
      logIgnoredError(caught, 'nutrition.food_repository');
      return const [];
    }
  }

  /// The foods behind a category or filter pick, with no search text. A
  /// category is at most a couple of hundred foods, so it comes back whole
  /// (no paging) and every other filter narrows it on the device. Without a
  /// category the server narrows on the first include-tag instead; with only
  /// allergen exclusions it falls back to the top picks.
  Future<FoodPage> browse(
    FoodFilter filter, {
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    Query<Map<String, dynamic>>? q;
    if (filter.category != null) {
      q = _foods.where('category', isEqualTo: filter.category);
    } else if (filter.includeTags.isNotEmpty) {
      q = _foods.where('filterTags', arrayContains: filter.includeTags.first);
    }
    if (q == null) {
      final page = await topPicks(startAfter: startAfter);
      return FoodPage(
        foods: filter.apply(page.foods),
        lastDocument: page.lastDocument,
        hasMore: page.hasMore,
      );
    }
    final snap = await q.limit(400).get();
    final foods = snap.docs
        .map((d) => FoodModel.fromMap(d.id, d.data()))
        .toList()
      ..sort((a, b) => b.gymScore.compareTo(a.gymScore));
    return FoodPage(
      foods: filter.apply(foods),
      lastDocument: null,
      hasMore: false,
    );
  }

  /// Returns true if [text] contains Arabic characters.
  static bool isArabicQuery(String text) =>
      RegExp(r'[\u0600-\u06FF\u0750-\u077F]').hasMatch(text);

  Future<FoodPage> search(
    String query, {
    int limit = 20,
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
  }) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) {
      return topPicks(limit: limit, startAfter: startAfter);
    }

    final useArabic = isArabicQuery(query);
    final token = normalized.split(RegExp(r'\s+')).first;
    final indexField = useArabic ? 'namePrefixesAr' : 'namePrefixes';

    Query<Map<String, dynamic>> queryRef = _foods
        .where(indexField, arrayContains: token)
        .limit(limit);
    if (startAfter != null) queryRef = queryRef.startAfterDocument(startAfter);

    // The main search and the user's own scanned products matching it (first
    // page only) are independent reads — run them together.
    final snapshotF = queryRef.get();
    final scannedF = startAfter == null
        ? _myScannedMatching(token)
        : Future.value(const <FoodModel>[]);
    await Future.wait<Object?>([snapshotF, scannedF]);
    final snapshot = await snapshotF;
    final scanned = await scannedF;
    final foods = snapshot.docs
        .map((doc) => FoodModel.fromMap(doc.id, doc.data()))
        .where((food) {
          if (useArabic) {
            final ar = (food.nameAr ?? '').toLowerCase();
            // Also match Arabic tags so category searches like
            // "تضخيم" / "تنشيف" / "دايت" return their tagged foods.
            final tagsAr = food.tags.join(' ').toLowerCase();
            return ar.contains(normalized) ||
                ar.startsWith(token) ||
                tagsAr.contains(token);
          }
          final haystack = '${food.name} ${food.tags.join(' ')}'.toLowerCase();
          return haystack.contains(normalized) ||
              food.name.toLowerCase().startsWith(token);
        })
        .toList();

    // Prepend the user's scanned matches, de-duped against the shared results.
    final ids = foods.map((f) => f.id).toSet();
    final merged = [
      ...scanned.where((f) => !ids.contains(f.id)),
      ...foods,
    ];

    return FoodPage(
      foods: merged,
      lastDocument: snapshot.docs.isEmpty ? null : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }

  /// Stores what the food scanner suggested next to what [uid] saved, as
  /// labelled data for checking the scanner. No photo is stored.
  Future<void> logScanCorrection(String uid, Map<String, dynamic> data) =>
      _firestore
          .collection('users')
          .doc(uid)
          .collection('foodScanCorrections')
          .add({'createdAt': FieldValue.serverTimestamp(), ...data});
}

class FoodPage {
  final List<FoodModel> foods;
  final DocumentSnapshot<Map<String, dynamic>>? lastDocument;
  final bool hasMore;

  const FoodPage({
    required this.foods,
    required this.lastDocument,
    required this.hasMore,
  });

  factory FoodPage.fromSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot, {
    required int limit,
  }) {
    return FoodPage(
      foods: snapshot.docs
          .map((doc) => FoodModel.fromMap(doc.id, doc.data()))
          .toList(),
      lastDocument: snapshot.docs.isEmpty ? null : snapshot.docs.last,
      hasMore: snapshot.docs.length == limit,
    );
  }
}
