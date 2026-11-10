import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../../core/localization/app_localizations.dart';

/// The player's body data — height, weight, goal, gender, birth date, level —
/// as ONE vocabulary for every screen.
///
/// WHY THIS FILE EXISTS
/// ────────────────────
/// The same facts were written by four screens with four vocabularies: the
/// profile sheet saved goal 'build_muscle', the coach form 'build_muscle' /
/// 'get_fit', the training profile 'muscle_gain' / 'strength', and the level
/// went to the metrics document as `fitnessLevel` while the player's app read
/// `experienceLevel`. The plan engine matched loosely and coped; the coach's
/// list, the admin's table and the player's own screen each showed something
/// else. Everything below is shared so the same player reads the same
/// everywhere.
///
/// Storage stays where it was: users/{uid}/metrics/body_composition is the
/// player's, and users/{uid} carries a copy for the staff lists. Every writer
/// writes both (see [bodyMetricsPatch]).

// ── Goal ────────────────────────────────────────────────────────────────────

/// The five goals, in the order they are offered.
const kBodyGoals = ['build_muscle', 'lose_fat', 'recomp', 'strength', 'power'];

/// Any goal string ever stored → one of [kBodyGoals], or '' when unknown.
/// Old values keep working: 'muscle_gain' and 'Build Muscle' are
/// 'build_muscle'; 'maintain' and 'get_fit' are the balance goal, 'recomp'.
String canonicalBodyGoal(String? raw) {
  final g = (raw ?? '').trim().toLowerCase();
  if (g.isEmpty) return '';
  if (g.contains('strength') || g.contains('قوة') || g.contains('قوّة')) {
    return 'strength';
  }
  if (g.contains('power') || g.contains('explosive') || g.contains('قدرة') ||
      g.contains('سرعة')) {
    return 'power';
  }
  // "Gain weight" / "زيادة وزن" is a surplus goal, not fat loss.
  if ((g.contains('gain') || g.contains('زياد') || g.contains('bulk')) &&
      (g.contains('weight') || g.contains('وزن'))) {
    return 'build_muscle';
  }
  if (g.contains('fat') || g.contains('lose') || g.contains('cut') ||
      g.contains('weight') || g.contains('تنشيف') || g.contains('دهون') ||
      g.contains('وزن')) {
    return 'lose_fat';
  }
  if (g.contains('muscle') || g.contains('build') || g.contains('gain') ||
      g.contains('bulk') || g.contains('عضل') || g.contains('تضخيم')) {
    return 'build_muscle';
  }
  if (g.contains('recomp') || g.contains('maintain') || g.contains('fit') ||
      g.contains('balance') || g.contains('توازن') || g.contains('حفاظ') ||
      g.contains('لياقة')) {
    return 'recomp';
  }
  return '';
}

String bodyGoalLabel(String? raw) => switch (canonicalBodyGoal(raw)) {
      'build_muscle' => L.t('Build muscle', 'بناء عضل'),
      'lose_fat' => L.t('Lose fat', 'تنشيف'),
      'recomp' => L.t('Balance', 'توازن'),
      'strength' => L.t('Strength', 'قوة'),
      'power' => L.t('Power & speed', 'قدرة وسرعة'),
      _ => L.t('Not set', 'مش محدد'),
    };

// ── Level ───────────────────────────────────────────────────────────────────

const kBodyLevels = ['beginner', 'intermediate', 'advanced'];

/// 'Beginner', 'beginner', 'مبتدئ' → 'beginner'; '' when unknown.
String canonicalBodyLevel(String? raw) {
  final l = (raw ?? '').trim().toLowerCase();
  if (l.isEmpty) return '';
  if (l.startsWith('begin') || l.contains('مبتد')) return 'beginner';
  if (l.startsWith('inter') || l.contains('متوسط')) return 'intermediate';
  if (l.startsWith('adv') || l.contains('متقدم') || l.contains('محترف')) {
    return 'advanced';
  }
  return '';
}

String bodyLevelLabel(String? raw) => switch (canonicalBodyLevel(raw)) {
      'beginner' => L.t('Beginner', 'مبتدئ'),
      'intermediate' => L.t('Intermediate', 'متوسط'),
      'advanced' => L.t('Advanced', 'متقدم'),
      _ => L.t('Not set', 'مش محدد'),
    };

// ── Gender ──────────────────────────────────────────────────────────────────

String canonicalGender(String? raw) {
  final g = (raw ?? '').trim().toLowerCase();
  if (g.startsWith('f') || g.contains('أنث') || g.contains('انث')) {
    return 'female';
  }
  if (g.startsWith('m') || g.contains('ذكر')) return 'male';
  return '';
}

// ── Complete / confirmed ───────────────────────────────────────────────────

/// After this many days the player is asked "still 82 kg, still this goal?".
const kBodyReconfirmDays = 30;

