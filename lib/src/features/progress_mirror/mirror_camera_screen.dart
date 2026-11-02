import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import 'mirror_data.dart';

/// What the camera hands back.
typedef MirrorShot = ({File file, MirrorPose pose});

/// The framed camera: a body guide that fixes distance (head on the top line,
/// feet on the bottom line), and last time's photo of the same pose laid over
/// the preview so the angle can be matched. It guides the SHOT only — it never
/// reads or judges the body.
class MirrorCameraScreen extends StatefulWidget {
  const MirrorCameraScreen({
    super.key,
    required this.initialPose,
    required this.lastByPose,
  });

  final MirrorPose initialPose;

  /// The newest earlier photo per pose, used as the ghost overlay.
  final Map<MirrorPose, MirrorPhoto> lastByPose;

  @override
  State<MirrorCameraScreen> createState() => _MirrorCameraScreenState();
}

class _MirrorCameraScreenState extends State<MirrorCameraScreen> {
  CameraController? _cam;
  List<CameraDescription> _cams = const [];
  CameraLensDirection _dir = CameraLensDirection.back;
  late MirrorPose _pose = widget.initialPose;
  bool _ghost = true;
  int _timer = 0; // 0 / 3 / 10 seconds
  int? _countdown;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      _cams = await availableCameras();
      if (_cams.isEmpty) {
        setState(() => _error = L.t('No camera on this device — pick a photo from your gallery', 'ما في كاميرا على هالجهاز — اختار صورة من المعرض'));
        return;
      }
      final desc = _cams.firstWhere((c) => c.lensDirection == _dir,
          orElse: () => _cams.first);
      final old = _cam;
      final c = CameraController(desc, ResolutionPreset.high, enableAudio: false);
      await c.initialize();
      await old?.dispose();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        _cam = c;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _error = L.t('Could not open the camera. Make sure the app is allowed to use it.', 'ما قدرنا نفتح الكاميرا. تأكد إنك سامح للتطبيق يستعملها.'));
      }
    }
  }

  @override
  void dispose() {
    _cam?.dispose();
    super.dispose();
  }

  Future<void> _flip() async {
    _dir = _dir == CameraLensDirection.back
        ? CameraLensDirection.front
        : CameraLensDirection.back;
    await _start();
  }

  Future<void> _shoot() async {
    final c = _cam;
    if (c == null || !c.value.isInitialized || _busy) return;
    setState(() => _busy = true);
    try {
      if (_timer > 0) {
        for (var s = _timer; s > 0; s--) {
          if (!mounted) return;
          setState(() => _countdown = s);
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        if (mounted) setState(() => _countdown = null);
      }
      final x = await c.takePicture();
      if (!mounted) return;
      Navigator.of(context).pop<MirrorShot>((file: File(x.path), pose: _pose));
    } catch (e) {
      if (mounted) setState(() => _error = L.t('The photo was not taken — try again', 'ما انأخذت الصورة، جرّب كمان مرة'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _gallery() async {
    final x = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (x == null || !mounted) return;
    Navigator.of(context).pop<MirrorShot>((file: File(x.path), pose: _pose));
  }

  @override
  Widget build(BuildContext context) {
    final last = widget.lastByPose[_pose];
    final c = _cam;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        if (c != null && c.value.isInitialized)
          Center(
            child: AspectRatio(
              aspectRatio: 1 / c.value.aspectRatio,
              child: Stack(fit: StackFit.expand, children: [
                CameraPreview(c),
                if (_ghost && last != null)
                  IgnorePointer(
                    child: Opacity(
                      opacity: 0.35,
                      child: FutureBuilder<String>(
                        future: mirrorImageUrl(last.storagePath),
                        builder: (_, s) => s.hasData
                            ? CachedNetworkImage(imageUrl: s.data!, fit: BoxFit.cover)
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
                const IgnorePointer(child: CustomPaint(painter: _GuidePainter())),
              ]),
            ),
          )
        else
          Center(
            child: _error != null
                ? Padding(
                    padding: EdgeInsets.all(8.w),
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontSize: 14.sp)),
                  )
                : const CircularProgressIndicator(color: Colors.white),
          ),

        if (_countdown != null)
          Center(
            child: Text('$_countdown',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 70.sp,
                    fontWeight: FontWeight.w900,
                    shadows: const [Shadow(blurRadius: 12)])),
          ),

        // ── Top bar ─────────────────────────────────────────────────────────
        SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
            child: Column(children: [
              Row(children: [
                _round(PhosphorIconsDuotone.x, () => Navigator.of(context).maybePop()),
                const Spacer(),
                _round(
                  _timer == 0 ? PhosphorIconsDuotone.timer : PhosphorIconsDuotone.timer,
                  () => setState(() => _timer = _timer == 0 ? 3 : (_timer == 3 ? 10 : 0)),
                  label: _timer == 0 ? null : L.t('${_timer}s', '$_timerث'),
                ),
                SizedBox(width: 2.w),
                if (last != null)
                  _round(
                    _ghost ? PhosphorIconsDuotone.stack : PhosphorIconsDuotone.stack,
                    () => setState(() => _ghost = !_ghost),
                  ),
                SizedBox(width: 2.w),
                if (_cams.length > 1)
                  _round(PhosphorIconsDuotone.cameraRotate, _flip),
              ]),
              SizedBox(height: 1.2.h),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  last != null && _ghost
                      ? L.t('Match your last photo · head on the top line, feet on the bottom', 'طابق جسمك مع صورتك الماضية · راسك عالخط الفوق ورجليك عالتحت')
                      : L.t('Head on the top line, feet on the bottom · same spot and light every week', 'راسك عالخط الفوق ورجليك عالخط التحت · نفس المكان والإضاءة كل أسبوع'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 12.5.sp),
                ),
              ),
            ]),
          ),
        ),

        // ── Bottom: pose + shutter ─────────────────────────────────────────
        Align(
          alignment: Alignment.bottomCenter,
          child: SafeArea(
            child: Padding(
              padding: EdgeInsets.only(bottom: 2.h),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final p in MirrorPose.values)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 1.w),
                        child: GestureDetector(
                          onTap: () => setState(() => _pose = p),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: 4.w, vertical: 0.9.h),
                            decoration: BoxDecoration(
                              color: _pose == p ? Hp.orange : Colors.black54,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(p.label,
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w800)),
                          ),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: 2.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _round(PhosphorIconsDuotone.images, _gallery),
                    GestureDetector(
                      onTap: _shoot,
                      child: Container(
                        width: 20.w,
                        height: 20.w,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 4),
                        ),
                        padding: const EdgeInsets.all(5),
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _busy ? Colors.white54 : Hp.orange,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 12.w),
                  ],
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _round(DuoIcon icon, VoidCallback onTap, {String? label}) => GestureDetector(
    onTap: onTap,
    child: Container(
      height: 12.w,
      constraints: BoxConstraints(minWidth: 12.w),
      padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 3.w),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        AppGlyph(icon, color: Colors.white, size: 18.sp),
        if (label != null) ...[
          SizedBox(width: 1.w),
          Text(label, style: TextStyle(color: Colors.white, fontSize: 12.5.sp)),
        ],
      ]),
    ),
  );
}

