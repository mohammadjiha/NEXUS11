import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../user/data/user_repository.dart' show firestoreProvider;

/// A raw Firestore document as the console shows it.
typedef SaDoc = Map<String, dynamic>;

/// A live query the console's generic list, count and document views read.
typedef SaQuery = Query<Map<String, dynamic>>;

final superAdminRepositoryProvider = Provider<SuperAdminRepository>(
  (ref) => SuperAdminRepository(ref.watch(firestoreProvider)),
);

/// Everything the in-app Super Admin console reads, and the writes it makes
/// that are not on a person or a gym (those are in SaActions).
///
/// The console is, in part, a raw data browser: some screens list any
/// collection, count it, and open single documents. For those this class
/// hands out [SaQuery] values built here, so the screens never reach
/// Firestore themselves. Everything else is a named read or write.
///
/// Every path here is allowed by firestore.rules only for a super admin.
class SuperAdminRepository {
  /// The newest 300 comments under one community [post], unsorted.
  static Stream<QuerySnapshot<Map<String, dynamic>>> watchPostComments(
    DocumentReference<Map<String, dynamic>> post,
  ) => post.collection('comments').limit(300).snapshots();

  SuperAdminRepository(
    this._db, {
    FirebaseFunctions? functions,
    FirebaseAuth? auth,
  })  : _functionsOverride = functions,
        _authOverride = auth;

  final FirebaseFirestore _db;
  final FirebaseFunctions? _functionsOverride;
  final FirebaseAuth? _authOverride;

  // Looked up on first use, so tests that never call them don't need
  // Firebase initialised.
  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instanceFor(region: 'us-central1');
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  CollectionReference<SaDoc> get _users => _db.collection('users');
  CollectionReference<SaDoc> get _gyms => _db.collection('gyms');

  static bool _notDeleted(QueryDocumentSnapshot<SaDoc> d) =>
      d.data()['deleted'] != true && d.data()['isDeleted'] != true;

  static List<SaDoc> _withId(QuerySnapshot<SaDoc> s, [String key = 'id']) =>
      [for (final d in s.docs) {...d.data(), key: d.id}];

  static List<SaDoc> _people(QuerySnapshot<SaDoc> s) =>
      [for (final d in s.docs.where(_notDeleted)) {...d.data(), 'uid': d.id}];

  // ── Cloud Functions ────────────────────────────────────────────────────────

  /// Calls the super-admin Cloud Function [name] and returns its answer as a
  /// map (empty when it answers nothing). Throws FirebaseFunctionsException
  /// as the callable does.
  Future<Map<String, dynamic>> callFunction(
    String name, [
    Map<String, dynamic>? data,
    Duration timeout = const Duration(seconds: 70),
  ]) async {
    final res = await _functions
        .httpsCallable(name, options: HttpsCallableOptions(timeout: timeout))
        .call<Object?>(data);
    final d = res.data;
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  // ── Data browser ───────────────────────────────────────────────────────────

  /// Collection [name], optionally filtered on one field and ordered.
  SaQuery browse(
    String name, {
    String? field,
    Object? isEqualTo,
    Object? arrayContains,
    String? orderBy,
    bool descending = true,
  }) {
    SaQuery q = _db.collection(name);
    if (field != null && isEqualTo != null) {
      q = q.where(field, isEqualTo: isEqualTo);
    }
    if (field != null && arrayContains != null) {
      q = q.where(field, arrayContains: arrayContains);
    }
    if (orderBy != null) q = q.orderBy(orderBy, descending: descending);
    return q;
  }

  /// users/{uid}/{collection}.
  CollectionReference<SaDoc> userRecords(String uid, String collection) =>
      _users.doc(uid).collection(collection);

  /// gyms/{gymId}/{collection}.
  CollectionReference<SaDoc> gymRecords(String gymId, String collection) =>
      _gyms.doc(gymId).collection(collection);

  /// Every payment in every account since [from], newest first. Each row
  /// carries `ownerUid`, the account it sits under.
  Stream<List<SaDoc>> watchPaymentsSince(DateTime from) => _db
      .collectionGroup('payments')
      .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => [
            for (final d in s.docs)
              {
                ...d.data(),
                'id': d.id,
                // users/{uid}/payments/{id}
                'ownerUid': d.reference.parent.parent?.id ?? '',
              }
          ]);

