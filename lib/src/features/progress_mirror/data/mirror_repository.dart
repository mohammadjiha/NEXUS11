import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:nexus/src/core/utils/report_error.dart';

/// The progress mirror's storage: photo documents under
/// users/{uid}/progressPhotos, the share switch at
/// users/{uid}/progressMirror/settings, and the JPEGs in Storage.
///
/// Returns plain maps; mirror_data turns them into MirrorPhoto. MirrorApi's
/// static helpers have no WidgetRef, so everything reads [instance].
class MirrorRepository {
  MirrorRepository({FirebaseFirestore? db, FirebaseStorage? storage})
      : _dbOverride = db,
        _storageOverride = storage;

  final FirebaseFirestore? _dbOverride;
  final FirebaseStorage? _storageOverride;

  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;
  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;

  static MirrorRepository? _instance;

  /// The repository for code without a WidgetRef; replaceable in tests.
  static MirrorRepository get instance => _instance ??= MirrorRepository();
  static set instance(MirrorRepository repo) => _instance = repo;

  DocumentReference<Map<String, dynamic>> _user(String uid) =>
      _db.collection('users').doc(uid);
  CollectionReference<Map<String, dynamic>> _photos(String uid) =>
      _user(uid).collection('progressPhotos');
  DocumentReference<Map<String, dynamic>> _settings(String uid) =>
      _user(uid).collection('progressMirror').doc('settings');

  /// [uid]'s photo documents, live. [sharedOnly] adds the filter the rules
  /// require of a coach's query.
  Stream<List<({String id, Map<String, dynamic> data})>> watchPhotos(
    String uid, {
    bool sharedOnly = false,
  }) {
    Query<Map<String, dynamic>> q = _photos(uid);
    if (sharedOnly) q = q.where('sharedWithCoach', isEqualTo: true);
    return q
        .snapshots()
        .map((s) => [for (final d in s.docs) (id: d.id, data: d.data())]);
  }

  /// Whether [uid] shares the mirror with their coach, live.
  Stream<bool> watchShare(String uid) => _settings(uid)
      .snapshots()
      .map((d) => d.data()?['shareWithCoach'] == true);

  /// A photo's download URL.
  Future<String> imageUrl(String storagePath) =>
      _storage.ref(storagePath).getDownloadURL();

  /// Uploads [image] and writes its document with [fields] (plus takenAt,
  /// storagePath). Returns the storage path.
  Future<String> addPhoto(
    String uid,
    File image,
    Map<String, dynamic> fields,
  ) async {
    final doc = _photos(uid).doc();
    final path = 'users/$uid/progress/${doc.id}';
    await _storage
        .ref(path)
        .putFile(image, SettableMetadata(contentType: 'image/jpeg'));
    await doc.set({
      ...fields,
      'takenAt': FieldValue.serverTimestamp(),
      'storagePath': path,
    });
    return path;
  }

  /// Deletes photo [id]'s document, then its image. A missing image is not an
  /// error: the document is gone, so nothing in the app can reach it.
  Future<void> deletePhoto(String uid, String id, String storagePath) async {
    await _photos(uid).doc(id).delete();
    try {
      await _storage.ref(storagePath).delete();
    } catch (caught) {
      logIgnoredError(caught, 'progress_mirror.mirror_repository');
      // Already deleted, or never uploaded.
    }
  }

  /// Sets the share switch and the flag on every photo in [photoIds], 400
  /// per batch.
  Future<void> setShare(String uid, bool share, List<String> photoIds) async {
    await _settings(uid).set({'shareWithCoach': share}, SetOptions(merge: true));
    for (var i = 0; i < photoIds.length; i += 400) {
      final batch = _db.batch();
      for (final id in photoIds.skip(i).take(400)) {
        batch.update(_photos(uid).doc(id), {'sharedWithCoach': share});
      }
      await batch.commit();
    }
  }

  /// How many sessions [uid] logged between [from] and [to], inclusive.
  Future<int> workoutsBetween(String uid, DateTime from, DateTime to) async {
    final s = await _user(uid)
        .collection('workoutHistory')
        .where('timestampIso', isGreaterThanOrEqualTo: from.toIso8601String())
        .where('timestampIso', isLessThanOrEqualTo: to.toIso8601String())
        .count()
        .get();
    return s.count ?? 0;
  }
}
