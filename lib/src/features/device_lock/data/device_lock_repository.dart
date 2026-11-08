import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The one-device lock's data: the server functions that decide, and the
/// user fields and deviceEvents the screens show.
///
/// DeviceLockService's static helpers have no WidgetRef; they and the
/// screens use [instance] (replaceable in tests), the providers use
/// [deviceLockRepositoryProvider].
class DeviceLockRepository {
  DeviceLockRepository({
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

  static DeviceLockRepository? _instance;

  static DeviceLockRepository get instance =>
      _instance ??= DeviceLockRepository();
  static set instance(DeviceLockRepository repo) => _instance = repo;

  /// The signed-in user's uid, or null.
  String? get currentUid => _auth.currentUser?.uid;

  /// Calls the device-lock function [name] with [data]; returns its result.
  Future<Object?> call(String name, Map<String, dynamic> data) async =>
      (await _functions.httpsCallable(name).call<dynamic>(data)).data;

  /// users/{uid}'s fields, live (empty when missing).
  Stream<Map<String, dynamic>> watchUser(String uid) => _db
      .collection('users')
      .doc(uid)
      .snapshots()
      .map((s) => s.data() ?? const <String, dynamic>{});

  /// Users waiting for a device change, in [gymId] or everywhere when null,
  /// each with its id under 'uid'.
  Stream<List<Map<String, dynamic>>> watchRequests(String? gymId) {
    Query<Map<String, dynamic>> q =
        _db.collection('users').where('deviceChangeRequested', isEqualTo: true);
    if (gymId != null) q = q.where('gymId', isEqualTo: gymId);
    return q.snapshots().map((s) => [
          for (final d in s.docs) {'uid': d.id, ...d.data()},
        ]);
  }

  /// [uid]'s last [limit] device events, newest first.
  Stream<List<Map<String, dynamic>>> watchEvents(String uid, {int limit = 50}) =>
      _db
          .collection('users')
          .doc(uid)
          .collection('deviceEvents')
          .orderBy('at', descending: true)
          .limit(limit)
          .snapshots()
          .map((s) => [for (final d in s.docs) d.data()]);
}

final deviceLockRepositoryProvider =
    Provider<DeviceLockRepository>((ref) => DeviceLockRepository.instance);