enum BodyDataState {
  /// Everything there, confirmed within [kBodyReconfirmDays].
  ok,

  /// Something the plan is computed from is missing.
  missing,

  /// Complete, but not confirmed recently (or never).
  stale,
}

/// What is missing, as labels — height, weight, goal, gender, birth date.
/// Body fat and muscle mass are NOT here: most members do not know them,
/// and requiring them kept "complete your profile" up for good.
List<String> missingBodyEssentials({
  required double weight,
  required double height,
  required String goal,
  required String gender,
  required bool hasBirth,
}) => [
      if (height <= 0) L.t('Height', 'الطول'),
      if (weight <= 0) L.t('Weight', 'الوزن'),
      if (canonicalBodyGoal(goal).isEmpty) L.t('Goal', 'الهدف'),
      if (canonicalGender(gender).isEmpty) L.t('Gender', 'الجنس'),
      if (!hasBirth) L.t('Birth date', 'تاريخ الميلاد'),
    ];

BodyDataState bodyDataState({
  required List<String> missing,
  required DateTime? confirmedAt,
  DateTime? now,
}) {
  if (missing.isNotEmpty) return BodyDataState.missing;
  final t = now ?? DateTime.now();
  if (confirmedAt == null ||
      t.difference(confirmedAt).inDays >= kBodyReconfirmDays) {
    return BodyDataState.stale;
  }
  return BodyDataState.ok;
}

DateTime? bodyTime(Object? v) {
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is String) return DateTime.tryParse(v);
  return null;
}

/// The staff side: the state of a player from the users/{uid} copy alone —
/// what every list already has in hand.
BodyDataState bodyDataStateOfUser(Map<String, dynamic> u) {
  final missing = missingBodyEssentials(
    weight: (u['weight'] as num?)?.toDouble() ?? 0,
    height: (u['height'] as num?)?.toDouble() ?? 0,
    goal: u['goal'] as String? ?? '',
    gender: u['gender'] as String? ?? '',
    hasBirth: u['dateOfBirth'] != null || ((u['age'] as num?) ?? 0) > 0,
  );
  return bodyDataState(missing: missing, confirmedAt: bodyTime(u['bodyConfirmedAt']));
}

/// "Last confirmed 12 days ago" / "Never confirmed".
String bodyConfirmedText(DateTime? at) {
  if (at == null) return L.t('Never confirmed', 'ما أكّد بياناته');
  final d = DateTime.now().difference(at).inDays;
  if (d <= 0) return L.t('Confirmed today', 'أكّدها اليوم');
  if (d == 1) return L.t('Confirmed yesterday', 'أكّدها مبارح');
  return L.t('Confirmed $d days ago', 'أكّدها قبل $d يوم');
}

// ── Writing ─────────────────────────────────────────────────────────────────

/// The metrics-document half of an edit made on users/{uid} fields — so a
/// staff edit or a spreadsheet import reaches the player's own data too.
/// Only the body keys; everything else in [userFields] is ignored. The level
/// is written under BOTH names, the one the staff side reads and the one the
/// player's app reads.
Map<String, dynamic> bodyMetricsPatch(Map<String, dynamic> userFields) {
  final p = <String, dynamic>{};
  for (final k in const ['weight', 'height', 'bodyFat', 'muscleMass', 'age']) {
    if (userFields.containsKey(k) && userFields[k] != null) p[k] = userFields[k];
  }
  if (userFields['goal'] != null) {
    final g = canonicalBodyGoal(userFields['goal'] as String?);
    if (g.isNotEmpty) p['goal'] = g;
  }
  if (userFields['fitnessLevel'] != null) {
    final l = canonicalBodyLevel(userFields['fitnessLevel'] as String?);
    if (l.isNotEmpty) {
      p['experienceLevel'] = l;
      p['fitnessLevel'] = l;
    }
  }
  if (userFields['gender'] != null) {
    final g = canonicalGender(userFields['gender'] as String?);
    if (g.isNotEmpty) p['gender'] = g;
  }
  final dob = bodyTime(userFields['dateOfBirth']);
  if (dob != null) {
    p['dateOfBirth'] =
        '${dob.year}-${dob.month.toString().padLeft(2, '0')}-${dob.day.toString().padLeft(2, '0')}';
  }
  if (p.isNotEmpty) p['updatedAt'] = FieldValue.serverTimestamp();
  return p;
}

/// The player said "yes, that's still me" — stamped on both documents.
Future<void> markBodyDataConfirmed(String uid) async {
  final db = FirebaseFirestore.instance;
  final batch = db.batch();
  final now = FieldValue.serverTimestamp();
  batch.update(db.collection('users').doc(uid), {'bodyConfirmedAt': now});
  batch.set(
    db.collection('users').doc(uid).collection('metrics').doc('body_composition'),
    {'bodyConfirmedAt': now},
    SetOptions(merge: true),
  );
  await batch.commit();
}

