part of '../ai_coach_live_screen.dart';

extension _AicoachLiveScreenStateCalculateAngle on _AICoachLiveScreenState {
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

      unawaited(_cameraController!.startImageStream(_processCameraImage));
      _rebuild(() {});
    } catch (e) {
      // Previously unhandled: a denied camera permission, a device with no
      // camera, or any CameraException left this screen stuck on an
      // infinite loading spinner forever with zero feedback. Now shows a
      // real error state instead (see build() below).
      if (!mounted) return;
      _rebuild(() => _cameraError = e.toString());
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
          InputImageFormatValue.fromRawValue(image.format.raw as int) ??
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
        track.add(tMs, poses.isEmpty ? null : _AICoachLiveScreenState._pointsOf(poses.first));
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
        _rebuild(() {
          _poses = poses;
        });
      }
    } catch (e) {
      debugPrint('Error processing image: $e');
    } finally {
      _isBusy = false;
    }
  }

  Future<void> _toggleRecording() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return;
    }

    if (_isRecording) {
      await _stopRecordingAndAnalyze();
    } else {
      // The image stream keeps running: its poses are the recording.
      _rebuild(() {
        _track = PoseTrack();
        _keyFrames = KeyFrameBuffer();
        _isRecording = true;
        _recordingStartTime = DateTime.now();
      });

      // Auto-stop after _AICoachLiveScreenState._maxRecordSeconds.
      _autoStopTimer?.cancel();
      _autoStopTimer = Timer(const Duration(seconds: _AICoachLiveScreenState._maxRecordSeconds), () {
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

    _rebuild(() {
      _isRecording = false;
      _track = null;
      _keyFrames = null;
    });

    if (!mounted) return;
    unawaited(Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AICoachAnalyzingScreen(
          track: track,
          keyFrames: keyFrames,
          rotationDeg: rotation,
          exerciseName: _detectedExercise == 'Standing'
              ? widget.exerciseName
              : _detectedExercise,
        ),
      ),
    ));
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
    _rebuild(() {
      _cameraController = null;
      _poses = [];
      _torchOn = false;
      _cameraDirection = _cameraDirection == CameraLensDirection.front
          ? CameraLensDirection.back
          : CameraLensDirection.front;
    });

    // Now it's safe to stop the stream and dispose the OLD controller.
    try {
      if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (e) {
      logIgnoredError(e, 'calculate_angle.flipCamera');
    }
    try {
      await controller.dispose();
    } catch (e) {
      logIgnoredError(e, 'calculate_angle.flipCamera');
    }

    if (!mounted) return;
    await _initializeCamera();
    _isBusy = false;
  }

  /// Torch on the back camera (a front camera has no flash).
  Future<void> _toggleTorch() async {
    final controller = _cameraController;
    if (controller == null || _cameraDirection == CameraLensDirection.front) return;
    final next = !_torchOn;
    try {
      await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) _rebuild(() => _torchOn = next);
    } catch (e) {
      logIgnoredError(e, 'calculate_angle.toggleTorch');
    }
  }

  /// The detected exercise in the player's language. The English name is
  /// still what goes to the analysis.
  String _exerciseLabel(BuildContext context, String name) {
    const keys = {
      'Standing': 'form_ex_standing',
      'Squat': 'form_ex_squat',
      'Shoulder Press': 'form_ex_shoulder_press',
      'Deadlift': 'form_ex_deadlift',
    };
    final key = keys[name];
    return key == null ? name : key.tr(context);
  }

  /// Round white back button with the arrow that follows the reading
  /// direction, as on the other redesigned screens.
  Widget _backButton(BuildContext context, {double? size}) {
    final d = size ?? 12.w;
    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).backButtonTooltip,
      child: Container(
        width: d,
        height: d,
        decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: Hp.cardShadow),
        child: Material(
          color: Hp.surface,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).maybePop(),
            // AppGlyph mirrors arrowLeft in Arabic on its own.
            child: Center(child: AppGlyph(PhosphorIconsDuotone.arrowLeft, size: 16.sp, color: Hp.ink)),
          ),
        ),
      ),
    );
  }

  /// A full light page with a back button and centred content: the Pro lock
  /// and the camera error.
  Widget _lightPage(BuildContext context, {required List<Widget> children}) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 0),
                child: Align(alignment: AlignmentDirectional.centerStart, child: _backButton(context)),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
                    child: Container(
                      padding: EdgeInsets.fromLTRB(5.w, 3.5.h, 5.w, 2.6.h),
                      decoration: BoxDecoration(
                        color: Hp.surface,
                        borderRadius: BorderRadius.circular(6.w),
                        boxShadow: Hp.cardShadow,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: children,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bigIconTile(DuoIcon icon, Color color, Color bg) => Center(
        child: Container(
          width: 22.w,
          height: 22.w,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(7.w)),
          alignment: Alignment.center,
          child: AppGlyph(icon, size: 28.sp, color: color),
        ),
      );

  Widget _primaryButton({required DuoIcon? icon, required String label, required VoidCallback onTap}) {
    return Container(
      height: 6.4.h,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(4.w), boxShadow: Hp.orangeShadow),
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: Hp.orange,
          foregroundColor: Hp.onOrange,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              AppGlyph(icon, size: 15.sp, color: Hp.onOrange),
              SizedBox(width: 2.w),
            ],
            Text(label, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.onOrange)),
          ],
        ),
      ),
    );
  }

  Widget _secondaryButton({required String label, required VoidCallback onTap}) {
    return SizedBox(
      height: 6.2.h,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: Hp.orange,
          backgroundColor: Hp.orangeBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        ),
        child: Text(label, style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w800)),
      ),
    );
  }

  Widget _buildLockedScreen(BuildContext context) {
    return _lightPage(
      context,
      children: [
        _bigIconTile(PhosphorIconsDuotone.crown, Hp.orange, Hp.orangeBg),
        SizedBox(height: 2.4.h),
        Text(
          'form_pro_title'.tr(context),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink, letterSpacing: -0.3),
        ),
        SizedBox(height: 0.8.h),
        Text(
          'form_pro_desc'.tr(context),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.5),
        ),
        SizedBox(height: 2.8.h),
        _primaryButton(
          icon: PhosphorIconsDuotone.headset,
          label: 'form_pro_contact'.tr(context),
          onTap: () => Navigator.pushReplacement(
            context,
            MaterialPageRoute<void>(builder: (_) => const ContactDeveloperScreen()),
          ),
        ),
      ],
    );
  }

  Widget _buildCameraError(BuildContext context) {
    return _lightPage(
      context,
      children: [
        _bigIconTile(PhosphorIconsDuotone.videoCameraSlash, Hp.danger, Hp.dangerBg),
        SizedBox(height: 2.4.h),
        Text(
          'camera_unavailable_title'.tr(context),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink, letterSpacing: -0.3),
        ),
        SizedBox(height: 0.8.h),
        Text(
          'camera_unavailable_desc'.tr(context),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.5),
        ),
        SizedBox(height: 2.8.h),
        _primaryButton(
          icon: PhosphorIconsDuotone.arrowClockwise,
          label: 'retry'.tr(context),
          onTap: () {
            _rebuild(() => _cameraError = null);
            _initializeCamera();
          },
        ),
        SizedBox(height: 1.2.h),
        _secondaryButton(label: 'go_back'.tr(context), onTap: () => Navigator.pop(context)),
      ],
    );
  }

  Widget _statusPill(BuildContext context, bool goodForm) {
    final color = goodForm ? Hp.goodText : Hp.danger;
    final bg = goodForm ? Hp.goodBg : Hp.dangerBg;
    return Container(
      padding: EdgeInsetsDirectional.fromSTEB(1.5.w, 0.7.h, 4.w, 0.7.h),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(30),
        boxShadow: Hp.cardShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8.w,
            height: 8.w,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: AppGlyph(
              goodForm ? PhosphorIconsDuotone.check : PhosphorIconsDuotone.warning,
              color: color,
              size: 13.sp,
            ),
          ),
          SizedBox(width: 2.w),
          Text(
            (goodForm ? 'good_form' : 'fix_form').tr(context),
            style: TextStyle(color: color, fontSize: 13.sp, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  Widget _recPill(BuildContext context, int elapsed) {
    String mmss(int s) => '0:${s.toString().padLeft(2, '0')}';
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.3.h),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(30),
        boxShadow: Hp.cardShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 2.5.w,
            height: 2.5.w,
            decoration: const BoxDecoration(color: Hp.danger, shape: BoxShape.circle),
          ),
          SizedBox(width: 2.w),
          Text(
            'form_recording'.tr(context),
            style: TextStyle(color: Hp.ink, fontSize: 13.sp, fontWeight: FontWeight.w800),
          ),
          SizedBox(width: 2.w),
          // Digits read left to right in both languages.
          Text(
            '${mmss(elapsed)} / ${mmss(_AICoachLiveScreenState._maxRecordSeconds)}',
            textDirection: TextDirection.ltr,
            style: TextStyle(
              color: Hp.muted,
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _analysisCard(BuildContext context, bool goodForm, String feedbackKey) {
    final accent = goodForm ? Hp.orange : Hp.danger;
    final accentBg = goodForm ? Hp.orangeBg : Hp.dangerBg;
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Hp.surface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(6.w),
        boxShadow: Hp.cardShadow,
        border: goodForm ? null : Border.all(color: Hp.danger.withValues(alpha: 0.5), width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            width: 12.w,
            height: 12.w,
            decoration: BoxDecoration(color: accentBg, borderRadius: BorderRadius.circular(3.5.w)),
            alignment: Alignment.center,
            child: AppGlyph(
              goodForm ? PhosphorIconsDuotone.sparkle : PhosphorIconsDuotone.warning,
              color: accent,
              size: 17.sp,
            ),
          ),
          SizedBox(width: 3.5.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_exerciseLabel(context, _detectedExercise)} · ${'form_ai_analysis'.tr(context)}',
                  style: TextStyle(color: Hp.muted, fontSize: 11.5.sp, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 0.4.h),
                Text(
                  feedbackKey.tr(context),
                  style: TextStyle(
                    color: goodForm ? Hp.ink : Hp.danger,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _recordingHint(BuildContext context) {
    return Center(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
        decoration: BoxDecoration(
          color: Hp.surface.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(30),
          boxShadow: Hp.cardShadow,
        ),
        child: Text(
          'form_recording_hint'.tr(context),
          textAlign: TextAlign.center,
          style: TextStyle(color: Hp.ink, fontSize: 12.5.sp, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  Widget _roundControl({
    required DuoIcon icon,
    required String label,
    required VoidCallback? onTap,
    bool active = false,
  }) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Container(
          width: 13.w,
          height: 13.w,
          decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: Hp.cardShadow),
          child: Material(
            color: active ? Hp.orange : Hp.surface,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Center(child: AppGlyph(icon, size: 17.sp, color: active ? Hp.onOrange : Hp.ink)),
            ),
          ),
        ),
      ),
    );
  }

  /// Start / stop. A ring fills over the 15 s a set may run.
  Widget _recordButton(BuildContext context) {
    final d = 20.w;
    return Semantics(
      button: true,
      label: (_isRecording ? 'form_stop_analyze' : 'form_start_set').tr(context),
      child: GestureDetector(
        onTap: _toggleRecording,
        child: SizedBox(
          width: d,
          height: d,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: d,
                height: d,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Hp.surface,
                  boxShadow: Hp.cardShadow,
                ),
              ),
              if (_isRecording)
                TweenAnimationBuilder<double>(
                  key: ValueKey(_recordingStartTime),
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(seconds: _AICoachLiveScreenState._maxRecordSeconds),
                  builder: (_, v, _) => SizedBox(
                    width: d - 1.2.w,
                    height: d - 1.2.w,
                    child: CircularProgressIndicator(
                      value: v,
                      strokeWidth: 4,
                      color: Hp.orange,
                      backgroundColor: Hp.orangeBg,
                    ),
                  ),
                ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: _isRecording ? 7.w : 15.w,
                height: _isRecording ? 7.w : 15.w,
                decoration: BoxDecoration(
                  color: _isRecording ? Hp.danger : Hp.orange,
                  borderRadius: BorderRadius.circular(_isRecording ? 1.8.w : 7.5.w),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
