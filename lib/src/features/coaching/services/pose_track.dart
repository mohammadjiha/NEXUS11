import 'dart:math' as math;

/// One body point from on-device pose tracking (ML Kit), in image pixels.
class PosePoint {
  final double x;
  final double y;

  /// ML Kit's confidence that the point is really there, 0..1.
  final double likelihood;

  const PosePoint(this.x, this.y, [this.likelihood = 1]);
}

/// The body points the form check reads. Names match ML Kit's
/// `PoseLandmarkType.name`, so the camera screen can pass them straight in.
const List<String> kFormCheckPoints = [
  'leftShoulder', 'rightShoulder',
  'leftElbow', 'rightElbow',
  'leftWrist', 'rightWrist',
  'leftHip', 'rightHip',
  'leftKnee', 'rightKnee',
  'leftAnkle', 'rightAnkle',
];

/// One tracked frame: the joint angles worked out from its points.
class PoseFrame {
  /// Milliseconds since the set started.
  final int tMs;

  /// Joint angles in degrees (180 = straight), only the joints that were
  /// seen. Also `trunk`: lean from vertical (0 = upright), and `kneeWidth`:
  /// knee spread over ankle spread (front view; under ~0.8 = knees caving).
  final Map<String, double> angles;

  const PoseFrame(this.tMs, this.angles);
}

/// One counted repetition.
class PoseRep {
  final int startMs;
  final int endMs;

  /// The main joint's angle at the turn of the rep (the bottom of a squat,
  /// the top of a curl).
  final double turnAngle;

  /// When the turn happened: the moment worth a picture.
  final int turnMs;

  /// The worst value of each other measure during the rep.
  final double? maxTrunk;
  final double? minKneeWidth;

  /// Left vs right knee at the turn: a big gap means one side works harder.
  final double? kneeGap;

  const PoseRep({
    required this.startMs,
    required this.endMs,
    required this.turnAngle,
    required this.turnMs,
    this.maxTrunk,
    this.minKneeWidth,
    this.kneeGap,
  });
}

/// Collects the points the camera sees during a set and turns them into a
/// short text summary for the AI coach: joint angles, the counted reps and
/// a coarse timeline. A few hundred tokens of text instead of a video.
class PoseTrack {
  /// Points under this confidence are treated as unseen.
  static const double minLikelihood = 0.5;

  /// The smallest swing of a joint that counts as a rep.
  static const double minRepRange = 25;

  final List<PoseFrame> frames = [];

  /// Frames where no body was found at all.
  int missedFrames = 0;

  /// Front or side view, from the shoulders' spread against the torso.
  final List<double> _shoulderToTorso = [];

  int get seenFrames => frames.length;

  /// Adds one camera frame. [points] holds the [kFormCheckPoints] that ML
  /// Kit found; pass null (or empty) when it found no body.
  void add(int tMs, Map<String, PosePoint>? points) {
    if (points == null || points.isEmpty) {
      missedFrames++;
      return;
    }
    final p = <String, PosePoint>{
      for (final e in points.entries)
        if (e.value.likelihood >= minLikelihood) e.key: e.value,
    };
    final a = <String, double>{};
    void joint(String name, String first, String mid, String last) {
      final v = angleAt(p[first], p[mid], p[last]);
      if (v != null) a[name] = v;
    }

    joint('kneeL', 'leftHip', 'leftKnee', 'leftAnkle');
    joint('kneeR', 'rightHip', 'rightKnee', 'rightAnkle');
    joint('hipL', 'leftShoulder', 'leftHip', 'leftKnee');
    joint('hipR', 'rightShoulder', 'rightHip', 'rightKnee');
    joint('elbowL', 'leftShoulder', 'leftElbow', 'leftWrist');
    joint('elbowR', 'rightShoulder', 'rightElbow', 'rightWrist');
    joint('shoulderL', 'leftHip', 'leftShoulder', 'leftElbow');
    joint('shoulderR', 'rightHip', 'rightShoulder', 'rightElbow');

    final sh = _mid(p['leftShoulder'], p['rightShoulder']);
    final hip = _mid(p['leftHip'], p['rightHip']);
    if (sh != null && hip != null) {
      final dx = (sh.x - hip.x).abs();
      final dy = (sh.y - hip.y).abs();
      a['trunk'] = math.atan2(dx, dy) * 180 / math.pi;
      final torso = math.sqrt(dx * dx + dy * dy);
      final ls = p['leftShoulder'], rs = p['rightShoulder'];
      if (ls != null && rs != null && torso > 0) {
        _shoulderToTorso.add((ls.x - rs.x).abs() / torso);
      }
    }

    final lk = p['leftKnee'], rk = p['rightKnee'];
    final la = p['leftAnkle'], ra = p['rightAnkle'];
    if (lk != null && rk != null && la != null && ra != null) {
      final ankles = (la.x - ra.x).abs();
      // Ankles almost on top of each other: a side view, no spread to read.
      if (ankles > 20) a['kneeWidth'] = (lk.x - rk.x).abs() / ankles;
    }

    if (a.isEmpty) {
      missedFrames++;
      return;
    }
    frames.add(PoseFrame(tMs, a));
  }

