import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../user/data/user_repository.dart' show firestoreProvider;

final spotterRepositoryProvider = Provider<SpotterRepository>(
  (ref) => SpotterRepository(ref.watch(firestoreProvider)),
);

/// Spotter Signal's data: the gym's location, members' presence, spot
/// requests and their chat, the helpers' records, and auto attendance
/// visits.
///
/// SpotterService's static helpers and the app-wide watchers have no
/// WidgetRef; they use [instance]. Everything with a ref uses
/// [spotterRepositoryProvider].
class SpotterRepository {
  SpotterRepository(
    this._db, {
    FirebaseFunctions? functions,
    FirebaseAuth? auth,
  })  : _functionsOverride = functions,
        _authOverride = auth;

  final FirebaseFirestore _db;
  final FirebaseFunctions? _functionsOverride;
  final FirebaseAuth? _authOverride;

  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instanceFor(region: 'us-central1');
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  static SpotterRepository? _instance;

  /// The repository for code without a WidgetRef; replaceable in tests.
  static SpotterRepository get instance =>
      _instance ??= SpotterRepository(FirebaseFirestore.instance);
  static set instance(SpotterRepository repo) => _instance = repo;

  CollectionReference<Map<String, dynamic>> get _requests =>
      _db.collection('spotRequests');
  DocumentReference<Map<String, dynamic>> _gym(String gymId) =>
      _db.collection('gyms').doc(gymId);
  DocumentReference<Map<String, dynamic>> _presence(String gymId, String uid) =>
      _gym(gymId).collection('spotPresence').doc(uid);

  // ── Who is signed in ──────────────────────────────────────────────────────

  /// The signed-in user's uid, or null.
  String? get currentUid => _auth.currentUser?.uid;

  /// The signed-in user's uid as it changes (null when signed out).
  Stream<String?> watchUid() => _auth.authStateChanges().map((u) => u?.uid);

  // ── Gym location ──────────────────────────────────────────────────────────

  /// gyms/{gymId}'s fields, read once (null when missing).
  Future<Map<String, dynamic>?> getGym(String gymId) async =>
      (await _gym(gymId).get()).data();

  /// Stores the gym's location and radius (the owner sets it).
  Future<void> setGymSpotGeo(
    String gymId, {
    required double lat,
    required double lng,
    required double radius,
  }) =>
      _gym(gymId).set({
        'spotGeo': {
          'lat': lat,
          'lng': lng,
          'radius': radius,
          'setAt': FieldValue.serverTimestamp(),
        },
      }, SetOptions(merge: true));

  // ── Presence ──────────────────────────────────────────────────────────────

  /// Records that [uid] is in [gymId] until [until].
  Future<void> setPresence(
    String gymId,
    String uid, {
    required bool accepting,
    required DateTime until,
  }) =>
      _presence(gymId, uid).set({
        'uid': uid,
        'accepting': accepting,
        'until': Timestamp.fromDate(until),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  Future<void> clearPresence(String gymId, String uid) =>
      _presence(gymId, uid).delete();

  /// [uid]'s presence document in [gymId], live (null when missing).
  Stream<Map<String, dynamic>?> watchPresence(String gymId, String uid) =>
      _presence(gymId, uid).snapshots().map((d) => d.data());

  // ── Requests ──────────────────────────────────────────────────────────────

  /// Creates a request and returns its id.
  Future<String> createRequest(Map<String, dynamic> data) async {
    final ref = _requests.doc();
    await ref.set(data);
    return ref.id;
  }

  Future<void> updateRequest(String id, Map<String, dynamic> fields) =>
      _requests.doc(id).update(fields);

  /// One request, read once.
  Future<DocumentSnapshot<Map<String, dynamic>>> getRequest(String id) =>
      _requests.doc(id).get();

  /// One request, live.
  Stream<DocumentSnapshot<Map<String, dynamic>>> watchRequest(String id) =>
      _requests.doc(id).snapshots();

  /// Requests where [field] equals [uid] (requesterUid or acceptedBy), live.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> watchRequestsBy(
          String field, String uid) =>
      _requests.where(field, isEqualTo: uid).snapshots().map((q) => q.docs);

  /// Takes a request on the server; throws FirebaseFunctionsException with
  /// the reason ('taken', 'expired', 'not_in_gym', 'not_eligible').
  Future<void> acceptRequest(String id) => _functions
      .httpsCallable('acceptSpotRequest')
      .call<dynamic>(<String, dynamic>{'id': id});

  // ── Chat ──────────────────────────────────────────────────────────────────

  /// How many of the most recent spot-chat messages are kept live.
  static const int kSpotChatWindow = 200;

  /// Request [id]'s chat, oldest first — the latest [kSpotChatWindow]
  /// messages only, so a long chat never downloads its whole history.
  Stream<List<Map<String, dynamic>>> watchMessages(String id) => _requests
      .doc(id)
      .collection('messages')
      .orderBy('at')
      .limitToLast(kSpotChatWindow)
      .snapshots()
      .map((q) => [for (final d in q.docs) d.data()]);

  Future<void> addMessage(String id, Map<String, dynamic> data) =>
      _requests.doc(id).collection('messages').add(data);

  // ── Records ───────────────────────────────────────────────────────────────

  /// spotterStats/{uid}, live (empty when missing).
  Stream<Map<String, dynamic>> watchSpotterStats(String uid) => _db
      .collection('spotterStats')
      .doc(uid)
      .snapshots()
      .map((d) => d.data() ?? const <String, dynamic>{});

  /// [uid]'s unread spot-request notifications, live.
  Stream<QuerySnapshot<Map<String, dynamic>>> watchUnreadSpotNotifications(
          String uid) =>
      _db
          .collection('users')
          .doc(uid)
          .collection('notifications')
          .where('type', isEqualTo: 'spot_request')
          .where('read', isEqualTo: false)
          .snapshots();

  // ── Auto attendance ───────────────────────────────────────────────────────

  /// Records that [uid] was seen in [gymId] on [dateKey]: the first sighting
  /// creates the visit, later ones move lastSeenAt (and restart the visit
  /// after a gap longer than [gap]). Returns true when the day's visit is
  /// already a check-in, so there is nothing more to do today.
  Future<bool> recordVisit(
    String gymId,
    String uid,
    String dateKey, {
    required Duration gap,
  }) async {
    final ref = _gym(gymId).collection('visits').doc('${uid}_$dateKey');
    final snap = await ref.get();
    if (!snap.exists) {
      await ref.set({
        'uid': uid,
        'dateKey': dateKey,
        'firstSeenAt': FieldValue.serverTimestamp(),
        'lastSeenAt': FieldValue.serverTimestamp(),
      });
      return false;
    }
    final m = snap.data() ?? const {};
    if (m['checkedIn'] == true) return true;
    final last = (m['lastSeenAt'] as Timestamp?)?.toDate();
    final restart = last == null || DateTime.now().difference(last) > gap;
    await ref.update({
      'lastSeenAt': FieldValue.serverTimestamp(),
      if (restart) 'firstSeenAt': FieldValue.serverTimestamp(),
    });
    return false;
  }
}
