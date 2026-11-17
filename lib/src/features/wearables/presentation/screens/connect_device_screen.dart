import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../providers/wearables_provider.dart';
import '../../services/health_service.dart';
import '../../services/health_sync_service.dart';
import 'wearables_dashboard_screen.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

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
      if (!mounted) return;
      // The link is remembered by the service (granted, or — on Android —
      // allowed but still empty); the screen's own copy follows it.
      ref.invalidate(wearableLinkedProvider);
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
      if (!mounted) return;
      ref.read(connectedWearableProvider.notifier).state = true;
      // Home-screen numbers were read before access existed; read them again.
      ref.refreshWearableReads();
      _openDashboard();
    } catch (e) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _result = HealthAccess.denied;
        });
      }
    }
  }

  void _openDashboard() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(builder: (_) => const WearablesDashboardScreen()),
    );
  }

  Future<void> _installHealthConnect() async {
    await healthService.installHealthConnect();
    // Back from the store: clear the notice so the next tap re-checks.
    if (mounted) setState(() => _result = null);
  }

  @override
  Widget build(BuildContext context) {
    // Connected this session, or linked on an earlier launch (and, on
    // Android, still allowed). The latter used to be forgotten on every cold
    // start, so the screen always offered to connect from scratch.
    final connected = ref.watch(connectedWearableProvider) ||
        (ref.watch(wearableLinkedProvider).asData?.value ?? false);
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(6.w, 1.h, 6.w, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                // Not AppBackButton: it centres itself, which put the arrow
                // in the middle of the row. Same chip as the trial screen.
                child: SizedBox(
                  width: 12.w,
                  height: 12.w,
                  child: Material(
                    color: Hp.fill,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.pop(context),
                      child: Semantics(
                        button: true,
                        label: MaterialLocalizations.of(context).backButtonTooltip,
                        // AppGlyph mirrors arrowLeft in Arabic on its own.
                        child: AppGlyph(
                          PhosphorIconsDuotone.arrowLeft,
                          size: 16.sp,
                          color: Hp.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(6.w, 3.h, 6.w, 2.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _intro(context),
                    SizedBox(height: 3.h),
                    _metrics(context),
                    SizedBox(height: 3.h),
                    _platformCard(context, connected),
                    // The message depends on what actually happened.
                    //
                    // It always said "permission denied", which on iOS it
                    // could not possibly know — and which is the WRONG advice
                    // in the most common case: access is granted and Apple
                    // Health is simply empty, because the watch's own app was
                    // never told to write into it. Sending that user to
                    // re-check a permission they already gave is a dead end.
                    if (_result != null) ...[
                      SizedBox(height: 2.h),
                      _resultNotice(context),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(6.w, 1.h, 6.w, 2.h),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _primaryButton(context, connected),
                  if (connected) ...[
                    SizedBox(height: 0.6.h),
                    TextButton(
                      onPressed: _connecting ? null : _openDashboard,
                      child: Text(
                        'wearables_continue_to_dashboard'.tr(context),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.orangeText,
                        ),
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

  Widget _intro(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 17.w,
            height: 17.w,
            decoration: BoxDecoration(
              color: Hp.orangeBg,
              borderRadius: BorderRadius.circular(5.w),
            ),
            alignment: Alignment.center,
            child: AppIcon(AppIcons.aiTracking, size: (28.sp) * 1.3),
          ),
          SizedBox(height: 2.2.h),
          Text(
            'wearables_connect_title'.tr(context),
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w800,
              color: Hp.orangeText,
              letterSpacing: 0.3,
            ),
          ),
          SizedBox(height: 0.8.h),
          Text(
            'wearables_connect_heading'.tr(context),
            style: TextStyle(
              fontSize: 26.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
              height: 1.25,
              letterSpacing: -0.3,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            '${'wearables_connect_desc_p1'.tr(context)}$_platformName${'wearables_connect_desc_p2'.tr(context)}$_platformName${'wearables_connect_desc_p3'.tr(context)}',
            style: TextStyle(fontSize: 14.sp, color: Hp.muted, height: 1.6),
          ),
        ],
      );

  /// What the link reads, as four icon tiles — the same list the subtitle
  /// used to spell out in one grey line.
  Widget _metrics(BuildContext context) {
    final items = [
      (PhosphorIconsDuotone.heartbeat, 'heart_rate'),
      (PhosphorIconsDuotone.moon, 'wearables_metric_sleep'),
      (PhosphorIconsDuotone.footprints, 'steps'),
      (PhosphorIconsDuotone.flame, 'calories'),
    ];
    Widget tile((DuoIcon, String) item) => Expanded(
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(3.5.w),
            ),
            child: Row(
              children: [
                AppGlyph(item.$1, size: 16.sp, color: Hp.orange),
                SizedBox(width: 2.w),
                Expanded(
                  child: Text(
                    item.$2.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
    return Column(
      children: [
        for (var r = 0; r < 2; r++) ...[
          if (r > 0) SizedBox(height: 1.2.h),
          Row(
            children: [
              tile(items[r * 2]),
              SizedBox(width: 2.5.w),
              tile(items[r * 2 + 1]),
            ],
          ),
        ],
      ],
    );
  }

  Widget _platformCard(BuildContext context, bool connected) => Container(
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.5.w),
          border: Border.all(color: Hp.line),
          boxShadow: Hp.cardShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 12.w,
              height: 12.w,
              decoration: BoxDecoration(
                color: connected ? Hp.goodBg : Hp.orangeBg,
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              alignment: Alignment.center,
              child: AppGlyph(
                connected ? PhosphorIconsDuotone.checkCircle : PhosphorIconsDuotone.heart,
                color: connected ? Hp.goodText : Hp.orange,
                size: 20.sp,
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
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    'wearables_heart_sleep_subtitle'.tr(context),
                    style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                  ),
                ],
              ),
            ),
            if (connected) ...[
              SizedBox(width: 2.w),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.6.h),
                decoration: BoxDecoration(
                  color: Hp.goodBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  'connected'.tr(context),
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.goodText,
                  ),
                ),
              ),
            ],
          ],
        ),
      );

  Widget _primaryButton(BuildContext context, bool connected) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          boxShadow: _connecting ? null : Hp.orangeShadow,
        ),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _connecting ? null : _connect,
            style: ElevatedButton.styleFrom(
              backgroundColor: Hp.orange,
              disabledBackgroundColor: Hp.orange.withValues(alpha: 0.85),
              elevation: 0,
              padding: EdgeInsets.symmetric(vertical: 2.1.h),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
            ),
            child: _connecting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Hp.onOrange),
                  )
                : Text(
                    connected
                        ? 'wearables_reconnect_permissions'.tr(context)
                        : '${'wearables_connect_prefix'.tr(context)}$_platformName',
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      // White on indigo is 6.3:1.
                      color: Hp.onOrange,
                    ),
                  ),
          ),
        ),
      );

  /// What the last attempt found, as a tinted note under the card.
  Widget _resultNotice(BuildContext context) {
    final (DuoIcon icon, Color fg, Color bg, String? title, String desc) = switch (_result!) {
      HealthAccess.needsHealthConnect => (
          PhosphorIconsDuotone.downloadSimple,
          Hp.warn,
          Hp.warnBg,
          'wearables_hc_missing_title'.tr(context),
          'wearables_hc_missing_desc'.tr(context),
        ),
      HealthAccess.noData => (
          PhosphorIconsDuotone.info,
          Hp.orangeText,
          Hp.orangeBg,
          'wearables_no_data_title'.tr(context),
          (Platform.isIOS ? 'wearables_no_data_ios' : 'wearables_no_data_android').tr(context),
        ),
      _ => (
          PhosphorIconsDuotone.warningCircle,
          Hp.danger,
          Hp.dangerBg,
          null,
          'wearables_permission_denied'.tr(context),
        ),
    };
    return Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppGlyph(icon, size: 17.sp, color: fg),
          SizedBox(width: 2.5.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                ],
                Text(
                  desc,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    height: 1.6,
                    color: title == null ? fg : Hp.inkSoft,
                  ),
                ),
                if (_result == HealthAccess.needsHealthConnect) ...[
                  SizedBox(height: 1.2.h),
                  OutlinedButton.icon(
                    onPressed: _installHealthConnect,
                    icon: AppGlyph(PhosphorIconsDuotone.downloadSimple, size: 16.sp, color: Hp.ink),
                    label: Text(
                      'wearables_hc_install'.tr(context),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: Hp.line),
                      padding: EdgeInsets.symmetric(vertical: 1.2.h, horizontal: 4.w),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