// ── Bringing old data together ─────────────────────────────────────────────

/// Once per sign-in, on the player's own phone: make the player's body data
/// (metrics/body_composition) and the copy the staff read (users/{uid})
/// agree, and fold the training profile's separate goal into the one goal.
///
/// Which side wins, field by field — and why:
///   • goal: the training profile's goal if one was picked there (the newest
///     place a player chose it; it is then cleared so there is one goal);
///     otherwise the users copy, which every editor writes (the player's own
///     save copies there, the coach writes both, an import writes it).
///   • level: the users copy — the coach's level was written under a name
///     the player's app never read.
///   • height / weight: the users copy (a spreadsheet import only ever
///     reached it).
///   • gender, birth date: only gaps are filled, both ways; the player's own
///     answer is never overwritten.
/// Players only — staff accounts have no plan to compute.
Future<void> reconcileBodyData(String uid) async {
  final db = FirebaseFirestore.instance;
  final userRef = db.collection('users').doc(uid);
  final metricsRef = userRef.collection('metrics').doc('body_composition');
  final setupRef = userRef.collection('appData').doc('split_setup');
  final snaps = await Future.wait([userRef.get(), metricsRef.get(), setupRef.get()]);
  final u = snaps[0].data() ?? const <String, dynamic>{};
  final m = snaps[1].data() ?? const <String, dynamic>{};
  final s = snaps[2].data() ?? const <String, dynamic>{};
  if ('${u['role'] ?? ''}'.toLowerCase() != 'player') return;

  final toMetrics = <String, dynamic>{};
  final toUser = <String, dynamic>{};
  double n(Object? v) => (v as num?)?.toDouble() ?? 0;

  // Goal.
  final tg = canonicalBodyGoal(s['trainingGoal'] as String?);
  final ug = canonicalBodyGoal(u['goal'] as String?);
  final mg = canonicalBodyGoal(m['goal'] as String?);
  if (tg.isNotEmpty) {
    if (tg != mg) toMetrics['goal'] = tg;
    if (tg != ug) toUser['goal'] = tg;
  } else if (ug.isNotEmpty && ug != mg) {
    toMetrics['goal'] = ug;
  } else if (ug.isEmpty && mg.isNotEmpty) {
    toUser['goal'] = mg;
  }

  // Level.
  final ul = canonicalBodyLevel(u['fitnessLevel'] as String?);
  final ml = canonicalBodyLevel(
    (m['experienceLevel'] ?? m['fitnessLevel']) as String?,
  );
  if (ul.isNotEmpty && ul != ml) {
    toMetrics['experienceLevel'] = ul;
    toMetrics['fitnessLevel'] = ul;
  } else if (ul.isEmpty && ml.isNotEmpty) {
    toUser['fitnessLevel'] = ml;
  }

  // Height and weight.
  for (final k in const ['height', 'weight']) {
    final uv = n(u[k]);
    final mv = n(m[k]);
    if (uv > 0 && (uv - mv).abs() > 0.05) {
      toMetrics[k] = uv;
    } else if (uv <= 0 && mv > 0) {
      toUser[k] = mv;
    }
  }

  // Gender: gaps only, the player's own answer kept.
  final ugd = canonicalGender(u['gender'] as String?);
  final mgd = canonicalGender(m['gender'] as String?);
  if (mgd.isEmpty && ugd.isNotEmpty) {
    toMetrics['gender'] = ugd;
  } else if (mgd.isNotEmpty && mgd != ugd) {
    toUser['gender'] = mgd;
  }

  // Birth date: gaps only.
  final mDob = (m['dateOfBirth'] as String? ?? '').trim();
  final uDob = bodyTime(u['dateOfBirth']);
  if (mDob.isEmpty && uDob != null) {
    toMetrics.addAll(bodyMetricsPatch({'dateOfBirth': uDob}));
  } else if (uDob == null && mDob.isNotEmpty) {
    final d = DateTime.tryParse(mDob);
    if (d != null) toUser['dateOfBirth'] = Timestamp.fromDate(d);
  }

  if (toMetrics.isEmpty && toUser.isEmpty && tg.isEmpty) return;
  final batch = db.batch();
  if (toMetrics.isNotEmpty) {
    batch.set(
      metricsRef,
      {...toMetrics, 'userId': uid, 'updatedAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
  }
  if (toUser.isNotEmpty) {
    batch.update(userRef, {...toUser, 'updatedAt': FieldValue.serverTimestamp()});
  }
  if (tg.isNotEmpty) {
    batch.set(setupRef, {'trainingGoal': ''}, SetOptions(merge: true));
  }
  await batch.commit();
}