  /// The angle at [mid] between [first] and [last], in degrees (0..180), or
  /// null when a point is missing.
  static double? angleAt(PosePoint? first, PosePoint? mid, PosePoint? last) {
    if (first == null || mid == null || last == null) return null;
    var r = math.atan2(last.y - mid.y, last.x - mid.x) -
        math.atan2(first.y - mid.y, first.x - mid.x);
    r = r.abs() * 180 / math.pi;
    if (r > 180) r = 360 - r;
    return r;
  }

  static PosePoint? _mid(PosePoint? a, PosePoint? b) {
    if (a == null && b == null) return null;
    if (a == null) return b;
    if (b == null) return a;
    return PosePoint((a.x + b.x) / 2, (a.y + b.y) / 2);
  }

  /// One side's value, or the mean of both when both were seen.
  static double? _pair(Map<String, double> a, String base) {
    final l = a['${base}L'], r = a['${base}R'];
    if (l != null && r != null) return (l + r) / 2;
    return l ?? r;
  }

  /// `front`, `side` or `unclear`.
  String get view {
    if (_shoulderToTorso.isEmpty) return 'unclear';
    final s = [..._shoulderToTorso]..sort();
    final median = s[s.length ~/ 2];
    if (median > 0.55) return 'front';
    if (median < 0.3) return 'side';
    return 'angled';
  }

  /// The joint that moved the most: what the set is made of.
  String? get mainJoint {
    String? best;
    var bestRange = 0.0;
    for (final j in const ['knee', 'hip', 'elbow', 'shoulder']) {
      final r = _range(series(j));
      if (r > bestRange) {
        bestRange = r;
        best = j;
      }
    }
    return bestRange >= minRepRange ? best : null;
  }

  /// [joint]'s angle over time (both sides averaged), lightly smoothed.
  List<(int, double)> series(String joint) {
    final raw = <(int, double)>[];
    for (final f in frames) {
      final v = joint == 'trunk' || joint == 'kneeWidth'
          ? f.angles[joint]
          : _pair(f.angles, joint);
      if (v != null) raw.add((f.tMs, v));
    }
    if (raw.length < 3) return raw;
    return [
      for (var i = 0; i < raw.length; i++)
        (
          raw[i].$1,
          [
            for (var k = math.max(0, i - 1); k <= math.min(raw.length - 1, i + 1); k++)
              raw[k].$2,
          ].reduce((a, b) => a + b) /
              (math.min(raw.length - 1, i + 1) - math.max(0, i - 1) + 1),
        ),
    ];
  }

  static double _range(List<(int, double)> s) {
    if (s.isEmpty) return 0;
    var lo = s.first.$2, hi = s.first.$2;
    for (final e in s) {
      lo = math.min(lo, e.$2);
      hi = math.max(hi, e.$2);
    }
    return hi - lo;
  }

  /// Counts reps on the main joint: from the start position to the other
  /// end of the swing and back. Works both ways round (a squat starts
  /// straight, a press starts bent).
  List<PoseRep> reps() {
    final joint = mainJoint;
    if (joint == null) return const [];
    final s = series(joint);
    var lo = s.first.$2, hi = s.first.$2;
    for (final e in s) {
      lo = math.min(lo, e.$2);
      hi = math.max(hi, e.$2);
    }
    final range = hi - lo;
    final highMark = lo + range * 0.7;
    final lowMark = lo + range * 0.3;
    // Where the set starts: nearer the top or nearer the bottom.
    final startsHigh = s.first.$2 >= lo + range / 2;

    final out = <PoseRep>[];
    var atStart = true;
    var repStart = s.first.$1;
    var turnAngle = s.first.$2;
    var turnMs = s.first.$1;
    for (final (t, v) in s) {
      final inStart = startsHigh ? v >= highMark : v <= lowMark;
      final inTurn = startsHigh ? v <= lowMark : v >= highMark;
      if (atStart) {
        if (inStart) repStart = t;
        if (inTurn) {
          atStart = false;
          turnAngle = v;
          turnMs = t;
        }
      } else {
        if (startsHigh ? v < turnAngle : v > turnAngle) {
          turnAngle = v;
          turnMs = t;
        }
        if (inStart) {
          out.add(_rep(repStart, t, turnAngle, turnMs));
          atStart = true;
          repStart = t;
        }
      }
    }
    return out;
  }