/// Head line, feet line, centre line and a soft body outline — the same frame
/// every week is what makes two photos comparable.
class _GuidePainter extends CustomPainter {
  const _GuidePainter();

  @override
  void paint(Canvas canvas, Size s) {
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.75)
      ..strokeWidth = 2;
    final soft = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final orange = Paint()
      ..color = Hp.orange
      ..strokeWidth = 3;

    final top = s.height * 0.10, bottom = s.height * 0.92, cx = s.width / 2;
    // Head and feet lines — these fix the distance.
    canvas.drawLine(Offset(s.width * 0.2, top), Offset(s.width * 0.8, top), orange);
    canvas.drawLine(Offset(s.width * 0.2, bottom), Offset(s.width * 0.8, bottom), orange);
    // Centre line — fixes left/right.
    for (var y = top; y < bottom; y += 14) {
      canvas.drawLine(Offset(cx, y), Offset(cx, y + 7), line);
    }
    // Body outline.
    final h = bottom - top;
    canvas.drawCircle(Offset(cx, top + h * 0.07), h * 0.065, soft);
    final torso = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: Offset(cx, top + h * 0.34), width: s.width * 0.34, height: h * 0.34),
      Radius.circular(s.width * 0.08),
    );
    canvas.drawRRect(torso, soft);
    canvas.drawLine(Offset(cx - s.width * 0.07, top + h * 0.52),
        Offset(cx - s.width * 0.08, bottom), soft);
    canvas.drawLine(Offset(cx + s.width * 0.07, top + h * 0.52),
        Offset(cx + s.width * 0.08, bottom), soft);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
