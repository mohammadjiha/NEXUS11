import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/widgets/app_snackbar.dart';
import 'spotter_service.dart';
import '../../core/design/nexus_athletic.dart';

/// The gym owner places the gym on a map and draws the circle members must
/// be inside to ask for, or take, spot requests.
///
/// Tap the map (or drag it under the fixed pin) to place the centre; the
/// slider sets the radius; the circle shows exactly what "inside the gym"
/// will mean. A Google Maps link can be pasted too, for a branch the owner
/// is not standing in.
///
/// OpenStreetMap tiles — no API key, no billing. Attribution is shown as the
/// tile licence requires.
class GymLocationPickerScreen extends StatefulWidget {
  const GymLocationPickerScreen({super.key, required this.gymId});
  final String gymId;

  @override
  State<GymLocationPickerScreen> createState() => _GymLocationPickerScreenState();
}

class _GymLocationPickerScreenState extends State<GymLocationPickerScreen> {
  static const _amman = LatLng(31.9539, 35.9106);
  static const _orange = Color(0xFFF97316);
  static const _navy = Color(0xFF0B1B3F);

  final _map = MapController();
  LatLng? _center;
  double _radius = 150;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final geo = await SpotterService.gymGeo(widget.gymId);
    if (!mounted) return;
    setState(() {
      if (geo != null) {
        _center = LatLng(geo.lat, geo.lng);
        _radius = geo.radius.clamp(50, 500).toDouble();
      }
      _loading = false;
    });
  }

  Future<void> _useMyLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _toast(const LocCheck(LocResult.serviceOff).message);
        return;
      }
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        _toast(const LocCheck(LocResult.denied).message);
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      final here = LatLng(pos.latitude, pos.longitude);
      setState(() => _center = here);
      _map.move(here, 18);
    } catch (_) {
      _toast(const LocCheck(LocResult.error).message);
    }
  }

  /// Pulls "lat,lng" out of a pasted Google Maps link or plain coordinates.
  static LatLng? _parse(String text) {
    final t = Uri.decodeFull(text.trim());
    final patterns = [
      RegExp(r'@(-?\d+\.\d+),(-?\d+\.\d+)'), // .../@31.95,35.91,17z
      RegExp(r'[?&](?:q|query|ll|center)=(-?\d+\.\d+),\s*(-?\d+\.\d+)'),
      RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)'), // place links
      RegExp(r'^\s*(-?\d+\.\d+)\s*,\s*(-?\d+\.\d+)\s*$'), // "31.95, 35.91"
    ];
    for (final p in patterns) {
      final m = p.firstMatch(t);
      if (m == null) continue;
      final lat = double.tryParse(m.group(1)!);
      final lng = double.tryParse(m.group(2)!);
      if (lat == null || lng == null) continue;
      if (lat.abs() > 90 || lng.abs() > 180) continue;
      return LatLng(lat, lng);
    }
    return null;
  }

  Future<void> _pasteLink() async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Paste a location', 'الصق موقع')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              L.t(
                'In Google Maps: long-press the gym → copy the coordinates, '
                    'or Share → Copy link. Short links (maps.app.goo.gl) '
                    'don\'t carry coordinates — open them first and copy the '
                    'numbers.',
                'بخرائط جوجل: اضغط مطوّل على النادي ← انسخ الإحداثيات، أو '
                    'مشاركة ← نسخ الرابط. الروابط القصيرة (maps.app.goo.gl) ما '
                    'فيها إحداثيات — افتحها وانسخ الأرقام.',
              ),
              style: TextStyle(fontSize: 12.5.sp, height: 1.4),
            ),
            SizedBox(height: 1.2.h),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: '31.9539, 35.9106',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(L.t('Go', 'روح')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (text == null || text.trim().isEmpty) return;
    final p = _parse(text);
    if (p == null) {
      _toast(L.t('No coordinates found in that text.',
          'ما لقينا إحداثيات بالنص.'));
      return;
    }
    setState(() => _center = p);
    _map.move(p, 18);
  }

  Future<void> _save() async {
    final c = _center;
    if (c == null) return;
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance.collection('gyms').doc(widget.gymId).set({
        'spotGeo': {
          'lat': c.latitude,
          'lng': c.longitude,
          'radius': _radius.roundToDouble(),
          'setAt': FieldValue.serverTimestamp(),
        },
      }, SetOptions(merge: true));
      if (!mounted) return;
      _toast(L.t('Gym location saved ✅', 'انحفظ موقع النادي ✅'));
      Navigator.of(context).pop();
    } catch (e) {
      _toast(L.t('Could not save: $e', 'ما انحفظ: $e'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toast(String m) {
    if (mounted) AppSnackbar.auto(context, m);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: Ax.ink),
        title: Text(
          L.t('Gym location', 'موقع النادي'),
          style: TextStyle(
            color: Ax.ink,
            fontSize: 16.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          IconButton(
            tooltip: L.t('Paste a location', 'الصق موقع'),
            icon: const AppGlyph(PhosphorIconsDuotone.link),
            onPressed: _pasteLink,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _orange))
          : Column(
              children: [
                Expanded(
                  child: Stack(
                    children: [
                      FlutterMap(
                        mapController: _map,
                        options: MapOptions(
                          initialCenter: _center ?? _amman,
                          initialZoom: _center == null ? 12 : 17.5,
                          onTap: (_, p) => setState(() => _center = p),
                        ),
                        children: [
                          TileLayer(
                            urlTemplate:
                                'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.veltrionnexus.core',
                          ),
                          if (_center != null)
                            CircleLayer(
                              circles: [
                                CircleMarker(
                                  point: _center!,
                                  radius: _radius,
                                  useRadiusInMeter: true,
                                  color: _orange.withValues(alpha: 0.18),
                                  borderColor: _orange,
                                  borderStrokeWidth: 2.5,
                                ),
                              ],
                            ),
                          if (_center != null)
                            MarkerLayer(
                              markers: [
                                Marker(
                                  point: _center!,
                                  width: 44,
                                  height: 44,
                                  alignment: Alignment.topCenter,
                                  child: const AppGlyph(
                                    PhosphorIconsDuotone.mapPin,
                                    color: _navy,
                                    size: 44,
                                  ),
                                ),
                              ],
                            ),
                          const RichAttributionWidget(
                            attributions: [
                              TextSourceAttribution('OpenStreetMap contributors'),
                            ],
                          ),
                        ],
                      ),
                      Positioned(
                        top: 1.2.h,
                        left: 4.w,
                        right: 4.w,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 3.5.w, vertical: 1.h),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(3.w),
                          ),
                          child: Text(
                            _center == null
                                ? L.t('Tap the gym on the map, or use your location.',
                                    'اضغط على مكان النادي بالخريطة، أو استخدم موقعك.')
                                : L.t('Tap to move the centre. The circle is "inside the gym".',
                                    'اضغط لتحريك المركز. الدائرة هي "جوّا النادي".'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Ax.ink,
                              fontSize: 12.5.sp,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 4.w,
                        bottom: 2.h,
                        child: FloatingActionButton.small(
                          heroTag: 'gym_loc_me',
                          backgroundColor: Colors.white,
                          foregroundColor: _navy,
                          onPressed: _useMyLocation,
                          child: const AppGlyph(PhosphorIconsDuotone.crosshair),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  color: Colors.white,
                  padding: EdgeInsets.fromLTRB(
                    5.w,
                    1.6.h,
                    5.w,
                    2.h + MediaQuery.of(context).padding.bottom,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Text(
                            L.t('Radius', 'نصف القطر'),
                            style: TextStyle(
                              color: Ax.inkSoft,
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            L.t('${_radius.round()} m', '${_radius.round()} متر'),
                            style: TextStyle(
                              color: Ax.ink,
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: _radius,
                        min: 50,
                        max: 500,
                        divisions: 18,
                        activeColor: _orange,
                        onChanged: (v) => setState(() => _radius = v),
                      ),
                      SizedBox(height: 0.6.h),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: _center == null || _saving ? null : _save,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _orange,
                            foregroundColor: _navy,
                            disabledBackgroundColor: Ax.fill,
                            padding: EdgeInsets.symmetric(vertical: 1.6.h),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3.5.w),
                            ),
                          ),
                          child: Text(
                            _saving
                                ? L.t('Saving…', 'عم نحفظ…')
                                : L.t('Save gym location', 'احفظ موقع النادي'),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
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
