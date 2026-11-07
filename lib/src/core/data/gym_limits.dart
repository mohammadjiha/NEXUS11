import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nexus/core/localization/app_localizations.dart';

/// The super admin's cap on a gym's size (gyms/{gymId}.maxPlayers /
/// maxCoaches; missing or 0 means no cap). Checked before a gym's staff add
/// someone. Throws a [StateError] with the reason in Arabic when the gym is
/// full.
///
/// The count is of accounts linked to the gym, as their documents say — a
/// soft-deleted account still counts until it is removed, which errs towards
/// the cap.
Future<void> assertGymRoomFor(String gymId, String role,
    {FirebaseFirestore? db}) async {
  if (gymId.isEmpty || (role != 'coach' && role != 'player')) return;
  db ??= FirebaseFirestore.instance;
  final isCoach = role == 'coach';
  final gym = await db.collection('gyms').doc(gymId).get();
  final max =
      (gym.data()?[isCoach ? 'maxCoaches' : 'maxPlayers'] as num?)?.toInt() ?? 0;
  if (max <= 0) return;
  final n = await db
      .collection('users')
      .where('gymId', isEqualTo: gymId)
      .where('role', isEqualTo: isCoach ? 'coach' : 'player')
      .count()
      .get();
  if ((n.count ?? 0) >= max) {
    throw StateError(isCoach
        ? L.t('The club has reached its coach limit ($max). Contact NEXUS to raise it.', 'النادي وصل للحد الأقصى للمدربين ($max). تواصل مع إدارة NEXUS لرفعه.')
        : L.t('The club has reached its player limit ($max). Contact NEXUS to raise it.', 'النادي وصل للحد الأقصى للاعبين ($max). تواصل مع إدارة NEXUS لرفعه.'));
  }
}
