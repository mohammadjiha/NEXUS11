import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../user/data/user_repository.dart' show firestoreProvider;

final trainingRepositoryProvider = Provider<TrainingRepository>(
  (ref) => TrainingRepository(ref.watch(firestoreProvider)),
);

/// A raw Firestore document's fields.
typedef TrainingDoc = Map<String, dynamic>;

/// A raw Firestore document: its id and its fields.
typedef TrainingRecord = ({String id, TrainingDoc data});

/// A player's training records under users/{uid}: the appData documents the
/// plan is built from, logged sessions, lifting records and body metrics.
///
/// Returns plain maps; the providers turn them into models, so this layer
/// never depends on them. Used both for the signed-in player and by a coach
/// reading one of their players.
class TrainingRepository {
  TrainingRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<TrainingDoc> _user(String uid) =>
      _db.collection('users').doc(uid);

  DocumentReference<TrainingDoc> _appData(String uid, String doc) =>
      _user(uid).collection('appData').doc(doc);

  DocumentReference<TrainingDoc> _records(String uid) =>
      _user(uid).collection('exerciseHistory').doc('personal_records');

  CollectionReference<TrainingDoc> _history(String uid) =>
      _user(uid).collection('workoutHistory');

  // ── appData ────────────────────────────────────────────────────────────────

  /// users/{uid}/appData/{doc}, live: null when it does not exist.
  Stream<TrainingDoc?> watchAppData(String uid, String doc) =>
      _appData(uid, doc).snapshots().map((d) => d.data());

  /// users/{uid}/appData/{doc}, read once: null when it does not exist.
  Future<TrainingDoc?> getAppData(String uid, String doc) async =>
      (await _appData(uid, doc).get()).data();

  /// Merges [data] into users/{uid}/appData/{doc}.
  Future<void> mergeAppData(String uid, String doc, TrainingDoc data) =>
      _appData(uid, doc).set(data, SetOptions(merge: true));

  /// Replaces users/{uid}/appData/{doc} with [data].
  Future<void> setAppData(String uid, String doc, TrainingDoc data) =>
      _appData(uid, doc).set(data);

  /// Updates fields (dotted paths allowed) of users/{uid}/appData/{doc},
  /// which must exist.
  Future<void> updateAppData(String uid, String doc, TrainingDoc fields) =>
      _appData(uid, doc).update(fields);

  /// Deletes users/{uid}/appData/{doc}.
  Future<void> deleteAppData(String uid, String doc) =>
      _appData(uid, doc).delete();

