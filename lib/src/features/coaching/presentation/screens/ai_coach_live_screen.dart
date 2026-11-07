import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../feedback/presentation/contact_developer_screen.dart';
import '../../services/form_keyframes.dart';
import '../../services/pose_track.dart';
import 'ai_coach_analyzing_screen.dart';

part 'ai_coach_live_screen/calculate_angle.dart';
part 'ai_coach_live_screen/angle_box.dart';
part 'ai_coach_live_screen/aicoach_live_screen.dart';

class PosePainter extends CustomPainter {
  final List<Pose> poses;
  final Size imageSize;
  final bool goodForm;
  final bool isFrontCamera;

  PosePainter(this.poses, this.imageSize, this.goodForm, this.isFrontCamera);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..color = goodForm
          ? Hp.good.withValues(alpha: 0.9)
          : Hp.warn.withValues(alpha: 0.9);

    final leftPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..color = goodForm
          ? Hp.good.withValues(alpha: 0.9)
          : Hp.danger.withValues(alpha: 0.9);

    for (final pose in poses) {
      void paintLine(PoseLandmarkType type1, PoseLandmarkType type2, Paint p) {
        final lm1 = pose.landmarks[type1];
        final lm2 = pose.landmarks[type2];
        if (lm1 != null && lm2 != null) {
          // Scale coordinates
          final xRatio1 = lm1.x / imageSize.height;
          final x1 = isFrontCamera
              ? (size.width - xRatio1 * size.width)
              : (xRatio1 * size.width);
          final y1 = (lm1.y / imageSize.width) * size.height;

          final xRatio2 = lm2.x / imageSize.height;
          final x2 = isFrontCamera
              ? (size.width - xRatio2 * size.width)
              : (xRatio2 * size.width);
          final y2 = (lm2.y / imageSize.width) * size.height;

          canvas.drawLine(Offset(x1, y1), Offset(x2, y2), p);
          canvas.drawCircle(Offset(x1, y1), 4, p..style = PaintingStyle.fill);
        }
      }

      // Torso
      paintLine(
        PoseLandmarkType.leftShoulder,
        PoseLandmarkType.rightShoulder,
        paint,
      );
      paintLine(
        PoseLandmarkType.leftShoulder,
        PoseLandmarkType.leftHip,
        leftPaint,
      );
      paintLine(
        PoseLandmarkType.rightShoulder,
        PoseLandmarkType.rightHip,
        paint,
      );
      paintLine(PoseLandmarkType.leftHip, PoseLandmarkType.rightHip, paint);

      // Legs
      paintLine(PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee, leftPaint);
      paintLine(
        PoseLandmarkType.leftKnee,
        PoseLandmarkType.leftAnkle,
        leftPaint,
      );
      paintLine(PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee, paint);
      paintLine(PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle, paint);

      // Arms
      paintLine(
        PoseLandmarkType.leftShoulder,
        PoseLandmarkType.leftElbow,
        paint,
      );
      paintLine(PoseLandmarkType.leftElbow, PoseLandmarkType.leftWrist, paint);
      paintLine(
        PoseLandmarkType.rightShoulder,
        PoseLandmarkType.rightElbow,
        paint,
      );
      paintLine(
        PoseLandmarkType.rightElbow,
        PoseLandmarkType.rightWrist,
        paint,
      );
    }
  }

  @override
  @override
  bool shouldRepaint(covariant PosePainter oldDelegate) {
    return oldDelegate.poses != poses || oldDelegate.imageSize != imageSize;
  }
}
