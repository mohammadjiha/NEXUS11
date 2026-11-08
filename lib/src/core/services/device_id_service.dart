import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:uuid/uuid.dart';

/// The phone, as the one-device lock knows it.
class DeviceIdentity {
  const DeviceIdentity({
    required this.id,
    required this.name,
    required this.platform,
  });

  /// Stable per device; '' when it can't be determined (callers fail open).
  final String id;

  /// What a person calls it: "Samsung SM-S918B", "iPhone 15 Pro".
  final String name;

  /// 'android' | 'ios' | ''.
  final String platform;

  static const unknown = DeviceIdentity(id: '', name: '', platform: '');
}

/// A STABLE per-device identifier for the one-device lock, plus a readable
/// name for the approval screens.
///
///   • Android → Settings.Secure.ANDROID_ID: survives a reinstall; changes
///     only on a factory reset.
///   • iOS → an id kept in the Keychain. identifierForVendor alone changes
///     whenever every app from this developer is removed and installed again
///     — a reinstall looked like a new phone and locked the player out of
///     their own account. The Keychain survives that. It is SEEDED from
///     identifierForVendor the first time, so every phone already bound by
///     the old app keeps the same id and nobody is locked out by the update.
///
/// Returns [DeviceIdentity.unknown] when it can't be determined (web, plugin
/// failure). Callers MUST treat an empty id as "unknown → allow" (fail open)
/// so a lookup failure can never lock a legitimate user out.
class DeviceIdService {
  DeviceIdService._();

  static const _keychainKey = 'nexus_device_id_v1';
  static DeviceIdentity? _cached;
  static Future<DeviceIdentity>? _loading;

  /// The id, if already known this session (synchronous; '' otherwise).
  static String get cachedId => _cached?.id ?? '';

  static Future<String> get() async => (await identity()).id;

  static Future<DeviceIdentity> identity() {
    final c = _cached;
    if (c != null) return Future.value(c);
    return _loading ??= _load().then((v) {
      _cached = v;
      _loading = null;
      return v;
    });
  }

  static Future<DeviceIdentity> _load() async {
    if (kIsWeb) return DeviceIdentity.unknown;
    try {
      final info = DeviceInfoPlugin();
      if (defaultTargetPlatform == TargetPlatform.android) {
        final a = await info.androidInfo;
        final brand = a.manufacturer.trim();
        final name = [
          if (brand.isNotEmpty)
            brand[0].toUpperCase() + brand.substring(1),
          a.model.trim(),
        ].where((s) => s.isNotEmpty).join(' ');
        return DeviceIdentity(
          id: a.id.trim(),
          name: name,
          platform: 'android',
        );
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = await info.iosInfo;
        final name = ios.modelName.trim().isNotEmpty
            ? ios.modelName.trim()
            : ios.model.trim();
        return DeviceIdentity(
          id: await _iosId(ios.identifierForVendor),
          name: name,
          platform: 'ios',
        );
      }
    } catch (caught) {
      logIgnoredError(caught, 'core.device_id_service');
      // fall through → unknown → fail open
    }
    return DeviceIdentity.unknown;
  }

  static Future<String> _iosId(String? vendorId) async {
    const storage = FlutterSecureStorage();
    try {
      final kept = (await storage.read(key: _keychainKey))?.trim() ?? '';
      if (kept.isNotEmpty) return kept;
      final seed = (vendorId ?? '').trim();
      final id = seed.isNotEmpty ? seed : const Uuid().v4();
      await storage.write(key: _keychainKey, value: id);
      return id;
    } catch (caught) {
      logIgnoredError(caught, 'core.device_id_service');
      // Keychain unavailable: the vendor id, as before.
      return (vendorId ?? '').trim();
    }
  }
}
