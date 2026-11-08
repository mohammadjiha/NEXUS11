import 'package:firebase_performance/firebase_performance.dart';
import 'package:flutter/foundation.dart';
import 'package:nexus/src/core/utils/report_error.dart';

/// Real-user performance monitoring (Firebase Performance).
///
/// The SDK records app start, screen rendering (slow and frozen frames) and
/// foreground time on its own once it is in the build. This file adds the
/// one thing it can't see: how long our own slow operations take on players'
/// real phones and networks, starting with AI replies.
///
/// Off in debug builds, so a developer's emulator never skews the numbers in
/// the console.
abstract final class Perf {
  static bool _enabled = false;

  /// Call once, right after Firebase.initializeApp().
  static Future<void> init() async {
    _enabled = !kDebugMode;
    try {
      await FirebasePerformance.instance.setPerformanceCollectionEnabled(
        _enabled,
      );
    } catch (e) {
      _enabled = false;
      debugPrint('Perf: init failed: $e');
    }
  }

  /// Times [body] as the custom trace [name] (letters, digits and `_` only).
  /// A trace that fails to start or stop never affects [body] or its result.
  static Future<T> trace<T>(
    String name,
    Future<T> Function() body, {
    Map<String, String> attributes = const {},
  }) async {
    if (!_enabled) return body();
    Trace? t;
    try {
      t = FirebasePerformance.instance.newTrace(name);
      attributes.forEach(t.putAttribute);
      await t.start();
    } catch (caught) {
      logIgnoredError(caught, 'core.perf');
      t = null;
    }
    var ok = false;
    try {
      final result = await body();
      ok = true;
      return result;
    } finally {
      if (t != null) {
        try {
          t.putAttribute('ok', ok ? 'yes' : 'no');
          await t.stop();
        } catch (e) {
          logIgnoredError(e, 'perf.trace');
        }
      }
    }
  }
}
