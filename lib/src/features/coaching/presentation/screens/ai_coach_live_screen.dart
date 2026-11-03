import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../feedback/presentation/contact_developer_screen.dart';
import '../../services/form_keyframes.dart';
import '../../services/pose_track.dart';
import 'ai_coach_analyzing_screen.dart';

class AICoachLiveScreen extends ConsumerStatefulWidget {
  final String exerciseName;
  const AICoachLiveScreen({super.key, this.exerciseName = 'Squat'});

  @override
  ConsumerState<AICoachLiveScreen> createState() => _AICoachLiveScreenState();
}

class _AICoachLiveScreenState extends ConsumerState<AICoachLiveScreen> {
  CameraController? _cameraController;
  final PoseDetector _poseDetector = PoseDetector(
    options: PoseDetectorOptions(),
  );
  bool _isBusy = false;
  List<Pose> _poses = [];
  bool _isRecording = false;
  String _detectedExercise = 'Standing';
  DateTime? _recordingStartTime;
  // No video is recorded: during a set the screen keeps the body points ML
  // Kit already finds for the live skeleton, and the AI reads their angles
  // as text (pose_track.dart). That is a few hundred tokens where a clip
  // cost thousands, so a set can run long enough for several reps.
  Timer? _autoStopTimer;
  static const int _maxRecordSeconds = 15;
  PoseTrack? _track;
  // A small grey frame every 0.2 s: the key moments are picked from these
  // once the reps are known (form_keyframes.dart).
  KeyFrameBuffer? _keyFrames;
  CameraLensDirection _cameraDirection = CameraLensDirection.front;
  // Set on any camera init failure (no camera on device, permission denied,
  // CameraException, etc.) — previously unhandled, which left the screen
  // stuck on an infinite spinner forever with no feedback (or crashed on
  // `cameras.first` if availableCameras() came back empty).
  String? _cameraError;
  // Pro gate. Now reads proFeatureProvider rather than the user document
  // directly: the flag can also come from the gym, and the same answer has to
  // serve ai_tracking_screen, the food scanner and three hub cards.
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    _locked = !ref.read(proFeatureProvider(ProFeature.formCheck));
    if (!_locked) _initializeCamera();
  }

  double _calculateAngle(
    PoseLandmark? first,
    PoseLandmark? middle,
    PoseLandmark? last,
  ) {
    if (first == null || middle == null || last == null) return 180.0;
    double result =
        math.atan2(last.y - middle.y, last.x - middle.x) -
        math.atan2(first.y - middle.y, first.x - middle.x);
    result = result.abs() * 180.0 / math.pi;
    if (result > 180.0) result = 360.0 - result;
    return result;
  }

  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        // Guards the `cameras.first` fallback below — on a device with no
        // camera (or one that failed to enumerate any), that would have
        // thrown a StateError instead of showing a real error message.
        throw CameraException('noCamerasAvailable', 'No cameras found on this device');
      }
      final targetCamera = cameras.firstWhere(
        (c) => c.lensDirection == _cameraDirection,
        orElse: () => cameras.first,
      );

      _cameraController = CameraController(
        targetCamera,
        ResolutionPreset.medium, // high is overkill for ML Kit and strains lower-end devices
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );

      await _cameraController!.initialize();
      if (!mounted) return;

      _cameraController!.startImageStream(_processCameraImage);
      setState(() {});
    } catch (e) {
      // Previously unhandled: a denied camera permission, a device with no
      // camera, or any CameraException left this screen stuck on an
      // infinite loading spinner forever with zero feedback. Now shows a
      // real error state instead (see build() below).
      if (!mounted) return;
      setState(() => _cameraError = e.toString());
    }
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_isBusy) return;
    // Capture the controller locally and bail if it's gone/not ready — a frame
    // can still arrive mid-flip after the controller was disposed/nulled.
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    _isBusy = true;

    try {
      final WriteBuffer allBytes = WriteBuffer();
      for (final Plane plane in image.planes) {
        allBytes.putUint8List(plane.bytes);
      }
      final bytes = allBytes.done().buffer.asUint8List();

      final Size imageSize = Size(
        image.width.toDouble(),
        image.height.toDouble(),
      );
      final camera = controller.description;
      final imageRotation =
          InputImageRotationValue.fromRawValue(camera.sensorOrientation) ??
          InputImageRotation.rotation0deg;
      final inputImageFormat =
          InputImageFormatValue.fromRawValue(image.format.raw) ??
          InputImageFormat.nv21;

      final inputImageData = InputImageMetadata(
        size: imageSize,
        rotation: imageRotation,
        format: inputImageFormat,
        bytesPerRow: image.planes[0].bytesPerRow,
      );

      final inputImage = InputImage.fromBytes(
        bytes: bytes,
        metadata: inputImageData,
      );
      final poses = await _poseDetector.processImage(inputImage);

      final track = _track;
      final start = _recordingStartTime;
      if (_isRecording && track != null && start != null) {
        final tMs = DateTime.now().difference(start).inMilliseconds;
        track.add(tMs, poses.isEmpty ? null : _pointsOf(poses.first));
        final keyFrames = _keyFrames;
        if (keyFrames != null && poses.isNotEmpty && keyFrames.wants(tMs)) {
          final plane = image.planes.first;
          keyFrames.add(KeyFrame.fromPlane(
            tMs: tMs,
            bytes: plane.bytes,
            width: image.width,
            height: image.height,
            rowStride: plane.bytesPerRow,
            bgra: inputImageFormat == InputImageFormat.bgra8888,
          ));
        }
      }

      if (mounted) {
        setState(() {
          _poses = poses;
        });
      }
    } catch (e) {
      debugPrint('Error processing image: $e');
    } finally {
      _isBusy = false;
    }
  }

  /// The form check's points from one ML Kit pose.
  static Map<String, PosePoint> _pointsOf(Pose pose) {
    return {
      for (final e in pose.landmarks.entries)
        if (kFormCheckPoints.contains(e.key.name))
          e.key.name: PosePoint(e.value.x, e.value.y, e.value.likelihood),
    };
  }

  Future<void> _toggleRecording() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return;
    }

    if (_isRecording) {
      await _stopRecordingAndAnalyze();
    } else {
      // The image stream keeps running: its poses are the recording.
      setState(() {
        _track = PoseTrack();
        _keyFrames = KeyFrameBuffer();
        _isRecording = true;
        _recordingStartTime = DateTime.now();
      });

      // Auto-stop after _maxRecordSeconds.
      _autoStopTimer?.cancel();
      _autoStopTimer = Timer(const Duration(seconds: _maxRecordSeconds), () {
        if (_isRecording) _stopRecordingAndAnalyze();
      });
    }
  }

  Future<void> _stopRecordingAndAnalyze() async {
    _autoStopTimer?.cancel();
    final track = _track;
    final keyFrames = _keyFrames;
    if (!_isRecording || track == null) return;
    final rotation = _cameraController?.description.sensorOrientation ?? 0;

    setState(() {
      _isRecording = false;
      _track = null;
      _keyFrames = null;
    });

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => AICoachAnalyzingScreen(
          track: track,
          keyFrames: keyFrames,
          rotationDeg: rotation,
          exerciseName: _detectedExercise == 'Standing'
              ? widget.exerciseName
              : _detectedExercise,
        ),
      ),
    );
  }

  Future<void> _flipCamera() async {
    final controller = _cameraController;
    if (_isRecording || controller == null) return;

    // Block frame processing while we tear the camera down and rebuild it.
    _isBusy = true;

    // Detach the controller from the tree FIRST (null + rebuild) so build()
    // shows the loader and never calls CameraPreview/buildPreview() on the
    // controller we're about to dispose — that was the "buildPreview() was
    // called on a disposed CameraController" crash on flip.
    if (!mounted) return;
    setState(() {
      _cameraController = null;
      _poses = [];
      _cameraDirection = _cameraDirection == CameraLensDirection.front
          ? CameraLensDirection.back
          : CameraLensDirection.front;
    });

    // Now it's safe to stop the stream and dispose the OLD controller.
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (_) {}
    try {
      await controller.dispose();
    } catch (_) {}

    if (!mounted) return;
    await _initializeCamera();
    _isBusy = false;
  }

  @override
  void dispose() {
    _autoStopTimer?.cancel();
    _cameraController?.dispose();
    _poseDetector.close();
    super.dispose();
  }

  Widget _buildLockedScreen(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      backgroundColor: const Color(0xFF1C1C1E),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const AppGlyph(PhosphorIconsDuotone.x, color: Colors.white),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 8.w),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 22.w,
                height: 22.w,
                decoration: BoxDecoration(
                  color: const Color(0xFF34C759).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: AppGlyph(PhosphorIconsDuotone.crown,
                    color: const Color(0xFF34C759), size: 12.w),
              ),
              SizedBox(height: 3.h),
              Text(
                isAr ? 'ميزة Pro' : 'Pro feature',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 24.sp,
                    fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 1.5.h),
              Text(
                isAr
                    ? 'تحليل الحركة بالكاميرا بالذكاء الاصطناعي ميزة Pro. تواصل مع المطوّر لتفعيلها لحسابك.'
                    : 'AI camera form-analysis is a Pro feature. Contact the developer to enable it on your account.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Colors.white70, fontSize: 14.sp, height: 1.5),
              ),
              SizedBox(height: 4.h),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const ContactDeveloperScreen()),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF34C759),
                    padding: EdgeInsets.symmetric(vertical: 1.8.h),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3.w)),
                  ),
                  icon: const AppGlyph(PhosphorIconsDuotone.headset,
                      color: Colors.white),
                  label: Text(
                    isAr ? 'تواصل مع المطوّر' : 'Contact the developer',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              SizedBox(height: 1.h),
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text(
                  isAr ? 'رجوع' : 'Back',
                  style: TextStyle(color: Colors.white54, fontSize: 14.sp),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_locked) {
      return _buildLockedScreen(context);
    }
    if (_cameraError != null) {
      // Real error UI instead of an infinite spinner — see _initializeCamera().
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(8.w),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppGlyph(PhosphorIconsDuotone.videoCameraSlash, color: Colors.white54, size: 15.w),
                SizedBox(height: 3.h),
                Text(
                  'camera_unavailable_title'.tr(context),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 19.sp, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 1.5.h),
                Text(
                  'camera_unavailable_desc'.tr(context),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, fontSize: 14.sp, height: 1.5),
                ),
                SizedBox(height: 4.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.white38),
                      ),
                      child: Text('go_back'.tr(context), style: const TextStyle(color: Colors.white70)),
                    ),
                    SizedBox(width: 3.w),
                    ElevatedButton(
                      onPressed: () {
                        setState(() => _cameraError = null);
                        _initializeCamera();
                      },
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                      child: Text('retry'.tr(context)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }

    // Determine form status based on poses using real math
    bool goodForm = true;
    double leftKneeAngle = 180;
    double rightKneeAngle = 180;
    double backAngle = 180;
    String feedbackMsg = 'Great form, keep going!';

    if (_poses.isNotEmpty) {
      final pose = _poses.first;

      leftKneeAngle = _calculateAngle(
        pose.landmarks[PoseLandmarkType.leftHip],
        pose.landmarks[PoseLandmarkType.leftKnee],
        pose.landmarks[PoseLandmarkType.leftAnkle],
      );
      rightKneeAngle = _calculateAngle(
        pose.landmarks[PoseLandmarkType.rightHip],
        pose.landmarks[PoseLandmarkType.rightKnee],
        pose.landmarks[PoseLandmarkType.rightAnkle],
      );

      final leftShoulder = pose.landmarks[PoseLandmarkType.leftShoulder];
      final leftHip = pose.landmarks[PoseLandmarkType.leftHip];
      final leftWrist = pose.landmarks[PoseLandmarkType.leftWrist];

      if (leftShoulder != null && leftHip != null) {
        // Calculate back angle relative to vertical (vertical y-axis)
        double dx = (leftShoulder.x - leftHip.x).abs();
        double dy = (leftShoulder.y - leftHip.y).abs();
        backAngle = 180 - (math.atan2(dx, dy) * 180.0 / math.pi);
      }

      if (leftWrist != null && leftShoulder != null && leftHip != null) {
        if (leftWrist.y < leftShoulder.y - 20) {
          _detectedExercise = 'Shoulder Press';
          if (backAngle < 160) {
            goodForm = false;
            feedbackMsg = 'Arching back too much! Keep core tight.';
          }
        } else if (leftKneeAngle < 150) {
          _detectedExercise = 'Squat';
          if (leftKneeAngle < 70) {
            goodForm = false;
            feedbackMsg = 'Going too deep! Watch your knees.';
          } else if (backAngle < 130) {
            goodForm = false;
            feedbackMsg = 'Leaning forward too much! Keep chest up.';
          }
        } else if (leftWrist.y > leftHip.y + 20 && backAngle < 150) {
          _detectedExercise = 'Deadlift';
        } else {
          _detectedExercise = 'Standing';
          feedbackMsg = 'Ready for the next rep.';
        }
      }
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Camera Preview & Painter
          SizedBox.expand(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: _cameraController!.value.previewSize!.height,
                height: _cameraController!.value.previewSize!.width,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CameraPreview(_cameraController!),
                    if (_poses.isNotEmpty)
                      CustomPaint(
                        painter: PosePainter(
                          _poses,
                          _cameraController!.value.previewSize!,
                          goodForm,
                          _cameraDirection == CameraLensDirection.front,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          // Top Bar
          PositionedDirectional(
            top: 6.h,
            start: 4.w,
            end: 4.w,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 10.w,
                    height: 10.w,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(PhosphorIconsDuotone.x, color: Colors.white, size: 16.sp),
                  ),
                ),
                if (_isRecording)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 4.w,
                      vertical: 1.5.h,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(3.w),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 2.5.w,
                          height: 2.5.w,
                          decoration: const BoxDecoration(
                            color: Color(0xFFFF3B30),
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: 2.w),
                        Text(
                          'rec'.tr(context),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 4.w,
                      vertical: 1.5.h,
                    ),
                    decoration: BoxDecoration(
                      color: goodForm
                          ? const Color(0xFF34C759).withValues(alpha: 0.9)
                          : const Color(0xFFFF3B30).withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(3.w),
                    ),
                    child: Row(
                      children: [
                        AppGlyph(
                          goodForm ? PhosphorIconsDuotone.check : PhosphorIconsDuotone.warning,
                          color: Colors.white,
                          size: 16.sp,
                        ),
                        SizedBox(width: 1.5.w),
                        Text(
                          (goodForm ? 'good_form' : 'fix_form')
                              .tr(context)
                              .toUpperCase(),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),

          // Live Angles (Only show when NOT recording to avoid clutter)
          if (!_isRecording)
            PositionedDirectional(
              top: 15.h,
              start: 4.w,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildAngleBox(
                    'KNEE L',
                    '${leftKneeAngle.toInt()}°',
                    goodForm
                        ? const Color(0xFF34C759)
                        : const Color(0xFFFF3B30),
                  ),
                  SizedBox(height: 1.5.h),
                  _buildAngleBox(
                    'KNEE R',
                    '${rightKneeAngle.toInt()}°',
                    goodForm
                        ? const Color(0xFF34C759)
                        : const Color(0xFFFF3B30),
                  ),
                  SizedBox(height: 1.5.h),
                  _buildAngleBox(
                    'BACK',
                    '${backAngle.toInt()}°',
                    backAngle < 130
                        ? const Color(0xFFFF3B30)
                        : const Color(0xFF34C759),
                  ),
                ],
              ),
            ),

          // Bottom Info
          if (!_isRecording)
            PositionedDirectional(
              bottom: 14.h,
              start: 4.w,
              end: 4.w,
              child: Container(
                padding: EdgeInsets.all(5.w),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(4.w),
                  border: Border.all(
                    color: goodForm
                        ? Colors.transparent
                        : const Color(0xFFFF3B30).withValues(alpha: 0.8),
                    width: 2,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.robot,
                          color: const Color(0xFF007AFF),
                          size: 18.sp,
                        ),
                        SizedBox(width: 2.w),
                        Text(
                          '$_detectedExercise — AI Analysis',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 1.h),
                    Text(
                      feedbackMsg,
                      style: TextStyle(
                        color: goodForm
                            ? Colors.white.withValues(alpha: 0.9)
                            : const Color(0xFFFF3B30),
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Controls
          PositionedDirectional(
            bottom: 4.h,
            start: 0,
            end: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GestureDetector(
                  onTap: _flipCamera,
                  child: Container(
                    width: 12.w,
                    height: 12.w,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const AppGlyph(PhosphorIconsDuotone.cameraRotate, color: Colors.white),
                  ),
                ),
                SizedBox(width: 6.w),
                GestureDetector(
                  onTap: _toggleRecording,
                  child: Container(
                    width: 18.w,
                    height: 18.w,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.4),
                        width: 3,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Container(
                      width: _isRecording ? 8.w : 14.w,
                      height: _isRecording ? 8.w : 14.w,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF3B30),
                        borderRadius: BorderRadius.circular(
                          _isRecording ? 2.w : 7.w,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 6.w),
                Container(
                  width: 12.w,
                  height: 12.w,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const AppGlyph(PhosphorIconsDuotone.lightningSlash, color: Colors.white),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAngleBox(String label, String value, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(2.w),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 0.2.h),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 16.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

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
          ? const Color(0xFF34C759).withValues(alpha: 0.9)
          : const Color(0xFFFF9500).withValues(alpha: 0.9);

    final leftPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..color = goodForm
          ? const Color(0xFF34C759).withValues(alpha: 0.9)
          : const Color(0xFFFF3B30).withValues(alpha: 0.9);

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
