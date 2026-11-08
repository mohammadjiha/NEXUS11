import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:nexus/src/core/utils/report_error.dart';

import '../../auth/data/auth_repository.dart';
import '../../spotter/spotter_service.dart';

/// Today's weather where the player is, for the home's status pill (Bevel).
class TodayWeather {
  const TodayWeather({required this.celsius, required this.code});

  /// Current temperature, rounded.
  final int celsius;

  /// WMO weather code, as Open-Meteo reports it.
  final int code;
}

/// The phone's position if location is already allowed, else the gym's.
///
/// It never asks for permission: the home is not the place to pop a location
/// prompt. A player who never allowed it, at a gym with no location set, gets
/// null — and the pill falls back to the weight it always showed.
Future<(double, double)?> _whereAmI(String? gymId) async {
  try {
    final p = await Geolocator.checkPermission();
    if (p == LocationPermission.always || p == LocationPermission.whileInUse) {
      final pos = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.low,
              timeLimit: Duration(seconds: 8),
            ),
          );
      return (pos.latitude, pos.longitude);
    }
  } catch (caught) {
    logIgnoredError(caught, 'player.weather_provider');
    // Location services off, or the platform has none: try the gym.
  }
  if (gymId == null) return null;
  try {
    final geo = await SpotterService.gymGeo(gymId);
    return geo == null ? null : (geo.lat, geo.lng);
  } catch (caught) {
    logIgnoredError(caught, 'player.weather_provider');
    return null;
  }
}

/// Open-Meteo: free, keyless, and only the coordinates leave the phone.
final todayWeatherProvider = FutureProvider<TodayWeather?>((ref) async {
  final where = await _whereAmI(ref.watch(currentGymIdProvider));
  if (where == null) return null;
  final (lat, lng) = where;
  try {
    final res = await http
        .get(Uri.https('api.open-meteo.com', '/v1/forecast', {
          'latitude': lat.toStringAsFixed(2),
          'longitude': lng.toStringAsFixed(2),
          'current': 'temperature_2m,weather_code',
          'timezone': 'auto',
        }))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    final current = (jsonDecode(res.body) as Map<String, dynamic>)['current'];
    if (current is! Map) return null;
    final t = current['temperature_2m'];
    final c = current['weather_code'];
    if (t is! num || c is! num) return null;
    return TodayWeather(celsius: t.round(), code: c.toInt());
  } catch (e) {
    debugPrint('todayWeather failed: $e');
    return null;
  }
});
