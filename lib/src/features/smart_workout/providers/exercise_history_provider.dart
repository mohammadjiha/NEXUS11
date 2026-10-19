import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/data/auth_repository.dart';

class PersonalRecord {
  /// All-time heaviest working weight (personal record).
  final double weight;
  final String dateIso;

  /// LAST session's actual working weight & reps — used to carry progress
  /// week-to-week and pre-fill the next session (progressive overload).
  final double lastWeight;
  final int lastReps;

  /// Whether the last session hit the full target (all sets completed). Used
  /// to decide whether to suggest a small weight bump next time.
  final bool lastReachedTarget;

  /// Reps left in the tank on that heaviest set (null = not answered,
  /// -1 = unsure).
  final int? lastRir;

  /// The last session was in the player's intro week (intro_week.dart):
  /// the next weight is calibrated from it instead of the usual one step.
  final bool lastIntro;

  PersonalRecord({
    required this.weight,
    required this.dateIso,
    double? lastWeight,
    this.lastReps = 0,
    this.lastReachedTarget = false,
    this.lastRir,
    this.lastIntro = false,
  }) : lastWeight = lastWeight ?? weight;

  Map<String, dynamic> toJson() => {
    'weight': weight,
    'dateIso': dateIso,
    'lastWeight': lastWeight,
    'lastReps': lastReps,
    'lastReachedTarget': lastReachedTarget,
    if (lastRir != null) 'lastRir': lastRir,
    if (lastIntro) 'lastIntro': true,
  };

  factory PersonalRecord.fromJson(Map<String, dynamic> json) {
    final w = (json['weight'] as num?)?.toDouble() ?? 0.0;
    return PersonalRecord(
      weight: w,
      dateIso: json['dateIso'] as String? ?? DateTime.now().toIso8601String(),
      lastWeight: (json['lastWeight'] as num?)?.toDouble() ?? w,
      lastReps: (json['lastReps'] as num?)?.toInt() ?? 0,
      lastReachedTarget: json['lastReachedTarget'] as bool? ?? false,
      lastRir: (json['lastRir'] as num?)?.toInt(),
      lastIntro: json['lastIntro'] as bool? ?? false,
    );
  }
}

class ExerciseHistoryNotifier
    extends AsyncNotifier<Map<String, PersonalRecord>> {
  @override
  Future<Map<String, PersonalRecord>> build() async {
    final user = ref.watch(authStateProvider).asData?.value;
    if (user == null) return {};

    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('exerciseHistory')
        .doc('personal_records')
        .get();
    final data = doc.data();
    final records = data?['records'] as Map<String, dynamic>?;
    if (records == null) return {};

    return records.map(
      (key, value) =>
          MapEntry(key, PersonalRecord.fromJson(value as Map<String, dynamic>)),
    );
  }

  Future<void> updateWeight(String exerciseName, double weight) async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null) return;

    final currentState = state.value ?? {};

    final currentMax = currentState[exerciseName]?.weight ?? 0.0;
    if (weight > currentMax) {
      final newState = Map<String, PersonalRecord>.from(currentState);
      newState[exerciseName] = PersonalRecord(
        weight: weight,
        dateIso: DateTime.now().toIso8601String(),
      );

      // Batched with a lastActivityLogAt bump so firestore.rules'
      // activityLogCooldownPassed() can rate-limit exerciseHistory creates
      // (see firestore.rules exerciseHistory create rule).
      final firestore = FirebaseFirestore.instance;
      final batch = firestore.batch();
      batch.set(
        firestore
            .collection('users')
            .doc(user.uid)
            .collection('exerciseHistory')
            .doc('personal_records'),
        {
          'userId': user.uid,
          'records': newState.map((k, v) => MapEntry(k, v.toJson())),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      batch.set(
        firestore.collection('users').doc(user.uid),
        {'lastActivityLogAt': FieldValue.serverTimestamp()},
        SetOptions(merge: true),
      );
      await batch.commit();
      state = AsyncData(newState);
    }
  }

  double getPreviousWeight(String exerciseName) {
    return state.value?[exerciseName]?.weight ?? 0.0;
  }

  /// Records a session's actual performance for [exerciseName]: stores the
  /// last working weight/reps (for week-to-week carry-over) and bumps the
  /// all-time PR when [weight] is a new max. [reachedTarget] means every set
  /// was completed — used later to suggest a small weight increase.
  Future<void> recordPerformance(
    String exerciseName, {
    required double weight,
    required int reps,
    required bool reachedTarget,
    int? rir,
    bool intro = false,
  }) async {
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null) return;
    if (weight <= 0 && reps <= 0) return;

    final currentState = state.value ?? {};
    final existing = currentState[exerciseName];
    final newMax = (existing?.weight ?? 0.0) > weight
        ? existing!.weight
        : weight;

    final record = PersonalRecord(
      weight: newMax,
      dateIso: DateTime.now().toIso8601String(),
      lastWeight: weight,
      lastReps: reps,
      lastReachedTarget: reachedTarget,
      lastRir: rir,
      lastIntro: intro,
    );
    final newState = Map<String, PersonalRecord>.from(currentState);
    newState[exerciseName] = record;

    final firestore = FirebaseFirestore.instance;
    final batch = firestore.batch();
    batch.set(
      firestore
          .collection('users')
          .doc(user.uid)
          .collection('exerciseHistory')
          .doc('personal_records'),
      {
        'userId': user.uid,
        'records': newState.map((k, v) => MapEntry(k, v.toJson())),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    batch.set(
      firestore.collection('users').doc(user.uid),
      {'lastActivityLogAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
    await batch.commit();
    state = AsyncData(newState);
  }
}

final exerciseHistoryProvider =
    AsyncNotifierProvider<ExerciseHistoryNotifier, Map<String, PersonalRecord>>(
      () {
        return ExerciseHistoryNotifier();
      },
    );
