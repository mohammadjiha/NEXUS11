import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/app_localizations.dart';
import '../auth/data/auth_repository.dart';
import 'data/mirror_repository.dart';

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

  factory MirrorPhoto.fromMap(String id, Map<String, dynamic> m) {
    final t = m['takenAt'];
    return MirrorPhoto(
      id: id,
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

/// Photos of [uid], oldest first. When [coachView] is true only the shared
/// ones are asked for — the rule refuses a coach query without that filter.
final mirrorPhotosProvider = StreamProvider.autoDispose
    .family<List<MirrorPhoto>, ({String uid, bool coachView})>((ref, k) {
      return MirrorRepository.instance
          .watchPhotos(k.uid, sharedOnly: k.coachView)
          .map((docs) {
        final list = [for (final d in docs) MirrorPhoto.fromMap(d.id, d.data)]
          ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
        return list;
      });
    });

final mirrorShareProvider = StreamProvider.autoDispose<bool>((ref) {
  final uid = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(false);
  return MirrorRepository.instance.watchShare(uid);
});

/// Download URLs, cached for the session so scrolling doesn't refetch.
final _urlCache = <String, Future<String>>{};
Future<String> mirrorImageUrl(String storagePath) => _urlCache.putIfAbsent(
      storagePath,
      () => MirrorRepository.instance.imageUrl(storagePath),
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
    await MirrorRepository.instance.addPhoto(uid, image, {
      'pose': pose.id,
      'weight': ?weight,
      'waist': ?waist,
      'chest': ?chest,
      'arm': ?arm,
      'hips': ?hips,
      'note': note.trim(),
      'sharedWithCoach': share,
    });
  }

  static Future<void> delete(String uid, MirrorPhoto p) async {
    await MirrorRepository.instance.deletePhoto(uid, p.id, p.storagePath);
    _urlCache.remove(p.storagePath)?.ignore();
  }

  static Future<void> deleteAll(String uid, List<MirrorPhoto> all) async {
    for (final p in all) {
      await delete(uid, p);
    }
  }

  /// One switch for every photo, current and future.
  static Future<void> setShare(String uid, bool share, List<MirrorPhoto> all) async {
    await MirrorRepository.instance
        .setShare(uid, share, [for (final p in all) p.id]);
  }

  /// Sessions logged between two moments — the "what you did in between".
  static Future<int> workoutsBetween(String uid, DateTime from, DateTime to) async {
    return MirrorRepository.instance.workoutsBetween(uid, from, to);
  }
}