  /// Saves one edited routine into the modified_routines overlay.
  Future<void> saveModifiedRoutine(String uid, TrainingDoc routine) =>
      mergeAppData(uid, 'modified_routines', {
        'routines': {routine['id']: routine},
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// Drops the saved edits of generated plan routines (ids gen_* and ql_*),
  /// which a rebuilt plan reuses.
  Future<void> clearGeneratedModifications(String uid) async {
    final decoded = (await getAppData(uid, 'modified_routines'))?['routines'];
    if (decoded is! Map) return;
    final updates = <String, dynamic>{
      for (final id in decoded.keys.map((k) => '$k'))
        if (id.startsWith('gen_') || id.startsWith('ql_'))
          'routines.$id': FieldValue.delete(),
    };
    if (updates.isNotEmpty) {
      await updateAppData(uid, 'modified_routines', updates);
    }
  }

  // ── Workout history ────────────────────────────────────────────────────────

  /// Logged sessions, newest first (by timestampIso), at most [limit].
  Stream<List<TrainingDoc>> watchWorkoutHistory(String uid, {int? limit}) {
    Query<TrainingDoc> q = _history(uid).orderBy('timestampIso', descending: true);
    if (limit != null) q = q.limit(limit);
    return q.snapshots().map((s) => [for (final d in s.docs) d.data()]);
  }

  /// Logged sessions, read once, with their ids under 'id'. Newest first by
  /// timestampIso, at most [limit].
  Future<List<TrainingDoc>> getWorkoutHistory(String uid, {int? limit}) async {
    Query<TrainingDoc> q = _history(uid).orderBy('timestampIso', descending: true);
    if (limit != null) q = q.limit(limit);
    final s = await q.get();
    return [for (final d in s.docs) {...d.data(), 'id': d.id}];
  }

  /// Saves a session and bumps lastWorkoutLogAt in the same batch, which is
  /// what firestore.rules rate-limits on. Returns the session's id.
  Future<String> addWorkoutSession(
    String uid,
    TrainingDoc session, {
    String? id,
  }) async {
    final sessionRef = _history(uid).doc(id);
    final batch = _db.batch()
      ..set(sessionRef, {
        ...session,
        'userId': uid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        // A given id is the session's own: saved again, it is merged into
        // the same document, so feedback written since is kept.
      }, SetOptions(merge: id != null))
      ..set(_user(uid), {'lastWorkoutLogAt': FieldValue.serverTimestamp()},
          SetOptions(merge: true));
    await batch.commit();
    return sessionRef.id;
  }

  /// Logged sessions whose timestampIso is in [[fromIso], [beforeIso]), read
  /// once.
  Future<List<TrainingDoc>> getWorkoutHistoryBetween(
    String uid,
    String fromIso,
    String beforeIso,
  ) async {
    final s = await _history(uid)
        .where('timestampIso', isGreaterThanOrEqualTo: fromIso)
        .where('timestampIso', isLessThan: beforeIso)
        .get();
    return [for (final d in s.docs) d.data()];
  }

  /// Merges [fields] into session [sessionId].
  Future<void> updateWorkoutSession(
          String uid, String sessionId, TrainingDoc fields) =>
      _history(uid).doc(sessionId).update(fields);

  /// How many sessions the player has ever logged (one aggregation read).
  Future<int?> countWorkouts(String uid) async =>
      (await _history(uid).count().get()).count;

  // ── Lifting records ────────────────────────────────────────────────────────

  static Map<String, TrainingDoc> _recordsOf(TrainingDoc? data) {
    final records = data?['records'];
    if (records is! Map) return const {};
    return {
      for (final e in records.entries)
        if (e.value is Map) '${e.key}': Map<String, dynamic>.from(e.value as Map),
    };
  }

  /// Exercise name → its record fields, live.
  Stream<Map<String, TrainingDoc>> watchPersonalRecords(String uid) =>
      _records(uid).snapshots().map((d) => _recordsOf(d.data()));

  /// Exercise name → its record fields, read once.
  Future<Map<String, TrainingDoc>> getPersonalRecords(String uid) async =>
      _recordsOf((await _records(uid).get()).data());

  /// Writes the whole records map, bumping lastActivityLogAt in the same
  /// batch for the rules' rate limit.
  Future<void> savePersonalRecords(
      String uid, Map<String, TrainingDoc> records) async {
    final batch = _db.batch()
      ..set(
        _records(uid),
        {
          'userId': uid,
          'records': records,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      )
      ..set(_user(uid), {'lastActivityLogAt': FieldValue.serverTimestamp()},
          SetOptions(merge: true));
    await batch.commit();
  }

  // ── Other records under the user, and the user document ─────────────────

  static List<TrainingRecord> _recordsList(QuerySnapshot<TrainingDoc> s) =>
      [for (final d in s.docs) (id: d.id, data: d.data())];

  /// users/{uid}/{collection}, optionally ordered and limited, live.
  Stream<List<TrainingRecord>> watchUserRecords(
    String uid,
    String collection, {
    String? orderBy,
    bool descending = true,
    int? limit,
  }) {
    Query<TrainingDoc> q = _user(uid).collection(collection);
    if (orderBy != null) q = q.orderBy(orderBy, descending: descending);
    if (limit != null) q = q.limit(limit);
    return q.snapshots().map(_recordsList);
  }

  /// users/{uid}/{collection}, read once, at most [limit].
  Future<List<TrainingRecord>> getUserRecords(
    String uid,
    String collection, {
    int? limit,
  }) async {
    Query<TrainingDoc> q = _user(uid).collection(collection);
    if (limit != null) q = q.limit(limit);
    return _recordsList(await q.get());
  }

  /// users/{uid}/{collection}/{id}, read once: null when missing.
  Future<TrainingDoc?> getUserRecord(
          String uid, String collection, String id) async =>
      (await _user(uid).collection(collection).doc(id).get()).data();

  /// users/{uid}/{collection}/{id}, live: null when missing.
  Stream<TrainingDoc?> watchUserRecord(String uid, String collection, String id) =>
      _user(uid).collection(collection).doc(id).snapshots().map((d) => d.data());

  /// Writes users/{uid}/{collection}/{id}; merges when [merge].
  Future<void> setUserRecord(
    String uid,
    String collection,
    String id,
    TrainingDoc data, {
    bool merge = false,
  }) =>
      _user(uid)
          .collection(collection)
          .doc(id)
          .set(data, SetOptions(merge: merge));

  /// users/{uid} itself, live: null when missing.
  Stream<TrainingDoc?> watchUserDoc(String uid) =>
      _user(uid).snapshots().map((d) => d.data());

  /// Updates fields of users/{uid}.
  Future<void> updateUserDoc(String uid, TrainingDoc fields) =>
      _user(uid).update(fields);

  // ── Gym training data ──────────────────────────────────────────────────────

  CollectionReference<TrainingDoc> _gymCol(String gymId, String collection) =>
      _db.collection('gyms').doc(gymId).collection(collection);

  /// gyms/{gymId}/{collection}, optionally ordered and limited, live.
  Stream<List<TrainingRecord>> watchGymRecords(
    String gymId,
    String collection, {
    String? orderBy,
    bool descending = true,
    int? limit,
  }) {
    Query<TrainingDoc> q = _gymCol(gymId, collection);
    if (orderBy != null) q = q.orderBy(orderBy, descending: descending);
    if (limit != null) q = q.limit(limit);
    return q.snapshots().map(_recordsList);
  }

  /// gyms/{gymId}/{collection}/{id}, live: null when missing.
  Stream<TrainingDoc?> watchGymRecord(String gymId, String collection, String id) =>
      _gymCol(gymId, collection).doc(id).snapshots().map((d) => d.data());

  /// Writes gyms/{gymId}/{collection}/{id}; merges when [merge].
  Future<void> setGymRecord(
    String gymId,
    String collection,
    String id,
    TrainingDoc data, {
    bool merge = false,
  }) =>
      _gymCol(gymId, collection).doc(id).set(data, SetOptions(merge: merge));

  /// Deletes gyms/{gymId}/{collection}/{id}.
  Future<void> deleteGymRecord(String gymId, String collection, String id) =>
      _gymCol(gymId, collection).doc(id).delete();

  // ── Exercise notes (exerciseMeta) ──────────────────────────────────────────

  CollectionReference<TrainingDoc> get _meta => _db.collection('exerciseMeta');

  /// Every exerciseMeta entry, or only the reviewed ones, live.
  Stream<List<TrainingDoc>> watchExerciseMeta({bool reviewedOnly = false}) {
    Query<TrainingDoc> q = _meta;
    if (reviewedOnly) q = q.where('status', isEqualTo: 'reviewed');
    return q.snapshots().map((s) => [for (final d in s.docs) d.data()]);
  }

  /// Writes exerciseMeta/{id}; merges when [merge].
  Future<void> setExerciseMeta(String id, TrainingDoc data, {bool merge = false}) =>
      _meta.doc(id).set(data, SetOptions(merge: merge));

  /// Writes every entry of [byId] as a new exerciseMeta document, 400 per
  /// batch.
  Future<void> addExerciseMeta(Map<String, TrainingDoc> byId) async {
    var batch = _db.batch();
    var inBatch = 0;
    for (final e in byId.entries) {
      batch.set(_meta.doc(e.key), e.value);
      if (++inBatch == 400) {
        await batch.commit();
        batch = _db.batch();
        inBatch = 0;
      }
    }
    if (inBatch > 0) await batch.commit();
  }

  // ── Metrics and nutrition ──────────────────────────────────────────────────

  /// users/{uid}/metrics/{doc}, live: null when missing.
  Stream<TrainingDoc?> watchMetrics(String uid, String doc) =>
      _user(uid).collection('metrics').doc(doc).snapshots().map((d) => d.data());

  /// Merges [data] into users/{uid}/daily_nutrition/{date}, bumping
  /// lastActivityLogAt in the same batch for the rules' rate limit.
  Future<void> saveDailyNutrition(
      String uid, String date, TrainingDoc data) async {
    final batch = _db.batch()
      ..set(_user(uid).collection('daily_nutrition').doc(date), data,
          SetOptions(merge: true))
      ..set(_user(uid), {'lastActivityLogAt': FieldValue.serverTimestamp()},
          SetOptions(merge: true));
    await batch.commit();
  }

  /// users/{uid}/daily_nutrition/{date}, live: null when missing.
  Stream<TrainingDoc?> watchDailyNutrition(String uid, String date) => _user(uid)
      .collection('daily_nutrition')
      .doc(date)
      .snapshots()
      .map((d) => d.data());
}
