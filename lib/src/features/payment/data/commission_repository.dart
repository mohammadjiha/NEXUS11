import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:nexus/src/core/utils/report_error.dart';

/// The commission's data: the payment functions, the invoices, and a gym's
/// commissionEnabled switch.
///
/// CommissionService and the invoice screens have no WidgetRef; they use
/// [instance], replaceable in tests.
class CommissionRepository {
  CommissionRepository({
    FirebaseFirestore? db,
    FirebaseFunctions? functions,
    FirebaseAuth? auth,
  })  : _dbOverride = db,
        _functionsOverride = functions,
        _authOverride = auth;

  final FirebaseFirestore? _dbOverride;
  final FirebaseFunctions? _functionsOverride;
  final FirebaseAuth? _authOverride;

  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;
  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instance;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  static CommissionRepository? _instance;

  static CommissionRepository get instance =>
      _instance ??= CommissionRepository();
  static set instance(CommissionRepository repo) => _instance = repo;

  /// The signed-in user's uid, or '' when signed out.
  String get currentUid => _auth.currentUser?.uid ?? '';

  /// Calls the payment function [name] with [data]; returns its result.
  Future<Object?> call(String name, Map<String, dynamic> data) async =>
      (await _functions.httpsCallable(name).call<dynamic>(data)).data;

  static List<({String id, Map<String, dynamic> data})> _records(
          QuerySnapshot<Map<String, dynamic>> s) =>
      [for (final d in s.docs) (id: d.id, data: d.data())];

  /// users/{uid}/commissionInvoices, newest first, live.
  Stream<List<({String id, Map<String, dynamic> data})>> watchUserInvoices(
          String uid) =>
      _db
          .collection('users')
          .doc(uid)
          .collection('commissionInvoices')
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map(_records);

  /// Every commission invoice, newest first, live (the super admin's view).
  Stream<List<({String id, Map<String, dynamic> data})>> watchAllInvoices() =>
      _db
          .collection('commissionInvoices')
          .orderBy('createdAt', descending: true)
          .snapshots()
          .map(_records);

  /// Whether [gymId] pays commission. An absent field, a missing gym or a
  /// failed read all count as on: the check never blocks an operation.
  Future<bool> isCommissionEnabled(String gymId) async {
    if (gymId.isEmpty) return true;
    try {
      final data = (await _db.collection('gyms').doc(gymId).get()).data();
      return data?['commissionEnabled'] != false;
    } catch (caught) {
      logIgnoredError(caught, 'payment.commission_repository');
      return true;
    }
  }
}
