import 'package:flutter/services.dart';
import 'package:nexus/src/core/utils/report_error.dart';

/// Today's steps on iPhone, from the motion chip (CMPedometer) — see
/// NexusStepsPlugin in ios/Runner/AppDelegate.swift.
///
/// WHY NOT THE pedometer PACKAGE ON iOS
/// ────────────────────────────────────
/// It asks Core Motion for "steps since the phone last restarted" and only
/// reports when the player takes a step. So the screen sat on 0 until they
/// walked, and steps from before the app was opened that day had nowhere to
/// come from. Core Motion keeps a week of history on the chip itself, so the
/// honest question is "steps since midnight" — which counts everything,
/// including the hours the app was closed, and answers immediately.
///
/// Every value carries the day it belongs to, so a reading from before
/// midnight that arrives after it is recognised and ignored.
class IosStepChannel {
  const IosStepChannel._();

  static const _method = MethodChannel('nexus/steps');
  static const _events = EventChannel('nexus/steps_today');

  /// One-off "steps since midnight". null when unavailable or not allowed.
  static Future<({String day, int steps})?> query() async {
    try {
      final r = await _method.invokeMethod<Object?>('todaySteps');
      return _parse(r);
    } catch (caught) {
      logIgnoredError(caught, 'wearables.ios_step_channel');
      return null;
    }
  }

  /// Live "steps since midnight": the current figure at once, then every
  /// time it changes.
  static Stream<({String day, int steps})> live() => _events
      .receiveBroadcastStream()
      .map(_parse)
      .where((e) => e != null)
      .map((e) => e!);

  static ({String day, int steps})? _parse(Object? r) {
    if (r is Map) {
      final day = r['day'];
      final steps = r['steps'];
      if (day is String && steps is num) {
        return (day: day, steps: steps.toInt());
      }
    }
    return null;
  }
}
