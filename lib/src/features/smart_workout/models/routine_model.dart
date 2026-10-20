import '../../gym/models/exercise_model.dart' show cleanExerciseName;

/// «معلومات الجهاز»: which machine on this club's floor the coach means for
/// an exercise — its number, a photo of it, where it stands and a short word
/// for the player. Every field is optional.
///
/// Numbers and places are one club's, so the info carries the [gymId] it was
/// written in and is only ever shown in that club ([shownIn]). A template
/// copied or shared into another club keeps the exercise and leaves this
/// behind ([RoutineModel.forGym]).
class ExerciseMachineInfo {
  const ExerciseMachineInfo({
    required this.gymId,
    this.machineId = '',
    this.number = '',
    this.photoUrl = '',
    this.location = '',
    this.note = '',
  });

  /// The club it belongs to.
  final String gymId;

  /// The club machine it was picked from (gyms/{gymId}/machines), or empty
  /// when the coach typed it in.
  final String machineId;

  /// «12», «LP-02».
  final String number;
  final String photoUrl;

  /// «قسم الأرجل — بجانب جهاز ضغط الأرجل».
  final String location;

  /// «استخدم المقبض العلوي».
  final String note;

  bool get isEmpty =>
      number.trim().isEmpty &&
      photoUrl.trim().isEmpty &&
      location.trim().isEmpty &&
      note.trim().isEmpty;

  /// Whether a member of [viewerGymId] should see it.
  bool shownIn(String? viewerGymId) =>
      !isEmpty &&
      gymId.isNotEmpty &&
      viewerGymId != null &&
      viewerGymId == gymId;

  Map<String, dynamic> toJson() => {
        'gymId': gymId,
        if (machineId.isNotEmpty) 'machineId': machineId,
        if (number.trim().isNotEmpty) 'number': number.trim(),
        if (photoUrl.trim().isNotEmpty) 'photoUrl': photoUrl.trim(),
        if (location.trim().isNotEmpty) 'location': location.trim(),
        if (note.trim().isNotEmpty) 'note': note.trim(),
      };

  /// Null when [json] is not one, or holds nothing worth showing.
  static ExerciseMachineInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    String str(Object? v) => v is String ? v : '';
    final info = ExerciseMachineInfo(
      gymId: str(json['gymId']),
      machineId: str(json['machineId']),
      number: str(json['number']),
      photoUrl: str(json['photoUrl']),
      location: str(json['location']),
      note: str(json['note']),
    );
    return info.isEmpty ? null : info;
  }
}

class RoutineExercise {
  final String name;
  final int sets;
  final String reps;
  final double weight;
  final int restTime;
  final String? note;

  /// The muscle group this exercise targets (e.g. "Chest"). Populated for
  /// generated routines so the UI can label each exercise by muscle.
  final String? muscleGroup;

  /// The name the coach wants the player to see ("سحب ظهر ضيق"). Optional.
  ///
  /// [name] stays the library name and remains the key everything matches
  /// on — the video, the history, personal records. Only the label changes.
  final String? displayName;

  /// Reps to keep in reserve on each working set — "leave 2 in the tank".
  /// Set by the plan engine from the level and the exercise (multi-joint
  /// lifts keep more), raised on the lighter week. Null on plans that don't
  /// carry one (a coach's template); the session then uses the level's
  /// default. Never 0: no set is programmed to failure.
  final int? targetRir;

  /// NEXUS Scan, set by the coach: the machine type this exercise needs (a
  /// MachineType id), if any, and the alternatives the coach allows for it
  /// — what a scan offers when the machine doesn't fit or is taken.
  final String? machineType;
  final List<String> alternatives;

  /// «معلومات الجهاز», set by the coach — see [ExerciseMachineInfo]. Null on
  /// almost every exercise.
  final ExerciseMachineInfo? machineInfo;

  /// What to show the player: the coach's name when set, otherwise the
  /// library name without its scraped suffix.
  String get shownName {
    final d = displayName?.trim() ?? '';
    return d.isNotEmpty ? d : cleanExerciseName(name);
  }

  RoutineExercise({
    required this.name,
    required this.sets,
    required this.reps,
    this.weight = 60.0,
    this.restTime = 60,
    this.note,
    this.muscleGroup,
    this.displayName,
    this.targetRir,
    this.machineType,
    this.alternatives = const [],
    this.machineInfo,
  });