  PoseRep _rep(int startMs, int endMs, double turnAngle, int turnMs) {
    double? maxTrunk, minKneeWidth, kneeGap;
    var turnDist = double.infinity;
    final joint = mainJoint!;
    for (final f in frames) {
      if (f.tMs < startMs || f.tMs > endMs) continue;
      final tr = f.angles['trunk'];
      if (tr != null) maxTrunk = math.max(maxTrunk ?? tr, tr);
      final kw = f.angles['kneeWidth'];
      if (kw != null) minKneeWidth = math.min(minKneeWidth ?? kw, kw);
      final v = _pair(f.angles, joint);
      final l = f.angles['kneeL'], r = f.angles['kneeR'];
      if (v != null && l != null && r != null) {
        final d = (v - turnAngle).abs();
        if (d < turnDist) {
          turnDist = d;
          kneeGap = (l - r).abs();
        }
      }
    }
    return PoseRep(
      startMs: startMs,
      endMs: endMs,
      turnAngle: turnAngle,
      turnMs: turnMs,
      maxTrunk: maxTrunk,
      minKneeWidth: minKneeWidth,
      kneeGap: kneeGap,
    );
  }

  /// Enough of the body was seen, moving, to judge the set.
  bool get hasMovement => seenFrames >= 8 && mainJoint != null;

  /// The text the AI coach reads in place of the video.
  String summary() {
    final b = StringBuffer();
    final total = seenFrames + missedFrames;
    final durMs = frames.isEmpty ? 0 : frames.last.tMs - frames.first.tMs;
    b.writeln('Tracked ${(durMs / 1000).toStringAsFixed(1)} s, '
        'body seen in $seenFrames of $total frames, camera view: $view.');

    final joint = mainJoint;
    b.writeln('Main moving joint: ${joint ?? 'none (no clear movement)'}.');

    b.writeln('Angle ranges in degrees (min-max; 180 = straight):');
    for (final j in const [
      'kneeL', 'kneeR', 'hipL', 'hipR', 'elbowL', 'elbowR',
      'shoulderL', 'shoulderR', 'trunk', 'kneeWidth',
    ]) {
      final vals = [
        for (final f in frames)
          if (f.angles[j] != null) f.angles[j]!,
      ];
      if (vals.length < 3) continue;
      vals.sort();
      final lo = vals.first, hi = vals.last;
      if (j == 'kneeWidth') {
        b.writeln('- kneeWidth (knee spread / ankle spread, front view; '
            '<0.8 = knees caving in): ${lo.toStringAsFixed(2)}-${hi.toStringAsFixed(2)}');
      } else if (j == 'trunk') {
        b.writeln('- trunk lean from vertical (0 = upright): '
            '${lo.round()}-${hi.round()}');
      } else {
        b.writeln('- $j: ${lo.round()}-${hi.round()}');
      }
    }

    final rs = reps();
    b.writeln('Reps counted on device: ${rs.length}.');
    for (var i = 0; i < rs.length; i++) {
      final r = rs[i];
      final parts = <String>[
        '${((r.endMs - r.startMs) / 1000).toStringAsFixed(1)} s',
        '$joint at turn ${r.turnAngle.round()}',
        if (r.maxTrunk != null) 'max trunk lean ${r.maxTrunk!.round()}',
        if (r.minKneeWidth != null)
          'min kneeWidth ${r.minKneeWidth!.toStringAsFixed(2)}',
        if (r.kneeGap != null) 'L/R knee gap ${r.kneeGap!.round()}',
      ];
      b.writeln('- rep ${i + 1}: ${parts.join(', ')}');
    }

    if (joint != null) {
      // Every ~250 ms: enough to read tempo and pauses.
      final s = series(joint);
      final trunk = {for (final e in series('trunk')) e.$1: e.$2};
      final line = <String>[];
      var next = -1;
      for (final (t, v) in s) {
        if (t < next) continue;
        next = t + 250;
        final tr = trunk[t];
        line.add(tr == null ? '${v.round()}' : '${v.round()}/${tr.round()}');
      }
      b.writeln('Timeline every 0.25 s ($joint${trunk.isEmpty ? '' : '/trunk'}): '
          '${line.join(' ')}');
    }
    return b.toString();
  }
}