  /// Every payment recorded at [gymId], newest first.
  SaQuery gymPayments(String gymId) => _db
      .collectionGroup('payments')
      .where('gymId', isEqualTo: gymId)
      .orderBy('createdAt', descending: true);

  // ── Config ─────────────────────────────────────────────────────────────────

  DocumentReference<SaDoc> get _security =>
      _db.collection('config').doc('security');
  DocumentReference<SaDoc> get _appConfig => _db.collection('config').doc('app');

  /// config/security.deviceLockEnabled, live. Missing = off.
  Stream<bool> watchDeviceLock() => _security
      .snapshots()
      .map((d) => d.data()?['deviceLockEnabled'] == true);

  Future<void> setDeviceLock(bool on) => _security.set({
        'deviceLockEnabled': on,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  /// config/app, live (empty when missing).
  Stream<SaDoc> watchAppConfig() =>
      _appConfig.snapshots().map((d) => d.data() ?? <String, dynamic>{});

  /// Merges [fields] into config/app.
  Future<void> updateAppConfig(Map<String, dynamic> fields) => _appConfig.set({
        ...fields,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  // ── People ─────────────────────────────────────────────────────────────────

  /// Every account that is not deleted, each with its `uid`.
  Stream<List<SaDoc>> watchAllUsers() => _users.snapshots().map(_people);

  /// One account with its `uid`, live: null when there is none.
  Stream<SaDoc?> watchUser(String uid) => _users
      .doc(uid)
      .snapshots()
      .map((d) => d.exists ? {...?d.data(), 'uid': d.id} : null);

  /// One account's fields, read once: null when there is none.
  Future<SaDoc?> getUser(String uid) async {
    final d = await _users.doc(uid).get();
    return d.exists ? d.data() : null;
  }

  /// Everyone whose account points at [gymId], optionally only [role].
  Stream<List<SaDoc>> watchGymPeople(String gymId, {String? role}) {
    SaQuery q = _users.where('gymId', isEqualTo: gymId);
    if (role != null) q = q.where('role', isEqualTo: role);
    return q.snapshots().map(_people);
  }

  /// The coaches of [gymId], read once (deleted ones included).
  Future<List<SaDoc>> getGymCoaches(String gymId) async => _withId(
      await _users
          .where('gymId', isEqualTo: gymId)
          .where('role', isEqualTo: 'coach')
          .get(),
      'uid');

  /// The players assigned to coach [coachUid], live.
  Stream<List<SaDoc>> watchCoachPlayers(String coachUid) => _users
      .where('assignedCoachUid', isEqualTo: coachUid)
      .snapshots()
      .map(_people);

  /// Account [uid]'s latest [limit] payments, newest first.
  Stream<List<SaDoc>> watchUserPayments(String uid, {int limit = 10}) =>
      userRecords(uid, 'payments')
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots()
          .map(_withId);

  /// Accounts locked out of a new phone and waiting for approval.
  Stream<List<SaDoc>> watchDeviceChangeRequests() => _users
      .where('deviceChangeRequested', isEqualTo: true)
      .snapshots()
      .map((s) => [for (final d in s.docs) {'uid': d.id, ...d.data()}]);

  // ── Gyms ───────────────────────────────────────────────────────────────────

  /// Every gym document with its `id`, in no particular order.
  Stream<List<SaDoc>> watchGyms() => _gyms.snapshots().map(_withId);

  /// One gym document with its `id`, live: null when there is none.
  Stream<SaDoc?> watchGym(String gymId) => _gyms
      .doc(gymId)
      .snapshots()
      .map((d) => d.exists ? {...?d.data(), 'id': d.id} : null);

  /// Check-ins at [gymId] on day [dateKey], live.
  Stream<List<SaDoc>> watchCheckinsOn(String gymId, String dateKey) =>
      gymRecords(gymId, 'checkins')
          .where('dateKey', isEqualTo: dateKey)
          .snapshots()
          .map((s) => [for (final d in s.docs) d.data()]);

  /// Player [uid]'s check-ins at [gymId], live.
  Stream<List<SaDoc>> watchPlayerCheckins(String gymId, String uid) =>
      gymRecords(gymId, 'checkins')
          .where('playerUid', isEqualTo: uid)
          .snapshots()
          .map((s) => [for (final d in s.docs) d.data()]);

  /// Whether [code] already belongs to a gym other than [gymId], as its
  /// gymCode or as its document id.
  Future<bool> gymCodeTaken(String code, {required String gymId}) async {
    final taken = await _gyms.where('gymCode', isEqualTo: code).get();
    if (taken.docs.any((d) => d.id != gymId)) return true;
    final byId = await _gyms.doc(code).get();
    return byId.exists && byId.id != gymId;
  }

  /// Copies [code] onto every account of [gymId], 400 at a time.
  Future<void> setMembersGymCode(String gymId, String code) async {
    final members = await _users.where('gymId', isEqualTo: gymId).get();
    for (var i = 0; i < members.docs.length; i += 400) {
      final b = _db.batch();
      for (final d in members.docs.skip(i).take(400)) {
        b.update(d.reference, {'gymCode': code});
      }
      await b.commit();
    }
  }

  /// Changes the role on [gymId]'s invite for [email], if there is one.
  Future<void> setInviteRole(String gymId, String email, String role) async {
    final inv = gymRecords(gymId, 'memberEmails').doc(email);
    if ((await inv.get()).exists) {
      await inv.set({'role': role}, SetOptions(merge: true));
    }
  }

  /// Records [email] as [gymId]'s owner email.
  Future<void> setGymOwnerEmail(String gymId, String email) =>
      gymRecords(gymId, 'private')
          .doc('owner')
          .set({'ownerEmail': email}, SetOptions(merge: true));

  // ── Attention counts ───────────────────────────────────────────────────────

  /// The size of the "needs your attention" query named [key]; 0 on error.
  Stream<int> watchAttentionCount(String key) {
    final SaQuery q = switch (key) {
      'feedback' => _db.collection('feedback').where('status', isEqualTo: 'new'),
      'reports' =>
        _db.collection('contentReports').where('status', isEqualTo: 'open'),
      'devices' => _users.where('deviceChangeRequested', isEqualTo: true),
      'pro' => _db.collection('proRequests').where('status', isEqualTo: 'pending'),
      'trials' =>
        _db.collection('trialRequests').where('status', isEqualTo: 'pending'),
      'disputes' =>
        _db.collection('mealOrders').where('receipt', isEqualTo: 'disputed'),
      'support' => _db
          .collection('supportTickets')
          .where('unreadForAdmin', isEqualTo: true),
      'kitchenReview' =>
        _db.collection('vendors').where('status', isEqualTo: 'pending_review'),
      'library' => _db
          .collection('librarySubmissions')
          .where('status', isEqualTo: 'pending'),
      _ => _db.collection('feedback').limit(0),
    };
    // A disputed order the super admin cancelled is settled; it keeps
    // receipt == disputed, so it is dropped here rather than in the query.
    return q
        .snapshots()
        .map((s) => key == 'disputes'
            ? s.docs.where((d) => d.data()['status'] != 'cancelled').length
            : s.size)
        .handleError((_) => 0);
  }

  /// Open support conversations waiting on the super admin; 0 on error.
  Stream<int> watchSupportUnread() => _db
      .collection('supportTickets')
      .where('unreadForAdmin', isEqualTo: true)
      .snapshots()
      .map((s) => s.docs.where((d) => d.data()['status'] == 'open').length)
      .handleError((_) => 0);

  // ── Kitchens ───────────────────────────────────────────────────────────────

  /// Every kitchen document with its `id`.
  Stream<List<SaDoc>> watchVendorDocs() =>
      _db.collection('vendors').snapshots().map(_withId);

  // ── Requests ───────────────────────────────────────────────────────────────

  /// Pending PRO feature requests, each with its `id`.
  Stream<List<SaDoc>> watchPendingProRequests() => _db
      .collection('proRequests')
      .where('status', isEqualTo: 'pending')
      .snapshots()
      .map(_withId);

  Future<void> rejectProRequest(String id) =>
      _db.collection('proRequests').doc(id).set({
        'status': 'rejected',
        'rejectedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  /// Every trial request, each with its `id`.
  Stream<List<SaDoc>> watchTrialRequests() =>
      _db.collection('trialRequests').snapshots().map(_withId);

  // ── Content ────────────────────────────────────────────────────────────────

  CollectionReference<SaDoc> get _templates =>
      _db.collection('coachWorkoutTemplates');

  /// Up to 500 workout templates, each with its `id`.
  Stream<List<SaDoc>> watchWorkoutTemplates() =>
      _templates.limit(500).snapshots().map(_withId);

  Future<void> addWorkoutTemplate(Map<String, dynamic> data) =>
      _templates.add(data);

  Future<void> updateWorkoutTemplate(String id, Map<String, dynamic> fields) =>
      _templates.doc(id).update(fields);

  Future<void> deleteWorkoutTemplate(String id) => _templates.doc(id).delete();

  /// The exercise library, each with its `id`.
  Stream<List<SaDoc>> watchExercises() =>
      _db.collection('exercises').snapshots().map(_withId);

  Future<void> updateExercise(String id, Map<String, dynamic> fields) =>
      _db.collection('exercises').doc(id).update(fields);

  /// Creates a challenge and returns its id.
  Future<String> addChallenge(Map<String, dynamic> data) async =>
      (await _db.collection('challenges').add(data)).id;

  Future<void> markReportReviewed(String id) => _db
      .collection('contentReports')
      .doc(id)
      .set({'status': 'reviewed'}, SetOptions(merge: true));

  Future<void> deleteReport(String id) =>
      _db.collection('contentReports').doc(id).delete();

  // ── Chats ──────────────────────────────────────────────────────────────────

  /// Chats whose last message is at or after [sinceIso].
  Stream<List<SaDoc>> watchChatsSince(String sinceIso) => _db
      .collection('chats')
      .where('lastMessageTime', isGreaterThanOrEqualTo: sinceIso)
      .snapshots()
      .map((s) => [for (final d in s.docs) d.data()]);

  /// One chat document, live.
  Stream<DocumentSnapshot<SaDoc>> watchChat(String chatId) =>
      _db.collection('chats').doc(chatId).snapshots();

  /// The latest 500 messages of [chatId], newest first.
  Stream<QuerySnapshot<SaDoc>> watchChatMessages(String chatId) => _db
      .collection('chats')
      .doc(chatId)
      .collection('messages')
      .orderBy('timestamp', descending: true)
      .limit(500)
      .snapshots();

  // ── Audit ──────────────────────────────────────────────────────────────────

  /// Adds a line to adminAuditLog for an action by the signed-in super
  /// admin. Does nothing when nobody is signed in.
  Future<void> logAudit({
    required String action,
    required String targetType,
    String targetId = '',
    String targetLabel = '',
    String gymId = '',
    Map<String, dynamic> details = const {},
  }) async {
    final me = _auth.currentUser;
    if (me == null) return;
    await _db.collection('adminAuditLog').add({
      'action': action,
      'targetType': targetType,
      'targetId': targetId,
      'targetLabel': targetLabel,
      'gymId': gymId,
      'details': details,
      'actorUid': me.uid,
      'actorName': (me.displayName ?? '').trim().isNotEmpty
          ? me.displayName
          : (me.email ?? ''),
      'actorRole': 'super_admin',
      'source': 'client',
      'at': FieldValue.serverTimestamp(),
    });
  }
}
