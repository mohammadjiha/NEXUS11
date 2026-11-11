import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// «طلب تجربة NEXUS» — the app's side of the trial request.
///
/// Every status change is a Cloud Function call (functions/trial.js →
/// checkTrialPhone, submitTrialRequest, answerTrialRequest,
/// reviewTrialRequest, startMyTrial). The app never writes trialRequests
/// itself; firestore.rules refuses it. Reads are the requester's own request
/// and, for the super admin, all of them.
class TrialService {
  TrialService._();

  static HttpsCallable _fn(String name) =>
      FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable(name);

  /// Before an SMS goes out: ok / account / limit / invalid.
  static Future<String> checkPhone(String phone) async {
    final r = await _fn('checkTrialPhone').call<dynamic>({'phone': phone});
    return '${(r.data as Map?)?['status'] ?? 'ok'}';
  }

  /// This phone's push token, so the answer reaches a requester who has no
  /// user document yet. Null when notifications are off or unavailable.
  static Future<String?> _pushToken() async {
    try {
      return await FirebaseMessaging.instance
          .getToken()
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('TrialService: no push token — $e');
      return null;
    }
  }

  /// Sends the form. The number is the one the SMS code proved, read by the
  /// server off the sign-in token — not anything sent here.
  static Future<String> submit({
    required String name,
    String? city,
    required String goal,
    String? goalNote,
  }) async {
    final r = await _fn('submitTrialRequest').call<dynamic>({
      'name': name,
      'city': city,
      'goal': goal,
      'goalNote': goalNote,
      'fcmToken': await _pushToken(),
    });
    return '${(r.data as Map?)?['id'] ?? ''}';
  }

  static Future<void> answer(String requestId, String answer) async {
    await _fn('answerTrialRequest').call<dynamic>({
      'requestId': requestId,
      'answer': answer,
      'fcmToken': await _pushToken(),
    });
  }

  /// Super admin: approve / reject / needs_info, with what each needs.
  static Future<String> review(Map<String, dynamic> decision) async {
    final r = await _fn('reviewTrialRequest').call<dynamic>(decision);
    return '${(r.data as Map?)?['status'] ?? ''}';
  }

  /// The first sign-in after approval starts the clock. Safe to repeat.
  static Future<void> startMyTrial() async {
    await _fn('startMyTrial').call<dynamic>().timeout(const Duration(seconds: 20));
  }
}

/// The signed-in person's latest trial request, or null when they have none.
final myTrialRequestProvider =
    StreamProvider.autoDispose<Map<String, dynamic>?>((ref) {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return Stream.value(null);
  return FirebaseFirestore.instance
      .collection('trialRequests')
      .where('uid', isEqualTo: uid)
      .snapshots()
      .map((s) {
    if (s.docs.isEmpty) return null;
    final docs = s.docs.map((d) => {...d.data(), 'id': d.id}).toList()
      ..sort((a, b) => _ms(b['createdAt']).compareTo(_ms(a['createdAt'])));
    return docs.first;
  });
});

int _ms(Object? v) => v is Timestamp ? v.millisecondsSinceEpoch : 0;

/// Overrideable activation boundary for the retry screen.
final trialStarterProvider = Provider<Future<void> Function()>((ref) => TrialService.startMyTrial);
