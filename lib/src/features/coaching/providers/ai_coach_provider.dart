import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../../core/providers/locale_provider.dart';
import '../../../core/constants/app_constants.dart';
import '../../profile/providers/body_metrics_provider.dart';
import '../domain/models/ai_coach_report.dart';
import '../services/ai_coach_service.dart';
import '../services/form_keyframes.dart';
import '../services/pose_track.dart';

enum AICoachStateStatus { idle, analyzing, success, error }

class AICoachState {
  final AICoachStateStatus status;
  final AICoachReport? report;
  final String? errorMessage;
  final double progress;

  AICoachState({
    this.status = AICoachStateStatus.idle,
    this.report,
    this.errorMessage,
    this.progress = 0.0,
  });

  AICoachState copyWith({
    AICoachStateStatus? status,
    AICoachReport? report,
    String? errorMessage,
    double? progress,
  }) {
    return AICoachState(
      status: status ?? this.status,
      report: report ?? this.report,
      errorMessage: errorMessage ?? this.errorMessage,
      progress: progress ?? this.progress,
    );
  }
}

final aiCoachProvider = NotifierProvider<AICoachNotifier, AICoachState>(AICoachNotifier.new);

class AICoachNotifier extends Notifier<AICoachState> {
  @override
  AICoachState build() {
    return AICoachState();
  }

  /// Judges a set from the points the camera tracked ([PoseTrack]); no
  /// video leaves the phone. A set with no clear movement stops here, before
  /// any AI call.
  ///
  /// [keyFrames], when given, adds one small grey picture of the turn of up
  /// to three reps, for what the angles can't show (grip, bar path, feet).
  Future<void> analyzeMovement(
    PoseTrack track,
    String exerciseName, {
    KeyFrameBuffer? keyFrames,
    int rotationDeg = 0,
  }) async {
    state = state.copyWith(status: AICoachStateStatus.analyzing, progress: 0.1);

    try {
      await Future<void>.delayed(AppDurations.shortDelay);
      if (!track.hasMovement) {
        throw Exception('No Exercise Detected');
      }
      final movement = track.summary();
      final reps = track.reps();
      final deviceReps = reps.length;
      final picture = await _keyMomentsPicture(reps, keyFrames, rotationDeg);
      state = state.copyWith(progress: 0.6);

      final aiService = ref.read(aiCoachServiceProvider);
      final bodyMetrics = await ref.read(bodyMetricsProvider.future);
      final languageCode = ref.read(localeProvider).languageCode;
      final report = await aiService.analyzeMovement(
        movement,
        deviceReps: deviceReps,
        picture: picture?.jpeg,
        pictureReps: picture?.reps ?? const [],
        exerciseName: exerciseName,
        experienceLevel: bodyMetrics.experienceLevel,
        languageCode: languageCode,
      );

      state = state.copyWith(progress: 1.0);
      await Future<void>.delayed(AppDurations.aiStepDelay);

      if (report != null) {
        state = state.copyWith(status: AICoachStateStatus.success, report: report);
      } else {
        state = state.copyWith(status: AICoachStateStatus.error, errorMessage: 'Could not generate report.');
      }
    } catch (e) {
      state = state.copyWith(status: AICoachStateStatus.error, errorMessage: e.toString());
    }
  }

  /// The turn of the first, middle and last rep side by side, or null when
  /// there are no frames or building the picture fails (the numbers alone
  /// still make a report).
  static Future<({Uint8List jpeg, List<int> reps})?> _keyMomentsPicture(
    List<PoseRep> reps,
    KeyFrameBuffer? keyFrames,
    int rotationDeg,
  ) async {
    if (keyFrames == null || keyFrames.frames.isEmpty || reps.isEmpty) {
      return null;
    }
    final moments = keyMoments([for (final r in reps) r.turnMs]);
    final frames = <KeyFrame>[];
    final repNumbers = <int>[];
    for (final m in moments) {
      final f = keyFrames.nearest(m);
      if (f == null || frames.contains(f)) continue;
      frames.add(f);
      repNumbers.add(reps.indexWhere((r) => r.turnMs == m) + 1);
    }
    if (frames.isEmpty) return null;
    try {
      final jpeg =
          await Isolate.run(() => contactSheet(frames, rotationDeg: rotationDeg));
      return (jpeg: jpeg, reps: repNumbers);
    } catch (caught) {
      logIgnoredError(caught, 'coaching.ai_coach_provider');
      return null;
    }
  }

  void reset() {
    state = AICoachState();
  }
}
