import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../providers/wearables_provider.dart';
import '../../services/health_service.dart';
import '../../services/health_sync_service.dart';
import 'wearables_dashboard_screen.dart';

/// Connects to whichever watch the player already uses via its own
/// companion app — Apple Watch, Samsung Galaxy Watch, Garmin, Fitbit, Wear
/// OS, Mi Band, etc. all sync their data into Apple Health (iOS) or Health
/// Connect (Android), so reading from those two aggregators is the real,
/// working way to reach "most watches" without a separate SDK per brand.
class ConnectDeviceScreen extends ConsumerStatefulWidget {
  const ConnectDeviceScreen({super.key});

  @override
  ConsumerState<ConnectDeviceScreen> createState() => _ConnectDeviceScreenState();
}

class _ConnectDeviceScreenState extends ConsumerState<ConnectDeviceScreen> {
  bool _connecting = false;

  /// null while nothing has been attempted. Three states, not a bool: see
  /// HealthService.requestAccess — "we found no data" and "you refused" are
  /// different facts, and on iOS the second one is unknowable.
  HealthAccess? _result;

  String get _platformName => Platform.isIOS ? 'Apple Health' : 'Health Connect';

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _result = null;
    });
    try {
      final result = await healthService.requestAccess();
      if (result != HealthAccess.granted) {
        setState(() {
          _connecting = false;
          _result = result;
        });
        return;
      }
      // Kick off a first sync right away so the dashboard has something to
      // show immediately instead of a blank state.
      await HealthSyncService.syncNow();
      ref.read(connectedWearableProvider.notifier).state = true;
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const WearablesDashboardScreen()),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _result = HealthAccess.denied;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final connected = ref.watch(connectedWearableProvider);
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F7),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF5F5F7),
        elevation: 0,
        centerTitle: true,
        leading: AppBackButton(onPressed: () => Navigator.pop(context)),
        title: Text(
          'wearables_connect_title'.tr(context),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF1C1C1E),
            letterSpacing: -0.3,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 4.4.w, vertical: 3.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.watch_rounded, size: 46.sp, color: const Color(0xFF1C1C1E)),
            SizedBox(height: 2.h),
            Text(
              'wearables_connect_heading'.tr(context),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22.sp,
                fontWeight: FontWeight.w900,
                color: const Color(0xFF1C1C1E),
                letterSpacing: -0.4,
              ),
            ),
            SizedBox(height: 1.h),
            Text(
              '${'wearables_connect_desc_p1'.tr(context)}$_platformName${'wearables_connect_desc_p2'.tr(context)}$_platformName${'wearables_connect_desc_p3'.tr(context)}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.sp,
                color: const Color(0xFF6E6E73),
                height: 1.6,
              ),
            ),
            SizedBox(height: 4.h),
            Container(
              padding: EdgeInsets.all(4.4.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4.5.w),
                border: Border.all(color: const Color(0xFFE5E5EA), width: 0.5),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 12.w,
                        height: 12.w,
                        decoration: BoxDecoration(
                          color: connected ? const Color(0xFF34C759) : const Color(0xFF1C1C1E),
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          connected ? Icons.check_rounded : Icons.favorite_rounded,
                          color: Colors.white,
                          size: 22.sp,
                        ),
                      ),
                      SizedBox(width: 3.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _platformName,
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1C1C1E),
                              ),
                            ),
                            SizedBox(height: 0.3.h),
                            Text(
                              connected
                                  ? '${'connected'.tr(context)} ✓'
                                  : 'wearables_heart_sleep_subtitle'.tr(context),
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                color: connected
                                    ? const Color(0xFF34C759)
                                    : const Color(0xFF8E8E93),
                                fontWeight: connected ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 2.5.h),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _connecting ? null : _connect,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1C1C1E),
                        padding: EdgeInsets.symmetric(vertical: 2.h),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(3.w)),
                      ),
                      child: _connecting
                          ? SizedBox(
                              width: 16.sp,
                              height: 16.sp,
                              child: const CircularProgressIndicator(
                                  color: Colors.white, strokeWidth: 2),
                            )
                          : Text(
                              connected
                                  ? 'wearables_reconnect_permissions'.tr(context)
                                  : '${'wearables_connect_prefix'.tr(context)}$_platformName',
                              style: TextStyle(
                                fontSize: 14.5.sp,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
                  // The message now depends on what actually happened.
                  //
                  // It always said "permission denied", which on iOS it could
                  // not possibly know — and which is the WRONG advice in the
                  // most common case: access is granted and Apple Health is
                  // simply empty, because the watch's own app was never told
                  // to write into it. Sending that user to re-check a
                  // permission they already gave is a dead end.
                  if (_result == HealthAccess.denied) ...[
                    SizedBox(height: 1.5.h),
                    Text(
                      'wearables_permission_denied'.tr(context),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.sp, color: const Color(0xFFFF3B30)),
                    ),
                  ],
                  if (_result == HealthAccess.noData) ...[
                    SizedBox(height: 1.5.h),
                    Text(
                      'wearables_no_data_title'.tr(context),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF1C1C1E),
                      ),
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      Platform.isIOS
                          ? 'wearables_no_data_ios'.tr(context)
                          : 'wearables_no_data_android'.tr(context),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.sp,
                        height: 1.6,
                        color: const Color(0xFF8E8E93),
                      ),
                    ),
                  ],
                  if (connected) ...[
                    SizedBox(height: 1.5.h),
                    TextButton(
                      onPressed: () {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(builder: (_) => const WearablesDashboardScreen()),
                        );
                      },
                      child: Text(
                        'wearables_continue_to_dashboard'.tr(context),
                        style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
