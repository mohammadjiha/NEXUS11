import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/data/auth_repository.dart';
import '../../../core/localization/app_localizations.dart';

// ─────────────────────────────────────────────────────────────────────────────
// مرآة التقدّم — weekly progress photos tied to the progress log.
//
//   users/{uid}/progressPhotos/{id}   pose, takenAt, storagePath, weight,
//                                     waist, chest, arm, hips, note,
//                                     sharedWithCoach
//   users/{uid}/progressMirror/settings   shareWithCoach
//   Storage users/{uid}/progress/{id}     the JPEG
//
// Private by default — see firestore.rules / storage.rules. No download URL is
// stored in Firestore: the image is fetched through Storage, so the Storage
// rule (owner, or the assigned coach while shared) decides every view.
// Nothing here looks at the body in the photo: no scoring, no fat estimate.
// ─────────────────────────────────────────────────────────────────────────────

enum MirrorPose {
  front('front', 'Front', 'أمامية'),
  side('side', 'Side', 'جانبية'),
  back('back', 'Back', 'خلفية');

  const MirrorPose(this.id, this.en, this.ar);
  final String id;
  final String en;
  final String ar;

  /// In the app's language.
  String get label => L.t(en, ar);

  static MirrorPose from(String? v) =>
      MirrorPose.values.firstWhere((p) => p.id == v, orElse: () => MirrorPose.front);
}

class MirrorPhoto {
  const MirrorPhoto({
    required this.id,
    required this.pose,
    required this.takenAt,
    required this.storagePath,
    this.weight,
    this.waist,
    this.chest,
    this.arm,
    this.hips,
    this.note = '',
    this.sharedWithCoach = false,
  });

  final String id;
  final MirrorPose pose;
  final DateTime takenAt;
  final String storagePath;
  final double? weight;
  final double? waist;
  final double? chest;
  final double? arm;
  final double? hips;
  final String note;
  final bool sharedWithCoach;

  static double? _d(Object? v) {
    if (v is num && v > 0) return v.toDouble();
    return null;
  }

  factory MirrorPhoto.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    final t = m['takenAt'];
    return MirrorPhoto(
      id: d.id,
      pose: MirrorPose.from(m['pose'] as String?),
      takenAt: t is Timestamp ? t.toDate() : DateTime.now(),
      storagePath: m['storagePath'] as String? ?? '',
      weight: _d(m['weight']),
      waist: _d(m['waist']),
      chest: _d(m['chest']),
      arm: _d(m['arm']),
      hips: _d(m['hips']),
      note: m['note'] as String? ?? '',
      sharedWithCoach: m['sharedWithCoach'] == true,
    );
  }
}

CollectionReference<Map<String, dynamic>> _photos(String uid) => FirebaseFirestore
    .instance
    .collection('users')
    .doc(uid)
    .collection('progressPhotos');

DocumentReference<Map<String, dynamic>> _settings(String uid) => FirebaseFirestore
    .instance
    .collection('users')
    .doc(uid)
    .collection('progressMirror')
    .doc('settings');

/// Photos of [uid], oldest first. When [coachView] is true only the shared
/// ones are asked for — the rule refuses a coach query without that filter.
final mirrorPhotosProvider = StreamProvider.autoDispose
    .family<List<MirrorPhoto>, ({String uid, bool coachView})>((ref, k) {
      Query<Map<String, dynamic>> q = _photos(k.uid);
      if (k.coachView) q = q.where('sharedWithCoach', isEqualTo: true);
      return q.snapshots().map((s) {
        final list = s.docs.map(MirrorPhoto.fromDoc).toList()
          ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
        return list;
      });
    });

final mirrorShareProvider = StreamProvider.autoDispose<bool>((ref) {
  final uid = ref.watch(currentUserModelProvider).asData?.value?.uid;
  if (uid == null) return Stream.value(false);
  return _settings(uid)
      .snapshots()
      .map((d) => d.data()?['shareWithCoach'] == true);
});

/// Download URLs, cached for the session so scrolling doesn't refetch.
final _urlCache = <String, Future<String>>{};
Future<String> mirrorImageUrl(String storagePath) => _urlCache.putIfAbsent(
      storagePath,
      () => FirebaseStorage.instance.ref(storagePath).getDownloadURL(),
    );

class MirrorApi {
  MirrorApi._();

  static Future<void> add({
    required String uid,
    required File image,
    required MirrorPose pose,
    required bool share,
    double? weight,
    double? waist,
    double? chest,
    double? arm,
    double? hips,
    String note = '',
  }) async {
    final doc = _photos(uid).doc();
    final path = 'users/$uid/progress/${doc.id}';
    await FirebaseStorage.instance
        .ref(path)
        .putFile(image, SettableMetadata(contentType: 'image/jpeg'));
    await doc.set({
      'pose': pose.id,
      'takenAt': FieldValue.serverTimestamp(),
      'storagePath': path,
      if (weight != null) 'weight': weight,
      if (waist != null) 'waist': waist,
      if (chest != null) 'chest': chest,
      if (arm != null) 'arm': arm,
      if (hips != null) 'hips': hips,
      'note': note.trim(),
      'sharedWithCoach': share,
    });
  }

  static Future<void> delete(String uid, MirrorPhoto p) async {
    await _photos(uid).doc(p.id).delete();
    try {
      await FirebaseStorage.instance.ref(p.storagePath).delete();
    } catch (_) {
      // The document is gone, so the image is unreachable from the app; a
      // missing file (already deleted) is not an error worth surfacing.
    }
    _urlCache.remove(p.storagePath);
  }

  static Future<void> deleteAll(String uid, List<MirrorPhoto> all) async {
    for (final p in all) {
      await delete(uid, p);
    }
  }

  /// One switch for every photo, current and future.
  static Future<void> setShare(String uid, bool share, List<MirrorPhoto> all) async {
    await _settings(uid).set({'shareWithCoach': share}, SetOptions(merge: true));
    final db = FirebaseFirestore.instance;
    for (var i = 0; i < all.length; i += 400) {
      final batch = db.batch();
      for (final p in all.skip(i).take(400)) {
        batch.update(_photos(uid).doc(p.id), {'sharedWithCoach': share});
      }
      await batch.commit();
    }
  }

  /// Sessions logged between two moments — the "what you did in between".
  static Future<int> workoutsBetween(String uid, DateTime from, DateTime to) async {
    String iso(DateTime d) => d.toIso8601String();
    final s = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('workoutHistory')
        .where('timestampIso', isGreaterThanOrEqualTo: iso(from))
        .where('timestampIso', isLessThanOrEqualTo: iso(to))
        .count()
        .get();
    return s.count ?? 0;
  }
}
