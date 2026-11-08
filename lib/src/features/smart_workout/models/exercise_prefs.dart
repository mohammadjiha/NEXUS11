import 'package:cloud_firestore/cloud_firestore.dart';


/// A body area the player said hurts, and the movements that load it.
///
/// [patterns] are WorkoutPlanEngine movement-pattern keys; [tokens] catch the
/// few named lifts no pattern covers. Kept conservative: enough is left for
/// every muscle to still be trained while the area rests.
class PainRegion {
  final String id;
  final String en;
  final String ar;
  final Set<String> patterns;
  final List<String> tokens;

  const PainRegion({
    required this.id,
    required this.en,
    required this.ar,
    this.patterns = const {},
    this.tokens = const [],
  });
}

const List<PainRegion> kPainRegions = [
  PainRegion(
    id: 'shoulder',
    en: 'Shoulder',
    ar: 'الكتف',
    patterns: {
      'overhead_press',
      'upright_row',
      'dip',
      'front_raise',
      'pullover',
    },
    tokens: ['behind the neck'],
  ),
  PainRegion(
    id: 'elbow',
    en: 'Elbow',
    ar: 'الكوع',
    patterns: {'tri_skull', 'tri_overhead', 'dip', 'curl_reverse'},
    tokens: ['close grip', 'close-grip'],
  ),
  PainRegion(
    id: 'wrist',
    en: 'Wrist',
    ar: 'الرسغ',
    patterns: {'wrist', 'curl_reverse'},
    tokens: ['front squat', 'push up', 'push-up'],
  ),
  PainRegion(
    id: 'lower_back',
    en: 'Lower back',
    ar: 'أسفل الظهر',
    patterns: {'hinge'},
    tokens: ['bent over', 'barbell squat', 'good morning'],
  ),
  PainRegion(
    id: 'hip',
    en: 'Hip',
    ar: 'الورك',
    patterns: {'lunge'},
    tokens: ['sumo'],
  ),
  PainRegion(
    id: 'knee',
    en: 'Knee',
    ar: 'الركبة',
    patterns: {'lunge', 'leg_extension'},
    tokens: ['jump', 'sissy'],
  ),
];

PainRegion? painRegionById(String id) {
  for (final r in kPainRegions) {
    if (r.id == id) return r;
  }
  return null;
}

class ExcludedExercise {
  final String name;
  final String reason;
  final String region;
  final DateTime? at;

  const ExcludedExercise({
    required this.name,
    required this.reason,
    this.region = '',
    this.at,
  });
}

class ExercisePrefs {
  final Map<String, ExcludedExercise> excluded;
  final Map<String, DateTime> avoidUntil;

  const ExercisePrefs({
    this.excluded = const {},
    this.avoidUntil = const {},
  });

  static const ExercisePrefs empty = ExercisePrefs();

  factory ExercisePrefs.fromMap(Map<String, dynamic>? data) {
    if (data == null) return empty;
    final excluded = <String, ExcludedExercise>{};
    final rawEx = data['excluded'];
    if (rawEx is Map) {
      rawEx.forEach((key, value) {
        if (value is! Map) return;
        final name = value['name'];
        if (name is! String || name.isEmpty) return;
        final at = value['at'];
        excluded['$key'] = ExcludedExercise(
          name: name,
          reason: value['reason'] is String ? value['reason'] as String : '',
          region: value['region'] is String ? value['region'] as String : '',
          at: at is Timestamp ? at.toDate() : null,
        );
      });
    }
    final avoid = <String, DateTime>{};
    final rawAvoid = data['avoid'];
    if (rawAvoid is Map) {
      rawAvoid.forEach((key, value) {
        if (value is Timestamp) avoid['$key'] = value.toDate();
      });
    }
    return ExercisePrefs(excluded: excluded, avoidUntil: avoid);
  }

  /// Lower-case names of every excluded exercise.
  Set<String> get excludedNames =>
      {for (final e in excluded.values) e.name.toLowerCase()};

  /// Regions still being rested at [now].
  List<PainRegion> activeRegions(DateTime now) {
    final out = <PainRegion>[];
    for (final e in avoidUntil.entries) {
      if (!e.value.isAfter(now)) continue;
      final r = painRegionById(e.key);
      if (r != null) out.add(r);
    }
    return out;
  }

  Set<String> avoidPatterns(DateTime now) =>
      {for (final r in activeRegions(now)) ...r.patterns};

  Set<String> avoidTokens(DateTime now) =>
      {for (final r in activeRegions(now)) ...r.tokens};

  bool get isEmpty =>
      excluded.isEmpty && activeRegions(DateTime.now()).isEmpty;
}
