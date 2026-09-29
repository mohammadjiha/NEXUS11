import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/localization/app_localizations.dart';

/// Spotter Signal — «حدا يسنّدني؟».
///
/// Presence is decided on the phone: the gym stores its location and radius
/// (gyms/{gymId}.spotGeo), the phone compares its own position against it,
/// and only the answer — "inside until HH:MM" — is written. The position
/// itself is never stored or sent anywhere.

class GymGeo {
  const GymGeo(this.lat, this.lng, this.radius);
  final double lat;
  final double lng;

  /// Metres.
  final double radius;

  static GymGeo? fromGym(Map<String, dynamic>? gym) {
    final g = gym?['spotGeo'];
    if (g is! Map) return null;
    final lat = (g['lat'] as num?)?.toDouble();
    final lng = (g['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    return GymGeo(lat, lng, ((g['radius'] as num?) ?? 150).toDouble());
  }
}

enum LocResult { noGymLocation, serviceOff, denied, deniedForever, error, outside, inside }

class LocCheck {
  const LocCheck(this.result, [this.distance]);
  final LocResult result;
  final double? distance;

  bool get inside => result == LocResult.inside;

  /// What to tell the member, in their language.
  String get message => switch (result) {
    LocResult.noGymLocation => L.t(
        'Your gym has not set its location yet — ask reception.',
        'النادي لسا ما حدّد موقعه بالتطبيق — احكي مع الإدارة.'),
    LocResult.serviceOff => L.t(
        'Turn on location on your phone first.',
        'شغّل الموقع (GPS) من إعدادات الجوال أول.'),
    LocResult.denied => L.t(
        'Location permission is needed to check you are in the gym.',
        'لازم تسمح للتطبيق بالموقع لنتأكد إنك بالنادي.'),
    LocResult.deniedForever => L.t(
        'Location is blocked for NEXUS — allow it in your phone settings.',
        'الموقع مسكّر لتطبيق NEXUS — افتحه من إعدادات الجوال.'),
    LocResult.error => L.t(
        'Could not read your location. Try again.',
        'ما قدرنا نقرأ موقعك. جرّب كمان مرة.'),
    LocResult.outside => L.t(
        'You don\'t seem to be inside the gym.',
        'شكلك مش جوّا النادي هلأ.'),
    LocResult.inside => L.t('You are in the gym ✅', 'إنت بالنادي ✅'),
  };
}

class SpotterService {
  SpotterService._();

  static const _prefAccepting = 'spot_accepting';

  /// The phone's own position, with the permission dance.
  static Future<(LocResult, Position?)> _position({bool prompt = true}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return (LocResult.serviceOff, null);
      }
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied && prompt) {
        p = await Geolocator.requestPermission();
      }
      if (p == LocationPermission.deniedForever) {
        return (LocResult.deniedForever, null);
      }
      if (p == LocationPermission.denied) return (LocResult.denied, null);
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      return (LocResult.inside, pos);
    } catch (_) {
      return (LocResult.error, null);
    }
  }

  static Future<GymGeo?> gymGeo(String gymId) async {
    final g = await FirebaseFirestore.instance.collection('gyms').doc(gymId).get();
    return GymGeo.fromGym(g.data());
  }

  /// Is this phone inside the gym's area right now?
  static Future<LocCheck> checkInsideGym(String gymId, {bool prompt = true}) async {
    final geo = await gymGeo(gymId);
    if (geo == null) return const LocCheck(LocResult.noGymLocation);
    final (r, pos) = await _position(prompt: prompt);
    if (pos == null) return LocCheck(r);
    final d = Geolocator.distanceBetween(pos.latitude, pos.longitude, geo.lat, geo.lng);
    // GPS indoors drifts; the reported accuracy is added as slack, capped.
    final slack = pos.accuracy.clamp(0, 60).toDouble();
    return LocCheck(d <= geo.radius + slack ? LocResult.inside : LocResult.outside, d);
  }

  /// For the gym owner: store the current position as the gym's location.
  static Future<LocCheck> setGymLocationHere(String gymId, double radius) async {
    final (r, pos) = await _position();
    if (pos == null) return LocCheck(r);
    await FirebaseFirestore.instance.collection('gyms').doc(gymId).set({
      'spotGeo': {
        'lat': pos.latitude,
        'lng': pos.longitude,
        'radius': radius,
        'setAt': FieldValue.serverTimestamp(),
      },
    }, SetOptions(merge: true));
    return const LocCheck(LocResult.inside);
  }

  // ── Presence ─────────────────────────────────────────────────────────────

  static Future<bool> acceptingPref() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_prefAccepting) ?? false;
  }

  static Future<void> setAcceptingPref(bool v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_prefAccepting, v);
  }

  static DocumentReference<Map<String, dynamic>> _presRef(String gymId, String uid) =>
      FirebaseFirestore.instance
          .collection('gyms')
          .doc(gymId)
          .collection('spotPresence')
          .doc(uid);

  /// Check the location and, if inside, record presence for [hours].
  static Future<LocCheck> markPresent({
    required String gymId,
    required String uid,
    required bool accepting,
    int hours = 2,
  }) async {
    final c = await checkInsideGym(gymId);
    if (!c.inside) return c;
    await _presRef(gymId, uid).set({
      'uid': uid,
      'accepting': accepting,
      'until': Timestamp.fromDate(DateTime.now().add(Duration(hours: hours))),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    return c;
  }

  static Future<void> clearPresence(String gymId, String uid) =>
      _presRef(gymId, uid).delete().catchError((_) {});

  /// Refresh silently when the member already opted in and the permission is
  /// already granted — never pops a permission prompt on its own.
  static Future<void> refreshQuietly({required String gymId, required String uid}) async {
    try {
      if (!await acceptingPref()) return;
      final p = await Geolocator.checkPermission();
      if (p != LocationPermission.always && p != LocationPermission.whileInUse) return;
      await markPresent(gymId: gymId, uid: uid, accepting: true);
    } catch (_) {}
  }

  // ── Requests ─────────────────────────────────────────────────────────────

  static const requestLife = Duration(minutes: 3);

  static Future<String> createRequest({
    required String gymId,
    required String uid,
    required String firstName,
    required String exercise,
    required double weight,
    required String place,
  }) async {
    final ref = FirebaseFirestore.instance.collection('spotRequests').doc();
    await ref.set({
      'requesterUid': uid,
      'requesterName': firstName,
      'gymId': gymId,
      'exercise': exercise.length > 120 ? exercise.substring(0, 120) : exercise,
      'weight': weight,
      'place': place.length > 80 ? place.substring(0, 80) : place,
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(DateTime.now().add(requestLife)),
    });
    return ref.id;
  }

  static Future<void> cancel(String id) => FirebaseFirestore.instance
      .collection('spotRequests')
      .doc(id)
      .update({'status': 'cancelled', 'closedAt': FieldValue.serverTimestamp()});

  static Future<void> finishAndRate(String id, bool helped) =>
      FirebaseFirestore.instance.collection('spotRequests').doc(id).update({
        'status': 'done',
        'rating': helped ? 'helped' : 'not_helped',
        'ratedAt': FieldValue.serverTimestamp(),
        'closedAt': FieldValue.serverTimestamp(),
      });

  /// Returns null on success, or a message for the helper.
  static Future<String?> accept(String id) async {
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('acceptSpotRequest')
          .call(<String, dynamic>{'id': id});
      return null;
    } on FirebaseFunctionsException catch (e) {
      return switch (e.message) {
        'taken' => L.t('Someone else got there first 🙏', 'في حدا سبقك 🙏'),
        'expired' => L.t('This request has expired.', 'الطلب خلص وقته.'),
        'not_in_gym' => L.t('Confirm you are in the gym first.',
            'لازم تأكّد إنك بالنادي أول.'),
        'not_eligible' => L.t('This request is not for you.',
            'هالطلب مش إلك.'),
        _ => L.t('Could not accept. Try again.', 'ما زبط القبول. جرّب كمان مرة.'),
      };
    } catch (_) {
      return L.t('Could not accept. Try again.', 'ما زبط القبول. جرّب كمان مرة.');
    }
  }
}

