import 'package:cloud_firestore/cloud_firestore.dart';

/// One suggestion written by the server (onWorkoutFeedback).
class PlanSuggestion {
  PlanSuggestion({
    required this.id,
    required this.kind,
    required this.exercise,
    required this.routineId,
    required this.target,
    required this.reasonAr,
    required this.reasonEn,
    this.current,
    this.proposed,
    this.muscle = '',
    this.decidedAt,
  });

  final String id;

  /// Per exercise (onWorkoutFeedback): weight_up · weight_down · volume_up ·
  /// reps_down · deload · pain.
  /// Per muscle (onWeeklyReviewWritten): muscle_volume_up · muscle_swap ·
  /// muscle_lighten — [exercise] then holds the muscle.
  final String kind;

  /// The catalog muscle of a per-muscle suggestion ('' otherwise).
  final String muscle;

  final DateTime? decidedAt;

  bool get isMuscle => kind.startsWith('muscle_');
  final String exercise;
  final String? routineId;

  /// 'coach' — the coach decides; 'self' — the player does.
  final String target;
  final String reasonAr;
  final String reasonEn;
  final Map<String, dynamic>? current;
  final Map<String, dynamic>? proposed;

  bool get isPain => kind == 'pain';

  static PlanSuggestion fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return PlanSuggestion(
      id: d.id,
      kind: m['kind'] as String? ?? '',
      exercise: m['exercise'] as String? ?? '',
      routineId: m['routineId'] as String?,
      target: m['target'] as String? ?? 'self',
      reasonAr: m['reasonAr'] as String? ?? '',
      reasonEn: m['reasonEn'] as String? ?? '',
      current: (m['current'] as Map?)?.cast<String, dynamic>(),
      proposed: (m['proposed'] as Map?)?.cast<String, dynamic>(),
      muscle: m['muscle'] as String? ?? '',
      decidedAt: m['decidedAt'] is Timestamp
          ? (m['decidedAt'] as Timestamp).toDate()
          : null,
    );
  }
}
