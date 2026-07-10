import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

/// Returns a STABLE per-device identifier used to bind an account to a single
/// device (anti account-sharing).
///
/// Uses the OS-provided id so it survives an app reinstall / clearing app data:
///   • Android → Settings.Secure.ANDROID_ID (androidInfo.id)
///   • iOS     → identifierForVendor
///
/// It only changes on a factory reset (Android) or when every app from this
/// vendor is removed (iOS) — good enough to stop a member handing their login
/// to someone else.
///
/// Returns an EMPTY string when it can't be determined (web, plugin failure).
/// Callers MUST treat empty as "unknown → allow" (fail-open) so a lookup
/// failure can never lock a legitimate user out.
class DeviceIdService {
  DeviceIdService._();

  static String? _cached;

  static Future<String> get() async {
    if (_cached != null) return _cached!;
    if (kIsWeb) return _cached = '';
    try {
      final info = DeviceInfoPlugin();
      if (defaultTargetPlatform == TargetPlatform.android) {
        final a = await info.androidInfo;
        return _cached = a.id.trim();
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = await info.iosInfo;
        return _cached = (ios.identifierForVendor ?? '').trim();
      }
    } catch (_) {
      // fall through to empty → fail-open
    }
    return _cached = '';
  }
}
