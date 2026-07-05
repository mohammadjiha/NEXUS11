import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';

/// A one-off training session time a coach assigned to a specific player.
///
/// Stored at `users/{playerUid}/appData/coach_session` and written by the
/// coach from [CoachPlayerDetailScreen]'s "Schedule Session" quick action.
class CoachSession {
  final DateTime sessionAt;
  final String? note;

  const CoachSession({required this.sessionAt, this.note});

  /// Stable per-session alarm id — one active coach session at a time is
  /// enough for now, so a fixed id lets re-scheduling simply overwrite the
  /// previous alarm instead of leaking old ones.
  static const int alarmId = 9101;

  factory CoachSession.fromDoc(Map<String, dynamic> data) {
    final ts = data['sessionAt'];
    final dt = ts is Timestamp
        ? ts.toDate()
        : DateTime.tryParse(ts as String? ?? '') ?? DateTime.now();
    return CoachSession(sessionAt: dt, note: data['note'] as String?);
  }
}

/// Streams the current player's coach-assigned session (if any) so the
/// player's own device can schedule a local ringing reminder for it — coach
/// and player are different devices, so this can't be scheduled from the
/// coach's side directly (flutter_local_notifications only fires on the
/// device that scheduled it).
final coachSessionStreamProvider = StreamProvider<CoachSession?>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  if (user == null) return Stream.value(null);

  return FirebaseFirestore.instance
      .collection('users')
      .doc(user.uid)
      .collection('appData')
      .doc('coach_session')
      .snapshots()
      .map((snap) {
    final data = snap.data();
    if (data == null || data['sessionAt'] == null) return null;
    return CoachSession.fromDoc(data);
  });
});
