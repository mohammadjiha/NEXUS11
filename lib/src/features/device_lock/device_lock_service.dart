import 'package:cloud_functions/cloud_functions.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../core/services/device_id_service.dart';
import 'data/device_lock_repository.dart';

/// What the server says about this phone and the account (functions:
/// "One-device lock").
class DeviceLockStatus {
  const DeviceLockStatus({
    required this.status,
    this.boundDeviceName = '',
    this.boundDevicePlatform = '',
    this.transfersLeft = 0,
    this.transferLimit = 2,
    this.nextTransferAt,
    this.hasPhone = false,
    this.phone = '',
  });

  /// 'ok' | 'locked' | 'off' (lock disabled) | 'exempt' (not a player).
  final String status;
  final String boundDeviceName;
  final String boundDevicePlatform;

  /// Self-service moves left in the 30-day window.
  final int transfersLeft;
  final int transferLimit;

  /// When the next self-service move frees up (when none are left).
  final DateTime? nextTransferAt;

  /// The account has a phone number to send the code to.
  final bool hasPhone;

  /// The number the code goes to (only from startTransfer).
  final String phone;

  bool get locked => status == 'locked';

  static const allowed = DeviceLockStatus(status: 'ok');

  factory DeviceLockStatus.fromMap(Object? raw) {
    if (raw is! Map) return allowed;
    final next = (raw['nextTransferAtMs'] as num?)?.toInt() ?? 0;
    return DeviceLockStatus(
      status: raw['status'] as String? ?? 'ok',
      boundDeviceName: raw['boundDeviceName'] as String? ?? '',
      boundDevicePlatform: raw['boundDevicePlatform'] as String? ?? '',
      transfersLeft: (raw['transfersLeft'] as num?)?.toInt() ?? 0,
      transferLimit: (raw['transferLimit'] as num?)?.toInt() ?? 2,
      nextTransferAt:
          next > 0 ? DateTime.fromMillisecondsSinceEpoch(next) : null,
      hasPhone: raw['hasPhone'] == true,
      phone: raw['phone'] as String? ?? '',
    );
  }
}

/// The one-device lock's server calls. The server decides; the app only
/// asks and shows. Every call sends this phone's id, name and platform.
class DeviceLockService {
  DeviceLockService._();

  static Future<Map<String, dynamic>> _device() async {
    final d = await DeviceIdService.identity();
    return {'deviceId': d.id, 'deviceName': d.name, 'platform': d.platform};
  }

  static Future<Object?> _call(String name, [Map<String, dynamic>? extra]) async {
    return DeviceLockRepository.instance.call(name, {
      ...await _device(),
      ...?extra,
    });
  }

  /// Every session: binds the first phone, otherwise just reports. Fails
  /// open — any error reads as "allowed", so a network hiccup never locks a
  /// paying member out (the live flag on the user document still applies).
  static Future<DeviceLockStatus> checkIn() async {
    try {
      final d = await DeviceIdService.identity();
      if (d.id.isEmpty) return DeviceLockStatus.allowed;
      return DeviceLockStatus.fromMap(await _call('deviceCheckIn'));
    } catch (caught) {
      logIgnoredError(caught, 'device_lock.device_lock_service');
      return DeviceLockStatus.allowed;
    }
  }

  /// «ابعت طلب لـ NEXUS»: ask the super admin to move the account to this
  /// phone. (Moving it yourself with an SMS code is switched off on the
  /// server.)
  static Future<DeviceLockStatus> requestApproval() async =>
      DeviceLockStatus.fromMap(await _call('requestDeviceApproval'));

  /// The super admin: approve or reject [uid]'s pending request.
  static Future<void> decide(String uid, {required bool approve}) async {
    await DeviceLockRepository.instance
        .call('decideDeviceRequest', {'uid': uid, 'approve': approve});
  }

  /// The super admin: unbind [uid]; the next phone to open the account owns
  /// it.
  static Future<void> resetBinding(String uid) async {
    await DeviceLockRepository.instance
        .call('deviceResetBinding', {'uid': uid});
  }

  /// A server error's code, for the screens' wording.
  static String errorCode(Object e) =>
      e is FirebaseFunctionsException ? (e.message ?? e.code) : '$e';
}
