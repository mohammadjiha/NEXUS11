import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/utils/debounce.dart';
import '../../auth/data/auth_repository.dart';
import '../data/machines_repository.dart';
import '../models/machine_models.dart';
import '../services/machine_matching.dart';
import 'gym_machines_screen.dart'
    show MachinePhoto, machineStatusColors, machineStatusLabel, machineTypeName;

/// NEXUS Scan: opens the camera and returns the gym machine whose QR was
/// scanned — or the one picked from the search, when the code won't scan.
/// Null = closed. Only machines of the signed-in member's own gym are found.
Future<GymMachine?> scanMachine(BuildContext context) =>
    Navigator.of(context).push<GymMachine>(
      MaterialPageRoute(builder: (_) => const MachineScanScreen()),
    );

class MachineScanScreen extends ConsumerStatefulWidget {
  const MachineScanScreen({super.key});

  @override
  ConsumerState<MachineScanScreen> createState() => _MachineScanScreenState();
}

class _MachineScanScreenState extends ConsumerState<MachineScanScreen> {
  CameraController? _camera;
  final _scanner = BarcodeScanner(formats: const [BarcodeFormat.qrCode]);
  bool _busy = false;
  bool _handling = false;
  bool _torch = false;
  String? _cameraError;
  String? _status;

