part of '../ai_coach_live_screen.dart';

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

  bool _torchOn = false;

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

  /// The form check's points from one ML Kit pose.
  static Map<String, PosePoint> _pointsOf(Pose pose) {
    return {
      for (final e in pose.landmarks.entries)
        if (kFormCheckPoints.contains(e.key.name))
          e.key.name: PosePoint(e.value.x, e.value.y, e.value.likelihood),
    };
  }

  @override
  void dispose() {
    _autoStopTimer?.cancel();
    _cameraController?.dispose();
    _poseDetector.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_locked) {
      return _buildLockedScreen(context);
    }
    if (_cameraError != null) {
      // Real error UI instead of an infinite spinner — see _initializeCamera().
      return _buildCameraError(context);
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
    String feedbackKey = 'form_fb_great';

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
            feedbackKey = 'form_fb_arching';
          }
        } else if (leftKneeAngle < 150) {
          _detectedExercise = 'Squat';
          if (leftKneeAngle < 70) {
            goodForm = false;
            feedbackKey = 'form_fb_too_deep';
          } else if (backAngle < 130) {
            goodForm = false;
            feedbackKey = 'form_fb_leaning';
          }
        } else if (leftWrist.y > leftHip.y + 20 && backAngle < 150) {
          _detectedExercise = 'Deadlift';
        } else {
          _detectedExercise = 'Standing';
          feedbackKey = 'form_fb_ready';
        }
      }
    }

    final kneeColor = goodForm ? Hp.goodText : Hp.danger;
    final elapsed = _isRecording && _recordingStartTime != null
        ? DateTime.now().difference(_recordingStartTime!).inSeconds.clamp(0, _maxRecordSeconds)
        : 0;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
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

            // Soft shade at the top and bottom so the white cards and the
            // status bar keep their edge on a bright picture.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Hp.ink.withValues(alpha: 0.35),
                        Colors.transparent,
                        Colors.transparent,
                        Hp.ink.withValues(alpha: 0.40),
                      ],
                      stops: const [0, 0.22, 0.62, 1],
                    ),
                  ),
                ),
              ),
            ),

            Positioned.fill(
             child: SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 2.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top bar: back, then the live status.
                    Row(
                      children: [
                        _backButton(context),
                        const Spacer(),
                        if (_isRecording)
                          _recPill(context, elapsed)
                        else
                          _statusPill(context, goodForm),
                      ],
                    ),

                    // Live angles (hidden while recording to keep the view clear)
                    if (!_isRecording) ...[
                      SizedBox(height: 1.6.h),
                      Row(
                        children: [
                          Expanded(child: _buildAngleBox('form_angle_knee_l'.tr(context), leftKneeAngle, kneeColor)),
                          SizedBox(width: 2.5.w),
                          Expanded(child: _buildAngleBox('form_angle_knee_r'.tr(context), rightKneeAngle, kneeColor)),
                          SizedBox(width: 2.5.w),
                          Expanded(
                            child: _buildAngleBox(
                              'form_angle_back'.tr(context),
                              backAngle,
                              backAngle < 130 ? Hp.danger : Hp.goodText,
                            ),
                          ),
                        ],
                      ),
                    ],

                    const Spacer(),

                    // AI card
                    if (!_isRecording)
                      _analysisCard(context, goodForm, feedbackKey)
                    else
                      _recordingHint(context),
                    SizedBox(height: 2.4.h),

                    // Controls
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _roundControl(
                          icon: PhosphorIconsDuotone.cameraRotate,
                          label: 'form_flip_camera'.tr(context),
                          onTap: _isRecording ? null : _flipCamera,
                        ),
                        SizedBox(width: 8.w),
                        _recordButton(context),
                        SizedBox(width: 8.w),
                        _roundControl(
                          icon: _torchOn ? PhosphorIconsDuotone.lightning : PhosphorIconsDuotone.lightningSlash,
                          label: 'form_torch'.tr(context),
                          active: _torchOn,
                          onTap: _cameraDirection == CameraLensDirection.front ? null : _toggleTorch,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
             ),
            ),
          ],
        ),
      ),
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
