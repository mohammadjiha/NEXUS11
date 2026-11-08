class AICoachReport {
  final int formScore;
  final int totalReps;
  final int correctReps;
  final String exerciseName;
  final String coachFeedback;
  final List<CoachIssue> issues;
  final List<String> goodPoints;
  final String? recommendedAlternative;

  AICoachReport({
    required this.formScore,
    required this.totalReps,
    required this.correctReps,
    required this.exerciseName,
    required this.coachFeedback,
    required this.issues,
    required this.goodPoints,
    this.recommendedAlternative,
  });

  factory AICoachReport.fromJson(Map<String, dynamic> json) {
    return AICoachReport(
      formScore: json['formScore'] as int? ?? 0,
      totalReps: json['totalReps'] as int? ?? 0,
      correctReps: json['correctReps'] as int? ?? 0,
      exerciseName: json['exerciseName'] as String? ?? 'Unknown Exercise',
      coachFeedback: json['coachFeedback'] as String? ?? '',
      issues: (json['issues'] as List<dynamic>?)
              ?.map((e) => CoachIssue.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      goodPoints: (json['goodPoints'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      recommendedAlternative: json['recommendedAlternative'] as String?,
    );
  }
}

class CoachIssue {
  final String title;
  final String severity; // 'Critical' | 'Warning'
  final String description;
  final String fix;
  final List<int> reps;

  CoachIssue({
    required this.title,
    required this.severity,
    required this.description,
    required this.fix,
    required this.reps,
  });

  factory CoachIssue.fromJson(Map<String, dynamic> json) {
    return CoachIssue(
      title: json['title'] as String? ?? '',
      severity: json['severity'] as String? ?? 'Warning',
      description: json['description'] as String? ?? '',
      fix: json['fix'] as String? ?? '',
      reps: (json['reps'] as List<dynamic>?)
              ?.map((e) => int.tryParse(e.toString()) ?? 0)
              .toList() ??
          [],
    );
  }
}
