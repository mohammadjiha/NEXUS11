import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/data/auth_repository.dart';

/// The paid features, and the one place that decides whether a player has
/// them.
///
/// WHY THIS IS A PROVIDER AND NOT A CHECK IN EACH SCREEN
/// ────────────────────────────────────────────────────
/// It was a check in one screen, and that is exactly how it broke. The old
/// `proCameraAnalysis` flag was read inline in ai_coach_live_screen.initState.
/// ai_tracking_screen — the same camera, the same pose analysis — never got
/// the same line, so it stayed free, and it is reachable both from the hub and
/// from a push notification whose route is on the allowlist.
///
/// A gate duplicated per entry point is a gate that will be forgotten at the
/// next entry point. There is one answer here, and every door asks it.
enum ProFeature {
  /// Photograph a meal, get calories and macros back.
  foodScan,

  /// Record yourself lifting, get the movement scored.
  formCheck,

  /// The AI coach's daily meal plan in the nutrition tab.
  aiCoachPlan,
}

extension ProFeatureFields on ProFeature {
  /// The field name on both `users/{uid}` and `gyms/{gymId}`.
  String get field => switch (this) {
        ProFeature.foodScan => 'proFoodScan',
        ProFeature.formCheck => 'proFormCheck',
        ProFeature.aiCoachPlan => 'proAiCoachPlan',
      };

  String labelFor(bool isAr) => switch (this) {
        ProFeature.foodScan =>
          isAr ? 'تصوير الأكل وحساب السعرات' : 'AI Food Scan',
        ProFeature.formCheck =>
          isAr ? 'تحليل أدائك بالكاميرا' : 'AI Form Check',
        ProFeature.aiCoachPlan =>
          isAr ? 'خطة المدرب الذكي' : 'AI Coach Plan',
      };
}

/// The player's gym document, or null when they have no gym.
///
/// Its own provider so both pro flags share one listener rather than opening a
/// Firestore stream per feature per screen.
final _gymDocProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
  if (gymId == null || gymId.isEmpty) return Stream.value(null);
  return FirebaseFirestore.instance
      .collection('gyms')
      .doc(gymId)
      .snapshots()
      .map((d) => d.data());
});

/// Whether this player may use [feature] — their own flag OR their gym's.
///
/// Defaults to false while either document is still loading. A gate that
/// opens during loading is not a gate: the screens read this synchronously in
/// initState, so "not yet known" has to read as locked, and it flips open a
/// frame later if they do have it.
final proFeatureProvider = Provider.family<bool, ProFeature>((ref, feature) {
  final user = ref.watch(currentUserModelProvider).asData?.value;
  if (user == null) return false;

  final perPlayer = switch (feature) {
    ProFeature.foodScan => user.proFoodScan,
    ProFeature.formCheck => user.proFormCheck,
    ProFeature.aiCoachPlan => user.proAiCoachPlan,
  };
  if (perPlayer) return true;

  // Gym-wide: one switch for a gym that bought the feature for its members,
  // rather than fifty taps in the panel.
  final gym = ref.watch(_gymDocProvider).asData?.value;
  if (gym == null) return false;
  return gym[feature.field] == true;
});

/// Records that this player asked for [feature], for the super admin to see.
///
/// Written to a top-level collection rather than a subcollection under the
/// user, so the panel can list every pending request across all gyms with one
/// query instead of walking every player.
///
/// The document id is deterministic — uid + feature — so tapping "request"
/// five times leaves one row that the panel shows once, not five.
Future<void> requestProFeature({
  required String uid,
  required ProFeature feature,
  String? gymId,
  String? displayName,
}) async {
  await FirebaseFirestore.instance
      .collection('proRequests')
      .doc('${uid}_${feature.field}')
      .set({
    'uid': uid,
    'feature': feature.field,
    'gymId': gymId,
    'displayName': displayName,
    'status': 'pending',
    'requestedAt': FieldValue.serverTimestamp(),
  }, SetOptions(merge: true));
}
