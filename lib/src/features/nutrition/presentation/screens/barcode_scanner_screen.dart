import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:image_picker/image_picker.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../domain/models/food_model.dart';
import '../../services/ai_food_service.dart';
import '../../services/barcode_food_service.dart';

/// Camera barcode scanner. Scans a product barcode, looks it up on Open Food
/// Facts, and pops with the resulting [FoodModel] (or null if cancelled /
/// not found). The caller opens the food detail screen with the result.
///
/// Uses ML Kit's barcode scanner over a live camera feed (same camera →
/// InputImage pipeline as the AI form-check screen), so it shares the exact
/// same GoogleMLKit version as pose detection and doesn't clash on iOS.
class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({super.key});

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  CameraController? _cameraController;
  final BarcodeScanner _barcodeScanner = BarcodeScanner(
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upca,
      BarcodeFormat.upce,
      BarcodeFormat.code128,
    ],
  );

  bool _isBusy = false; // a frame is currently being processed
  bool _scanning = true; // gate: process frames only while true
  bool _torchOn = false;
  String? _cameraError; // set on any camera init failure → error UI

  bool _handling = false;
  String? _status;

  // Only surface the "not found → add it yourself" panel after a few failed
  // reads, so a single misread while positioning the camera doesn't interrupt.
  static const int _failThreshold = 3;
  int _failCount = 0;
  String? _notFoundCode; // set → the not-found panel is shown

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException(
            'noCamerasAvailable', 'No cameras found on this device');
      }
      final targetCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      _cameraController = CameraController(
        targetCamera,
        ResolutionPreset.high, // barcodes need a bit more detail than pose
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );

      await _cameraController!.initialize();
      if (!mounted) return;

      await _cameraController!.startImageStream(_processCameraImage);
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      setState(() => _cameraError = e.toString());
    }
  }

  InputImage? _inputImageFromCameraImage(CameraImage image) {
    final WriteBuffer allBytes = WriteBuffer();
    for (final Plane plane in image.planes) {
      allBytes.putUint8List(plane.bytes);
    }
    final bytes = allBytes.done().buffer.asUint8List();

    final camera = _cameraController!.description;
    final rotation =
        InputImageRotationValue.fromRawValue(camera.sensorOrientation) ??
            InputImageRotation.rotation0deg;
    final format = InputImageFormatValue.fromRawValue(image.format.raw as int) ??
        (Platform.isAndroid
            ? InputImageFormat.nv21
            : InputImageFormat.bgra8888);

    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.planes[0].bytesPerRow,
      ),
    );
  }

  Future<void> _processCameraImage(CameraImage image) async {
    if (_isBusy || !_scanning || _handling || _notFoundCode != null) return;
    _isBusy = true;
    try {
      final inputImage = _inputImageFromCameraImage(image);
      if (inputImage == null) return;
      final barcodes = await _barcodeScanner.processImage(inputImage);
      String? raw;
      for (final b in barcodes) {
        final v = b.rawValue;
        if (v != null && v.trim().isNotEmpty) {
          raw = v.trim();
          break;
        }
      }
      if (raw != null) await _handleCode(raw);
    } catch (e) {
      debugPrint('Barcode scan error: $e');
    } finally {
      _isBusy = false;
    }
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    _barcodeScanner.close();
    super.dispose();
  }

  Future<void> _handleCode(String raw) async {
    if (_handling || _notFoundCode != null) return;

    setState(() {
      _handling = true;
      _scanning = false; // pause processing while we look up
      _status = 'barcode_looking_up'.tr(context);
    });

    final food = await BarcodeFoodService.lookup(raw);
    if (!mounted) return;

    if (food != null) {
      Navigator.pop(context, food);
      return;
    }

    _failCount++;
    if (_failCount < _failThreshold) {
      // Keep trying a couple more times before offering manual entry.
      setState(() {
        _status = 'barcode_not_found_retry'.tr(context);
        _handling = false;
        _scanning = true;
      });
      return;
    }

    // Repeated failures → show the "not found" panel with clear choices.
    setState(() {
      _notFoundCode = raw;
      _handling = false;
    });
  }

  Future<void> _openManual() async {
    final code = _notFoundCode;
    if (code == null) return;
    final manual = await _manualEntrySheet(code);
    if (!mounted) return;
    if (manual != null) {
      Navigator.pop(context, manual);
      return;
    }
    // Cancelled → keep the panel so they can retry or try again.
  }

  Future<void> _resumeScanning() async {
    setState(() {
      _notFoundCode = null;
      _failCount = 0;
      _scanning = true;
      _status = 'barcode_hint'.tr(context);
    });
  }

  Future<void> _toggleTorch() async {
    final c = _cameraController;
    if (c == null || !c.value.isInitialized) return;
    _torchOn = !_torchOn;
    try {
      await c.setFlashMode(_torchOn ? FlashMode.torch : FlashMode.off);
    } catch (caught) {
      logIgnoredError(caught, 'nutrition.barcode_scanner_screen');
      _torchOn = false;
    }
    if (mounted) setState(() {});
  }

  Future<FoodModel?> _manualEntrySheet(String code) async {
    final nameCtrl = TextEditingController();
    final calCtrl = TextEditingController();
    final proCtrl = TextEditingController();
    final carbCtrl = TextEditingController();
    final fatCtrl = TextEditingController();
    bool saving = false;
    // Which source produced the values shown: 'manual' | 'ai'. Purely to tell
    // the user (and tag the saved item) whether they typed it or the AI read it.
    String source = 'manual';

    return showModalBottomSheet<FoodModel?>(
      context: context,
      isScrollControlled: true,
      // Keeps the sheet clear of the status bar AND the Android system nav
      // bar (the back/home/recents buttons) so nothing is hidden behind them.
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(builder: (sheetCtx, setSheet) {
          Widget field(TextEditingController c, String label, bool number) =>
              Padding(
                padding: EdgeInsets.only(bottom: 1.4.h),
                child: TextField(
                  controller: c,
                  keyboardType: number
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
                  decoration: InputDecoration(
                    labelText: label,
                    filled: true,
                    fillColor: Ax.fill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(3.w),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              );

          return Padding(
            padding: EdgeInsets.only(
              left: 5.w,
              right: 5.w,
              top: 3.h,
              // Bottom = keyboard height + Android nav-bar height + margin, so
              // the Save button always sits ABOVE the system buttons.
              bottom: MediaQuery.of(sheetCtx).viewInsets.bottom +
                  MediaQuery.of(sheetCtx).viewPadding.bottom +
                  3.h,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetCtx).size.height * 0.85,
              ),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                Text(
                  'barcode_manual_title'.tr(sheetCtx),
                  style: TextStyle(
                      fontSize: 16.sp, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 0.6.h),
                Text(
                  '${'barcode_code_label'.tr(sheetCtx)}: $code',
                  style: TextStyle(
                      fontSize: 12.5.sp, color: Ax.muted),
                ),
                SizedBox(height: 1.h),
                // Source badge — tells the user where the values came from.
                Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.5.h),
                  decoration: BoxDecoration(
                    color: (source == 'ai'
                            ? Ax.blueText
                            : Ax.muted)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Text(
                    (source == 'ai'
                            ? 'barcode_src_ai'
                            : 'barcode_src_manual')
                        .tr(sheetCtx),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: source == 'ai'
                          ? Ax.blueText
                          : Ax.muted,
                    ),
                  ),
                ),
                SizedBox(height: 2.h),
                // AI: read the printed nutrition label with the camera and
                // auto-fill the fields below.
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: saving
                        ? null
                        : () async {
                            setSheet(() => saving = true);
                            final picked = await ImagePicker().pickImage(
                              source: ImageSource.camera,
                              imageQuality: 70,
                              // A label is readable at 1280px; the full
                              // camera frame was several MB of base64 sent
                              // to the AI for nothing.
                              maxWidth: 1280,
                            );
                            if (picked == null) {
                              setSheet(() => saving = false);
                              return;
                            }
                            try {
                              final bytes = await picked.readAsBytes();
                              if (!sheetCtx.mounted) return;
                              final lang = Localizations.localeOf(sheetCtx)
                                  .languageCode;
                              final res = await AIFoodService()
                                  .readNutritionLabel(bytes,
                                      languageCode: lang);
                              if (res != null && res['error'] == null) {
                                nameCtrl.text =
                                    '${res['name'] ?? nameCtrl.text}';
                                calCtrl.text = '${res['calories'] ?? ''}';
                                proCtrl.text = '${res['protein'] ?? ''}';
                                carbCtrl.text = '${res['carbs'] ?? ''}';
                                fatCtrl.text = '${res['fat'] ?? ''}';
                                source = 'ai';
                              } else if (sheetCtx.mounted) {
                                ScaffoldMessenger.of(sheetCtx).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          'barcode_label_unreadable'
                                              .tr(sheetCtx))),
                                );
                              }
                            } catch (caught) {
                              logIgnoredError(caught, 'nutrition.barcode_scanner_screen');
                              if (sheetCtx.mounted) {
                                ScaffoldMessenger.of(sheetCtx).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          'barcode_label_unreadable'
                                              .tr(sheetCtx))),
                                );
                              }
                            }
                            setSheet(() => saving = false);
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Ax.blueText,
                      side: const BorderSide(color: Ax.blueText),
                      padding: EdgeInsets.symmetric(vertical: 1.5.h),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w)),
                    ),
                    icon: const AppGlyph(PhosphorIconsDuotone.sparkle, size: 18),
                    label: Text(
                      'barcode_read_label'.tr(sheetCtx),
                      style: TextStyle(
                          fontSize: 12.5.sp, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                SizedBox(height: 2.h),
                field(nameCtrl, 'barcode_field_name'.tr(sheetCtx), false),
                field(calCtrl, 'barcode_field_calories'.tr(sheetCtx), true),
                field(proCtrl, 'barcode_field_protein'.tr(sheetCtx), true),
                field(carbCtrl, 'barcode_field_carbs'.tr(sheetCtx), true),
                field(fatCtrl, 'barcode_field_fat'.tr(sheetCtx), true),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 1.5.h),
                // Save button — pinned below the scroll area so it's always
                // visible no matter how tall the form gets.
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: saving
                        ? null
                        : () async {
                            final name = nameCtrl.text.trim();
                            final cal = double.tryParse(calCtrl.text.trim());
                            if (name.isEmpty || cal == null) {
                              ScaffoldMessenger.of(sheetCtx).showSnackBar(
                                SnackBar(
                                    content: Text(
                                        'barcode_manual_need'.tr(sheetCtx))),
                              );
                              return;
                            }
                            setSheet(() => saving = true);
                            final food = await BarcodeFoodService.saveManual(
                              code: code,
                              name: name,
                              nameAr: name,
                              calories: cal,
                              protein:
                                  double.tryParse(proCtrl.text.trim()) ?? 0,
                              carbs:
                                  double.tryParse(carbCtrl.text.trim()) ?? 0,
                              fat: double.tryParse(fatCtrl.text.trim()) ?? 0,
                            );
                            if (sheetCtx.mounted) {
                              Navigator.pop(sheetCtx, food);
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Ax.orange,
                      foregroundColor: Ax.onOrange,
                      padding: EdgeInsets.symmetric(vertical: 1.7.h),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w)),
                    ),
                    child: saving
                        ? const CircularProgressIndicator(color: Ax.onOrange)
                        : Text('barcode_manual_save'.tr(sheetCtx),
                            style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
            ),
          );
        });
      },
    );
  }

  Widget _buildCameraLayer() {
    if (_cameraError != null) {
      return Positioned.fill(
        child: Container(
          color: Colors.black,
          padding: EdgeInsets.all(8.w),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppGlyph(PhosphorIconsDuotone.videoCameraSlash,
                  color: Colors.white54, size: 15.w),
              SizedBox(height: 3.h),
              Text(
                'camera_unavailable_title'.tr(context),
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 19.sp,
                    fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 1.5.h),
              Text(
                'camera_unavailable_desc'.tr(context),
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Colors.white54, fontSize: 14.sp, height: 1.5),
              ),
              SizedBox(height: 4.h),
              ElevatedButton(
                onPressed: () {
                  setState(() => _cameraError = null);
                  _initializeCamera();
                },
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black),
                child: Text('retry'.tr(context)),
              ),
            ],
          ),
        ),
      );
    }

    final c = _cameraController;
    if (c == null || !c.value.isInitialized || c.value.previewSize == null) {
      return const Positioned.fill(
        child: ColoredBox(
          color: Colors.black,
          child: Center(child: CircularProgressIndicator(color: Colors.white)),
        ),
      );
    }

    // Full-bleed camera: size the preview so it always COVERS the whole screen
    // (cropping the excess) instead of leaving black bars. We compute the exact
    // cover box from the preview's real aspect ratio and force it with an
    // OverflowBox so it can spill past the screen edges, then clip.
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final pw = c.value.previewSize!.width;
          final ph = c.value.previewSize!.height;
          // Displayed (portrait) aspect = short side / long side (width/height).
          final displayAspect = pw < ph ? pw / ph : ph / pw;

          final screenW = constraints.maxWidth;
          final screenH = constraints.maxHeight;

          // Start by matching width; if that doesn't cover the height, match
          // height instead. Either way the box fully covers the screen.
          double boxW = screenW;
          double boxH = screenW / displayAspect;
          if (boxH < screenH) {
            boxH = screenH;
            boxW = screenH * displayAspect;
          }

          return ClipRect(
            child: OverflowBox(
              minWidth: boxW,
              maxWidth: boxW,
              minHeight: boxH,
              maxHeight: boxH,
              child: CameraPreview(c),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          'barcode_title'.tr(context),
          style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 16.sp),
        ),
        actions: [
          IconButton(
            icon: AppGlyph(
              _torchOn ? PhosphorIconsDuotone.lightning : PhosphorIconsDuotone.lightningSlash,
              color: Colors.white,
            ),
            onPressed: _toggleTorch,
          ),
        ],
      ),
      body: Stack(
        // Expand so the camera layer fills the WHOLE screen. Without this the
        // Stack would shrink to the size of the framing box (its only
        // non-positioned child), leaving the camera in a tiny box.
        fit: StackFit.expand,
        alignment: Alignment.center,
        children: [
          _buildCameraLayer(),
          // Centered square framing window — shows the player where to place
          // the product barcode / QR. The camera fills the whole screen behind.
          Center(
            child: Container(
              width: 65.w,
              height: 65.w,
              decoration: BoxDecoration(
                border: Border.all(
                    color: Ax.good, width: 3),
                borderRadius: BorderRadius.circular(4.w),
              ),
            ),
          ),
          Positioned(
            bottom: 12.h,
            left: 8.w,
            right: 8.w,
            child: Column(
              children: [
                if (_handling)
                  const CircularProgressIndicator(color: Colors.white),
                SizedBox(height: 2.h),
                Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.5.h),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  child: Text(
                    _status ?? 'barcode_hint'.tr(context),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // ── Not-found panel (after repeated failures) ────────────────────
          if (_notFoundCode != null)
            Positioned.fill(
              child: Container(
                color: Colors.black.withValues(alpha: 0.9),
                // SafeArea + scroll so the centered card can never overflow the
                // screen (the "BOTTOM OVERFLOWED" error), on any device height.
                child: SafeArea(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.all(6.w),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: 90.w),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppGlyph(PhosphorIconsDuotone.package,
                                color: Colors.white, size: 30.sp),
                            SizedBox(height: 2.h),
                            Text(
                              'barcode_not_found_title'.tr(context),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w800),
                            ),
                            SizedBox(height: 1.h),
                            Text(
                              'barcode_not_found_desc'.tr(context),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 12.5.sp),
                            ),
                            SizedBox(height: 3.h),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: _openManual,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Ax.orange,
                                  foregroundColor: Ax.onOrange,
                                  padding:
                                      EdgeInsets.symmetric(vertical: 1.7.h),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(3.w)),
                                ),
                                icon: const AppGlyph(PhosphorIconsDuotone.notePencil),
                                label: Text('barcode_add_myself'.tr(context),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 14.sp,
                                        fontWeight: FontWeight.w800)),
                              ),
                            ),
                            SizedBox(height: 1.5.h),
                            TextButton(
                              onPressed: _resumeScanning,
                              child: Text('barcode_try_again'.tr(context),
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5.sp,
                                      fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
