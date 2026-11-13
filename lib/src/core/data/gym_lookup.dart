import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nexus/core/localization/app_localizations.dart';

/// A gym found by [resolveGymByCode].
class GymRef {
  const GymRef({required this.id, required this.code, required this.data});

  /// The gyms/{id} document id — what every user/member doc stores as gymId.
  final String id;

  /// The club code shown to people (gymCode field, falls back to [id]).
  final String code;

  final Map<String, dynamic> data;

  String get name {
    final n = (data['name'] as String?)?.trim() ?? '';
    return n.isEmpty ? id : n;
  }
}

/// Finds a gym by what a person would type: its document id, or its club
/// code (stored as a string on new gyms, as a number on some older ones).
///
/// Returns null when nothing matches. Throws when the gym exists but cannot
/// take new members (archived, or its status is not active), so a caller
/// never links a player to a dead club by mistake.
Future<GymRef?> resolveGymByCode(FirebaseFirestore db, String rawCode) async {
  final code = rawCode.trim();
  if (code.isEmpty) return null;

  DocumentSnapshot<Map<String, dynamic>>? hit;

  // 1. Document id (what the super admin's own screens pass around).
  if (!code.contains('/')) {
    final byId = await db.collection('gyms').doc(code).get();
    if (byId.exists) hit = byId;
  }

  // 2. gymCode field — string first, then the numeric legacy form.
  if (hit == null) {
    final asString = await db
        .collection('gyms')
        .where('gymCode', isEqualTo: code)
        .limit(2)
        .get();
    if (asString.docs.length > 1) {
      throw StateError(L.t(
          'More than one club uses code $code — open the club from the list instead.',
          'في أكثر من نادي بنفس الكود $code — افتح النادي من القائمة بدل الكود.'));
    }
    if (asString.docs.isNotEmpty) hit = asString.docs.first;
  }
  if (hit == null) {
    final n = int.tryParse(code);
    if (n != null) {
      final asNum = await db
          .collection('gyms')
          .where('gymCode', isEqualTo: n)
          .limit(2)
          .get();
      if (asNum.docs.length > 1) {
        throw StateError(L.t(
            'More than one club uses code $code — open the club from the list instead.',
            'في أكثر من نادي بنفس الكود $code — افتح النادي من القائمة بدل الكود.'));
      }
      if (asNum.docs.isNotEmpty) hit = asNum.docs.first;
    }
  }
  if (hit == null) return null;

  final data = hit.data() ?? const <String, dynamic>{};
  if (data['archived'] == true) {
    throw StateError(L.t('This club is archived.', 'هاد النادي مؤرشف.'));
  }
  final status = data['status'];
  if (status != null && status != 'active') {
    throw StateError(L.t('This club is not active.', 'هاد النادي مش فعّال.'));
  }
  final gymCode = data['gymCode']?.toString().trim();
  return GymRef(
    id: hit.id,
    code: (gymCode == null || gymCode.isEmpty) ? hit.id : gymCode,
    data: data,
  );
}