class SpotRequest {
  const SpotRequest({
    required this.id,
    required this.requesterUid,
    required this.requesterName,
    required this.gymId,
    required this.exercise,
    required this.weight,
    required this.place,
    required this.status,
    required this.expiresAt,
    this.acceptedBy,
    this.acceptedByName,
    this.rating,
    this.notified = 0,
  });

  final String id;
  final String requesterUid;
  final String requesterName;
  final String gymId;
  final String exercise;
  final double weight;
  final String place;
  final String status;
  final DateTime? expiresAt;
  final String? acceptedBy;
  final String? acceptedByName;
  final String? rating;
  final int notified;

  bool get expired =>
      status == 'open' &&
      expiresAt != null &&
      DateTime.now().isAfter(expiresAt!);

  factory SpotRequest.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return SpotRequest(
      id: d.id,
      requesterUid: m['requesterUid'] as String? ?? '',
      requesterName: m['requesterName'] as String? ?? '',
      gymId: m['gymId'] as String? ?? '',
      exercise: m['exercise'] as String? ?? '',
      weight: (m['weight'] as num?)?.toDouble() ?? 0,
      place: m['place'] as String? ?? '',
      status: m['status'] as String? ?? 'open',
      expiresAt: (m['expiresAt'] as Timestamp?)?.toDate(),
      acceptedBy: m['acceptedBy'] as String?,
      acceptedByName: m['acceptedByName'] as String?,
      rating: m['rating'] as String?,
      notified: (m['notified'] as num?)?.toInt() ?? 0,
    );
  }
}

final spotRequestProvider =
    StreamProvider.autoDispose.family<SpotRequest?, String>((ref, id) {
      return FirebaseFirestore.instance
          .collection('spotRequests')
          .doc(id)
          .snapshots()
          .map((d) => d.exists ? SpotRequest.fromDoc(d) : null);
    });

/// This member's presence in their gym: (accepting, until) or null.
final spotPresenceProvider = StreamProvider.autoDispose
    .family<(bool, DateTime)?, (String, String)>((ref, key) {
      final (gymId, uid) = key;
      return FirebaseFirestore.instance
          .collection('gyms')
          .doc(gymId)
          .collection('spotPresence')
          .doc(uid)
          .snapshots()
          .map((d) {
            final m = d.data();
            final until = (m?['until'] as Timestamp?)?.toDate();
            if (m == null || until == null || until.isBefore(DateTime.now())) {
              return null;
            }
            return (m['accepting'] == true, until);
          });
    });

/// The helper's record: (helped, notHelped, trusted).
final spotterStatsProvider =
    StreamProvider.autoDispose.family<(int, int, bool), String>((ref, uid) {
      return FirebaseFirestore.instance
          .collection('spotterStats')
          .doc(uid)
          .snapshots()
          .map((d) {
            final m = d.data() ?? const {};
            return (
              (m['helped'] as num?)?.toInt() ?? 0,
              (m['notHelped'] as num?)?.toInt() ?? 0,
              m['trusted'] == true,
            );
          });
    });

/// The chat id for two members, in a fixed order so both open the same room.
String spotChatId(String a, String b) {
  final l = [a, b]..sort();
  return '${l[0]}_${l[1]}';
}
