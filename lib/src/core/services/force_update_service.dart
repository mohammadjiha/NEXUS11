import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'remote_config_service.dart';

/// Holds the outcome of the mandatory-update check performed once at app
/// startup (see main.dart). Read synchronously by the router's redirect
/// callback, so this is intentionally a plain static holder rather than a
/// Riverpod provider — GoRouter's redirect needs an already-known value, not
/// something to await.
abstract final class ForceUpdateGate {
  static bool required = false;
  static String updateUrl = '';

  /// Compares the installed app version against the 'min_supported_version'
  /// remote-config value and stores the result. Call once, right after
  /// RemoteConfigService.init() and before runApp().
  static Future<void> check(RemoteConfigService remoteConfig) async {
    try {
      final info = await PackageInfo.fromPlatform();
      final installed = info.version; // e.g. "1.0.0"
      var minRequired = remoteConfig.getString('min_supported_version');
      var urlAndroid = remoteConfig.getString('update_url_android');
      var urlIos = remoteConfig.getString('update_url_ios');

      // The super admin's in-app override (config/app, set from the app's
      // settings screen): when it names a minimum, it wins over Remote
      // Config, so a forced update no longer needs the Firebase console.
      // Read before sign-in (firestore.rules lets anyone read config/app),
      // and bounded — a slow read falls back to Remote Config.
      try {
        final app = (await FirebaseFirestore.instance
                .collection('config')
                .doc('app')
                .get()
                .timeout(const Duration(seconds: 2)))
            .data();
        String s(Object? v) => v is String ? v.trim() : '';
        if (s(app?['minSupportedVersion']).isNotEmpty) {
          minRequired = s(app?['minSupportedVersion']);
          if (s(app?['updateUrlAndroid']).isNotEmpty) {
            urlAndroid = s(app?['updateUrlAndroid']);
          }
          if (s(app?['updateUrlIos']).isNotEmpty) urlIos = s(app?['updateUrlIos']);
        }
      } catch (e) {
        logIgnoredError(e, 'force_update_service.check');
      }

      if (minRequired.trim().isEmpty) {
        required = false;
        return;
      }

      // The minimum must parse as a version before it is allowed to lock
      // anyone out.
      //
      // _parts() maps anything unparseable to 0, so "v1.3.0" or "1.3.O" (a
      // letter O) silently become 0.0.0 and the gate quietly never fires —
      // you would think the lock was on when it was off. The opposite typo is
      // worse: "13.0.0" instead of "1.3.0" locks every install forever,
      // because no shipped version can ever exceed it.
      if (!_isVersionLike(minRequired)) {
        debugPrint(
          'Force update: min_supported_version is not a version '
          '("$minRequired") — ignoring',
        );
        required = false;
        return;
      }

      final url = (Platform.isIOS ? urlIos : urlAndroid).trim();
      updateUrl = url;

      // NO URL, NO LOCK.
      //
      // Both update_url defaults are empty strings. Setting
      // min_supported_version in the console without also setting the store
      // link — one field, easily missed — used to lock the app and leave the
      // Update button doing nothing at all: force_update_screen returns early
      // on an empty url, with no error and nowhere to go. A dead app with no
      // way out, from a single console edit.
      //
      // Requiring a usable link means a misconfiguration fails towards the
      // app still working, which is the only acceptable direction here.
      final parsed = Uri.tryParse(url);
      final usableUrl = url.isNotEmpty &&
          parsed != null &&
          parsed.hasScheme &&
          parsed.hasAuthority;

      required = _compare(installed, minRequired) < 0 && usableUrl;

      if (!usableUrl && _compare(installed, minRequired) < 0) {
        debugPrint(
          'Force update WOULD be required (installed=$installed '
          'min=$minRequired) but the store URL is missing or malformed '
          '("$url") — letting the user through instead of trapping them.',
        );
      } else if (required) {
        debugPrint(
          'Force update required: installed=$installed min=$minRequired',
        );
      }
    } catch (e) {
      debugPrint('Force-update check failed: $e');
      required = false; // never lock users out just because the check failed
    }
  }

  /// Returns -1 if [a] < [b], 0 if equal, 1 if [a] > [b]. Compares dotted
  /// numeric version strings (e.g. "1.2.0" vs "1.10.3"), ignoring anything
  /// after a '+' or '-' (build metadata / pre-release suffixes).
  static int _compare(String a, String b) {
    final pa = _parts(a);
    final pb = _parts(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  /// Whether [v] looks like a version at all: one to four dot-separated
  /// numbers, optionally followed by +build or -suffix.
  ///
  /// Deliberately stricter than [_parts], which is forgiving by design when
  /// comparing two versions we already trust. This runs on a value typed by
  /// hand into a web console, where a typo decides whether an installed app
  /// keeps working.
  static bool _isVersionLike(String v) {
    final clean = v.trim().split('+').first.split('-').first;
    if (clean.isEmpty) return false;
    return RegExp(r'^\d{1,4}(\.\d{1,4}){0,3}$').hasMatch(clean);
  }

  static List<int> _parts(String v) {
    final clean = v.split('+').first.split('-').first;
    return clean.split('.').map((s) => int.tryParse(s.trim()) ?? 0).toList();
  }
}
