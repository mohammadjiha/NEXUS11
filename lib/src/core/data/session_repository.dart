import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../features/attendance/presence_tracker.dart';
import '../services/push_device_registry.dart';

/// What the router watches to decide where a signed-in person may go: the
/// Firebase session, their user document, their gym, and the platform's
/// switches under config/.
///
/// The router's notifier is built before any ProviderScope exists, so it
/// reads [instance]; tests replace it with fakes.
class SessionRepository {
  SessionRepository({FirebaseFirestore? db, FirebaseAuth? auth})
      : _dbOverride = db,
        _authOverride = auth;

  final FirebaseFirestore? _dbOverride;
  final FirebaseAuth? _authOverride;

  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  static SessionRepository? _instance;

  /// The repository for code without a WidgetRef; replaceable in tests.
  static SessionRepository get instance => _instance ??= SessionRepository();
  static set instance(SessionRepository repo) => _instance = repo;

  // ── Firebase session ──────────────────────────────────────────────────────

  User? get currentUser => _auth.currentUser;

  Stream<User?> authStateChanges() => _auth.authStateChanges();

  Future<void> signOut() async {
    await PresenceTracker.stop();
    final uid = _auth.currentUser?.uid;
    if (uid != null) {
      try { await PushDeviceRegistry.removeCurrent(uid); } catch (_) { /* Sign-out must work offline. */ }
    }
    await _auth.signOut();
  }

  // ── Documents ─────────────────────────────────────────────────────────────

  /// Stamps users/{uid}.lastLogin with the server's time.
  Future<void> stampLastLogin(String uid) => _db
      .collection('users')
      .doc(uid)
      .update({'lastLogin': FieldValue.serverTimestamp()});

  /// users/{uid}, live: null while the document does not exist.
  Stream<Map<String, dynamic>?> watchUser(String uid) =>
      _db.collection('users').doc(uid).snapshots().map((d) => d.data());

  /// gyms/{gymId}, live: null while the document does not exist.
  Stream<Map<String, dynamic>?> watchGym(String gymId) =>
      _db.collection('gyms').doc(gymId).snapshots().map((d) => d.data());

  /// config/{doc} (security, app), live: null while it does not exist.
  Stream<Map<String, dynamic>?> watchConfig(String doc) =>
      _db.collection('config').doc(doc).snapshots().map((d) => d.data());
}