  /// The last unreadable code — not looked up again and again.
  String? _lastBad;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('noCamerasAvailable', 'No cameras');
      }
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      _camera = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      await _camera!.initialize();
      if (!mounted) return;
      await _camera!.startImageStream(_onFrame);
      setState(() {});
    } catch (e) {
      if (mounted) setState(() => _cameraError = '$e');
    }
  }

  InputImage _input(CameraImage image) {
    final all = WriteBuffer();
    for (final p in image.planes) {
      all.putUint8List(p.bytes);
    }
    final camera = _camera!.description;
    return InputImage.fromBytes(
      bytes: all.done().buffer.asUint8List(),
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation:
            InputImageRotationValue.fromRawValue(camera.sensorOrientation) ??
                InputImageRotation.rotation0deg,
        format: InputImageFormatValue.fromRawValue(image.format.raw as int) ??
            (Platform.isAndroid
                ? InputImageFormat.nv21
                : InputImageFormat.bgra8888),
        bytesPerRow: image.planes[0].bytesPerRow,
      ),
    );
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_busy || _handling) return;
    _busy = true;
    try {
      final codes = await _scanner.processImage(_input(image));
      for (final b in codes) {
        final raw = b.rawValue?.trim();
        if (raw != null && raw.isNotEmpty && raw != _lastBad) {
          await _handle(raw);
          break;
        }
      }
    } catch (e) {
      debugPrint('Machine scan error: $e');
    } finally {
      _busy = false;
    }
  }

  Future<void> _handle(String raw) async {
    final token = machineTokenOf(raw);
    if (token == null) {
      setState(() {
        _lastBad = raw;
        _status = L.t("That isn't a NEXUS machine code.",
            'هالرمز مش رمز جهاز NEXUS.');
      });
      return;
    }
    final gymId = ref.read(currentUserModelProvider).asData?.value?.gymId ?? '';
    if (gymId.isEmpty) {
      setState(() => _status =
          L.t('Sign in with your gym account first.', 'سجّل دخول بحساب ناديك أول.'));
      return;
    }
    setState(() {
      _handling = true;
      _status = L.t('Looking it up…', 'عم ندوّر عالجهاز…');
    });
    GymMachine? m;
    try {
      m = await ref.read(machinesRepositoryProvider).findByToken(gymId, token);
    } catch (e, st) {
      reportSilentError(e, st, 'machines.findByToken');
    }
    if (!mounted) return;
    if (m != null) {
      Navigator.pop(context, m);
      return;
    }
    setState(() {
      _handling = false;
      _lastBad = raw;
      _status = L.t(
        "This machine isn't in your gym, or its code was replaced. Ask the staff, or search for it.",
        'هالجهاز مش من ناديك، أو رمزه انلغى. اسأل الإدارة، أو دوّر عليه.',
      );
    });
  }

  Future<void> _search() async {
    final m = await showMachineSearch(context);
    if (m != null && mounted) Navigator.pop(context, m);
  }

  Future<void> _toggleTorch() async {
    final c = _camera;
    if (c == null || !c.value.isInitialized) return;
    _torch = !_torch;
    try {
      await c.setFlashMode(_torch ? FlashMode.torch : FlashMode.off);
    } catch (caught) {
      logIgnoredError(caught, 'machines.machine_scan_screen');
      _torch = false;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _camera?.dispose();
    _scanner.close();
    super.dispose();
  }

  Widget _preview() {
    if (_cameraError != null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(8.w),
          child: Text(
            L.t("The camera isn't available — search for the machine instead.",
                'الكاميرا مش متاحة — دوّر على الجهاز بالبحث.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 14.sp),
          ),
        ),
      );
    }
    final c = _camera;
    if (c == null || !c.value.isInitialized || c.value.previewSize == null) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    return LayoutBuilder(builder: (context, box) {
      final pw = c.value.previewSize!.width;
      final ph = c.value.previewSize!.height;
      final aspect = pw < ph ? pw / ph : ph / pw;
      var w = box.maxWidth;
      var h = w / aspect;
      if (h < box.maxHeight) {
        h = box.maxHeight;
        w = h * aspect;
      }
      return ClipRect(
        child: OverflowBox(
          minWidth: w,
          maxWidth: w,
          minHeight: h,
          maxHeight: h,
          child: CameraPreview(c),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text('NEXUS Scan',
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
            icon: AppGlyph(_torch ? PhosphorIconsDuotone.lightning : PhosphorIconsDuotone.lightningSlash),
            onPressed: _toggleTorch,
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          _preview(),
          Center(
            child: Container(
              width: 65.w,
              height: 65.w,
              decoration: BoxDecoration(
                border: Border.all(color: Ax.orange, width: 3),
                borderRadius: BorderRadius.circular(4.w),
              ),
            ),
          ),
          Positioned(
            left: 6.w,
            right: 6.w,
            bottom: 5.h,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_handling)
                  const CircularProgressIndicator(color: Colors.white),
                SizedBox(height: 1.4.h),
                Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.4.h),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  child: Text(
                    _status ??
                        L.t('Point at the QR on the machine.',
                            'وجّه الكاميرا على الـQR اللي على الجهاز.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w600,
                        height: 1.4),
                  ),
                ),
                SizedBox(height: 1.4.h),
                FilledButton.icon(
                  onPressed: _search,
                  icon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass),
                  label: Text(
                    L.t("Won't scan? Search the machines",
                        'ما زبط المسح؟ دوّر على الجهاز'),
                    style: TextStyle(
                        fontSize: 14.sp, fontWeight: FontWeight.w800),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    padding: EdgeInsets.symmetric(
                        horizontal: 5.w, vertical: 1.4.h),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The gym's machines by name, short code, place or type — for when a code
/// won't scan. Null = closed.
Future<GymMachine?> showMachineSearch(BuildContext context) =>
    showModalBottomSheet<GymMachine>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) => const _MachineSearchSheet(),
    );

class _MachineSearchSheet extends ConsumerStatefulWidget {
  const _MachineSearchSheet();

  @override
  ConsumerState<_MachineSearchSheet> createState() =>
      _MachineSearchSheetState();
}

class _MachineSearchSheetState extends ConsumerState<_MachineSearchSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(gymMachinesProvider).asData?.value ?? const [];
    final types = ref.watch(machineTypesProvider).asData?.value;
    final list = searchMachines(
      all,
      _q,
      typeName: (id) {
        final t = machineTypeOf(types, id);
        return t == null ? '' : '${t.ar} ${t.en}';
      },
    );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => Padding(
        padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(L.t('Find a machine', 'دوّر على جهاز'),
                style: TextStyle(
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.ink)),
            SizedBox(height: 1.2.h),
            TextField(
              autofocus: true,
              onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
              decoration: InputDecoration(
                hintText: L.t('Name, number (LP-02) or place',
                    'الاسم، الرقم (LP-02) أو المكان'),
                prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass),
                filled: true,
                fillColor: Ax.fill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.w),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 1.h),
            Expanded(
              child: all.isEmpty
                  ? Center(
                      child: Text(
                        L.t('Your gym has no machines on NEXUS Scan yet.',
                            'ناديك لسا ما ضاف أجهزته على NEXUS Scan.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14.sp, color: Ax.muted),
                      ),
                    )
                  : ListView.builder(
                      controller: scroll,
                      itemCount: list.length,
                      itemBuilder: (c, i) {
                        final m = list[i];
                        final (fg, bg) = machineStatusColors(m.status);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: m.photoUrl.isNotEmpty
                              ? MachinePhoto(url: m.photoUrl, size: 11.w)
                              : Text(m.code,
                                  style: TextStyle(
                                      fontSize: 13.sp,
                                      fontWeight: FontWeight.w900,
                                      color: Ax.ink)),
                          title: Text(m.name,
                              style: TextStyle(
                                  fontSize: 14.5.sp,
                                  fontWeight: FontWeight.w800)),
                          subtitle: Text(
                            [
                              machineTypeName(machineTypeOf(types, m.typeId)),
                              if (m.location.isNotEmpty) m.location,
                            ].where((s) => s.isNotEmpty).join(' · '),
                            style: TextStyle(fontSize: 12.sp, color: Ax.muted),
                          ),
                          trailing: Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: 2.w, vertical: 0.4.h),
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(machineStatusLabel(m.status),
                                style: TextStyle(
                                    fontSize: 11.sp,
                                    fontWeight: FontWeight.w800,
                                    color: fg)),
                          ),
                          onTap: () => Navigator.pop(context, m),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
