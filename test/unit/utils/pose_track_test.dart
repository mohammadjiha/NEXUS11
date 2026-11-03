import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/coaching/services/pose_track.dart';

/// A side-on squatter: knees bend to [kneeDeg] (180 = standing), trunk
/// leans [trunkDeg] from vertical. Pixel coordinates, y down.
Map<String, PosePoint> squatFrame(double kneeDeg, {double trunkDeg = 10}) {
  const ankle = PosePoint(200, 600);
  // Shin straight up from the ankle, 150 px.
  const knee = PosePoint(200, 450);
  // Thigh 150 px, at (180 - kneeDeg) from the shin's line.
  final bend = (180 - kneeDeg) * math.pi / 180;
  final hip = PosePoint(200 - 150 * math.sin(bend), 450 - 150 * math.cos(bend));
  final t = trunkDeg * math.pi / 180;
  final shoulder = PosePoint(hip.x + 200 * math.sin(t), hip.y - 200 * math.cos(t));
  return {
    'leftAnkle': ankle,
    'rightAnkle': const PosePoint(205, 600),
    'leftKnee': knee,
    'rightKnee': const PosePoint(205, 450),
    'leftHip': hip,
    'rightHip': PosePoint(hip.x + 5, hip.y),
    'leftShoulder': shoulder,
    'rightShoulder': PosePoint(shoulder.x + 5, shoulder.y),
  };
}

void main() {
  test('angleAt reads a right angle and a straight line', () {
    expect(
      PoseTrack.angleAt(
          const PosePoint(0, 0), const PosePoint(0, 10), const PosePoint(10, 10)),
      closeTo(90, 0.001),
    );
    expect(
      PoseTrack.angleAt(
          const PosePoint(0, 0), const PosePoint(0, 10), const PosePoint(0, 20)),
      closeTo(180, 0.001),
    );
    expect(PoseTrack.angleAt(null, const PosePoint(0, 0), null), isNull);
  });

  test('counts three squats and reads depth and lean', () {
    final track = PoseTrack();
    var t = 0;
    // Stand, then 3 reps of 175 -> 85 -> 175 over 2 s each, 10 fps.
    for (var i = 0; i < 5; i++, t += 100) {
      track.add(t, squatFrame(175));
    }
    for (var rep = 0; rep < 3; rep++) {
      for (var i = 0; i <= 20; i++, t += 100) {
        final phase = i / 20; // 0..1 down and up
        final knee = 175 - 90 * math.sin(phase * math.pi);
        track.add(t, squatFrame(knee, trunkDeg: 10 + 25 * math.sin(phase * math.pi)));
      }
    }
    // Knees and hips both swing in a squat; either one counts the reps.
    expect(['knee', 'hip'].contains(track.mainJoint), isTrue);
    final reps = track.reps();
    expect(reps.length, 3);
    for (final r in reps) {
      expect(r.turnAngle, lessThan(100));
      expect(r.maxTrunk, greaterThan(30));
    }
    expect(track.view, 'side');
    expect(track.hasMovement, isTrue);

    final s = track.summary();
    expect(s, contains('Reps counted on device: 3.'));
    expect(s, contains('Main moving joint: ${track.mainJoint}.'));
    expect(s, contains('Timeline every 0.25 s'));
    // Text, not a video: a short summary.
    expect(s.length, lessThan(3000));
  });

  test('a press that starts bent is counted the other way round', () {
    final track = PoseTrack();
    var t = 0;
    Map<String, PosePoint> press(double elbowDeg) {
      const shoulder = PosePoint(200, 300);
      const elbow = PosePoint(200, 400);
      final a = (180 - elbowDeg) * math.pi / 180;
      return {
        'leftShoulder': shoulder,
        'leftElbow': elbow,
        'leftWrist': PosePoint(200 + 100 * math.sin(a), 400 + 100 * math.cos(a)),
        'leftHip': const PosePoint(200, 600),
      };
    }

    for (var rep = 0; rep < 2; rep++) {
      for (var i = 0; i <= 20; i++, t += 100) {
        track.add(t, press(70 + 100 * math.sin(i / 20 * math.pi)));
      }
    }
    expect(track.mainJoint, 'elbow');
    expect(track.reps().length, 2);
  });

  test('standing still is no movement, and an empty set has no reps', () {
    final still = PoseTrack();
    for (var t = 0; t < 3000; t += 100) {
      still.add(t, squatFrame(176));
    }
    expect(still.mainJoint, isNull);
    expect(still.hasMovement, isFalse);
    expect(still.reps(), isEmpty);

    final empty = PoseTrack()..add(0, null)..add(100, {});
    expect(empty.missedFrames, 2);
    expect(empty.hasMovement, isFalse);
    expect(empty.summary(), contains('no clear movement'));
  });

  test('points ML Kit is unsure of are ignored', () {
    final track = PoseTrack();
    final f = squatFrame(120)
      ..['leftKnee'] = const PosePoint(200, 450, 0.2)
      ..['rightKnee'] = const PosePoint(205, 450, 0.2);
    track.add(0, f);
    expect(track.frames.single.angles.containsKey('kneeL'), isFalse);
    expect(track.frames.single.angles.containsKey('trunk'), isTrue);
  });
}