  factory RoutineExercise.fromJson(Map<String, dynamic> json) {
    return RoutineExercise(
      name: json['name'] as String,
      sets: json['sets'] as int,
      reps: json['reps'] as String,
      weight: (json['weight'] as num?)?.toDouble() ?? 60.0,
      restTime: json['restTime'] as int? ?? 60,
      note: json['note'] as String?,
      muscleGroup: json['muscleGroup'] as String?,
      displayName: json['displayName'] as String?,
      targetRir: (json['targetRir'] as num?)?.toInt(),
      machineType: json['machineType'] as String?,
      alternatives: json['alternatives'] is List
          ? [
              for (final a in json['alternatives'] as List)
                if (a is String && a.isNotEmpty) a,
            ]
          : const [],
      machineInfo: ExerciseMachineInfo.fromJson(json['machineInfo']),
    );
  }

  RoutineExercise copyWith({
    String? name,
    int? sets,
    String? reps,
    double? weight,
    int? restTime,
    String? note,
    String? muscleGroup,
    String? displayName,
    int? targetRir,
    String? machineType,
    List<String>? alternatives,
    ExerciseMachineInfo? machineInfo,
  }) {
    return RoutineExercise(
      name: name ?? this.name,
      sets: sets ?? this.sets,
      reps: reps ?? this.reps,
      weight: weight ?? this.weight,
      restTime: restTime ?? this.restTime,
      note: note ?? this.note,
      muscleGroup: muscleGroup ?? this.muscleGroup,
      displayName: displayName ?? this.displayName,
      targetRir: targetRir ?? this.targetRir,
      machineType: machineType ?? this.machineType,
      alternatives: alternatives ?? this.alternatives,
      machineInfo: machineInfo ?? this.machineInfo,
    );
  }

  /// This exercise without its machine info — for a club other than the
  /// one it was written in.
  RoutineExercise withoutMachineInfo() => machineInfo == null
      ? this
      : RoutineExercise(
          name: name,
          sets: sets,
          reps: reps,
          weight: weight,
          restTime: restTime,
          note: note,
          muscleGroup: muscleGroup,
          displayName: displayName,
          targetRir: targetRir,
          machineType: machineType,
          alternatives: alternatives,
        );

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'sets': sets,
      'reps': reps,
      'weight': weight,
      'restTime': restTime,
      'note': note,
      'muscleGroup': muscleGroup,
      if (displayName != null && displayName!.trim().isNotEmpty)
        'displayName': displayName!.trim(),
      if (targetRir != null) 'targetRir': targetRir,
      if (machineType != null && machineType!.isNotEmpty)
        'machineType': machineType,
      if (alternatives.isNotEmpty) 'alternatives': alternatives,
      // Left out when there is none, so every other exercise is written
      // exactly as before.
      if (machineInfo != null && !machineInfo!.isEmpty)
        'machineInfo': machineInfo!.toJson(),
    };
  }
}

class RoutineModel {
  final String id;
  final String category;
  final String routineName;
  final String description;
  final List<RoutineExercise> exercises;

  RoutineModel({
    required this.id,
    required this.category,
    required this.routineName,
    required this.description,
    required this.exercises,
  });

  factory RoutineModel.fromJson(Map<String, dynamic> json) {
    return RoutineModel(
      id: json['id'] as String? ?? 'unknown_id',
      category: json['category'] as String? ?? 'Unknown',
      routineName: json['routineName'] as String? ?? 'Unknown',
      description: json['description'] as String? ?? '',
      exercises: json['exercises'] != null
          ? (json['exercises'] as List)
              .map((e) => RoutineExercise.fromJson(e as Map<String, dynamic>))
              .toList()
          : [],
    );
  }

  RoutineModel copyWith({
    String? id,
    String? category,
    String? routineName,
    String? description,
    List<RoutineExercise>? exercises,
  }) {
    return RoutineModel(
      id: id ?? this.id,
      category: category ?? this.category,
      routineName: routineName ?? this.routineName,
      description: description ?? this.description,
      exercises: exercises ?? this.exercises,
    );
  }

  /// This routine as [gymId] may keep it: machine info written in another
  /// club (or in none) is dropped, the exercises themselves stay.
  RoutineModel forGym(String? gymId) {
    final foreign = exercises.any(
        (e) => e.machineInfo != null && e.machineInfo!.gymId != gymId);
    if (!foreign) return this;
    return copyWith(exercises: [
      for (final e in exercises)
        e.machineInfo != null && e.machineInfo!.gymId != gymId
            ? e.withoutMachineInfo()
            : e,
    ]);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'category': category,
      'routineName': routineName,
      'description': description,
      'exercises': exercises.map((e) => e.toJson()).toList(),
    };
  }
}
