import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../providers/wearables_provider.dart';
import '../../services/health_service.dart';
import '../../services/health_sync_service.dart';
import 'heart_rate_detail_screen.dart';

/// Real heart-rate + sleep data pulled from Apple Health / Health Connect.
/// Opening this screen (or tapping the sync button) also pushes a snapshot
/// to Firestore so the player's coach can see the same numbers from the
/// player's profile.
class WearablesDashboardScreen extends ConsumerStatefulWidget {
  const WearablesDashboardScreen({super.key});

  @override
  ConsumerState<WearablesDashboardScreen> createState() => _WearablesDashboardScreenState();
}

class _WearablesDashboardScreenState extends ConsumerState<WearablesDashboardScreen> {
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    // Best-effort background sync every time the player opens this screen —
    // no separate scheduling infra needed, and it keeps the coach's view
    // reasonably fresh without the player having to remember to tap sync.
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync(showFeedback: false));
  }

  Future<void> _sync({bool showFeedback = true}) async {
    if (_syncing) return;
    setState(() => _syncing = true);
    final ok = await HealthSyncService.syncNow();
    ref.invalidate(heartRateProvider);
    ref.invalidate(heartRateSamplesProvider);
    ref.invalidate(sleepSummaryProvider);
    if (mounted) {
      setState(() => _syncing = false);
      if (showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ok ? 'sync_updated'.tr(context) : 'sync_no_new_data'.tr(context)),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F7),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF5F5F7),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              color: const Color(0xFF1C1C1E), size: 16.sp),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'health_dashboard_title'.tr(context),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF1C1C1E),
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          IconButton(
            icon: _syncing
                ? SizedBox(
                    width: 16.sp,
                    height: 16.sp,
                    child: const CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF1C1C1E)),
                  )
                : Icon(Icons.sync_rounded, color: const Color(0xFF1C1C1E), size: 18.sp),
            onPressed: _syncing ? null : () => _sync(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _sync(showFeedback: false),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: 5.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: 1.h),
              _buildHeartRateCard(context, ref),
              SizedBox(height: 1.5.h),
              _buildSleepCard(context, ref),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeartRateCard(BuildContext context, WidgetRef ref) {
    final hrAsync = ref.watch(heartRateProvider);
    final myMetrics = ref.watch(myHealthMetricsStreamProvider);

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const HeartRateDetailScreen()),
      ),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.4.w),
        padding: EdgeInsets.all(4.4.w),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: [Color(0xFFFF3B30), Color(0xFFC0392B)],
          ),
          borderRadius: BorderRadius.circular(5.5.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.favorite_rounded, color: Colors.white, size: 18),
                SizedBox(width: 1.5.w),
                Text(
                  'heart_rate'.tr(context),
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withValues(alpha: 0.7),
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.h),
            hrAsync.when(
              data: (val) => Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    val?.toString() ?? '--',
                    style: TextStyle(
                      fontSize: 42.sp,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: -1.5,
                      height: 1,
                    ),
                  ),
                  SizedBox(width: 1.5.w),
                  Text('bpm',
                      style: TextStyle(fontSize: 14.sp, color: Colors.white.withValues(alpha: 0.7))),
                ],
              ),
              loading: () => SizedBox(
                width: 20.sp,
                height: 20.sp,
                child: const CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
              ),
              error: (_, __) => Text('no_data_available'.tr(context),
                  style: TextStyle(fontSize: 14.sp, color: Colors.white.withValues(alpha: 0.8))),
            ),
            SizedBox(height: 0.5.h),
            myMetrics.when(
              data: (data) {
                final updatedAt = data?['updatedAt'];
                if (updatedAt == null) {
                  return Text('tap_sync_for_latest'.tr(context),
                      style: TextStyle(fontSize: 11.sp, color: Colors.white.withValues(alpha: 0.6)));
                }
                final dt = (updatedAt as dynamic).toDate() as DateTime;
                return Text(
                  '${'last_sync_label'.tr(context)}${DateFormat('h:mm a').format(dt)}',
                  style: TextStyle(fontSize: 11.sp, color: Colors.white.withValues(alpha: 0.6)),
                );
              },
              loading: () => const SizedBox.shrink(),
              error: (_, __) => const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSleepCard(BuildContext context, WidgetRef ref) {
    final sleepAsync = ref.watch(sleepSummaryProvider);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.4.w),
      padding: EdgeInsets.all(4.4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.5.w),
        border: Border.all(color: const Color(0xFFE5E5EA), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bedtime_rounded, color: Color(0xFF5B3FBF), size: 18),
              SizedBox(width: 1.5.w),
              Text(
                'last_night_sleep'.tr(context),
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF1C1C1E),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          sleepAsync.when(
            data: (sleep) {
              if (sleep == null) {
                return Text(
                  'no_sleep_data'.tr(context),
                  style: TextStyle(fontSize: 13.sp, color: const Color(0xFF8E8E93)),
                );
              }
              final h = sleep.totalAsleep.inMinutes ~/ 60;
              final m = sleep.totalAsleep.inMinutes % 60;
              final qualityLabel = {
                    'excellent': 'sleep_quality_excellent'.tr(context),
                    'good': 'sleep_quality_good'.tr(context),
                    'poor': 'sleep_quality_poor'.tr(context),
                  }[sleep.quality] ??
                  sleep.quality;
              final qualityColor = {
                    'excellent': const Color(0xFF34C759),
                    'good': const Color(0xFFFF9500),
                    'poor': const Color(0xFFFF3B30),
                  }[sleep.quality] ??
                  const Color(0xFF8E8E93);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${h}h ${m}m',
                        style: TextStyle(
                          fontSize: 30.sp,
                          fontWeight: FontWeight.w900,
                          color: const Color(0xFF1C1C1E),
                          letterSpacing: -1,
                          height: 1,
                        ),
                      ),
                      SizedBox(width: 2.w),
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.5.h),
                        decoration: BoxDecoration(
                          color: qualityColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(2.w),
                        ),
                        child: Text(
                          qualityLabel,
                          style: TextStyle(
                              fontSize: 11.sp, fontWeight: FontWeight.w700, color: qualityColor),
                        ),
                      ),
                    ],
                  ),
                  if (sleep.bedtime != null && sleep.wakeTime != null) ...[
                    SizedBox(height: 1.h),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('${'bedtime_label'.tr(context)}${DateFormat('h:mm a').format(sleep.bedtime!)}',
                            style: TextStyle(fontSize: 12.5.sp, color: const Color(0xFF8E8E93))),
                        Text('${'wake_time_label'.tr(context)}${DateFormat('h:mm a').format(sleep.wakeTime!)}',
                            style: TextStyle(fontSize: 12.5.sp, color: const Color(0xFF8E8E93))),
                      ],
                    ),
                  ],
                  if (sleep.hasStageBreakdown) ...[
                    SizedBox(height: 2.h),
                    _sleepStageBar(sleep),
                    SizedBox(height: 1.h),
                    Wrap(
                      spacing: 3.w,
                      runSpacing: 0.5.h,
                      children: [
                        _sleepStageLegend('sleep_stage_deep'.tr(context), sleep.deep, const Color(0xFF1C1C1E)),
                        _sleepStageLegend('REM', sleep.rem, const Color(0xFF5B3FBF)),
                        _sleepStageLegend('sleep_stage_light'.tr(context), sleep.light, const Color(0xFF8E8E93)),
                        if (sleep.awake > Duration.zero)
                          _sleepStageLegend('sleep_stage_awake'.tr(context), sleep.awake, const Color(0xFFFF3B30)),
                      ],
                    ),
                  ],
                ],
              );
            },
            loading: () => const Center(
                child: Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: CircularProgressIndicator(color: Color(0xFF5B3FBF)),
            )),
            error: (_, __) => Text('sleep_data_error'.tr(context),
                style: TextStyle(fontSize: 13.sp, color: const Color(0xFF8E8E93))),
          ),
        ],
      ),
    );
  }

  Widget _sleepStageBar(SleepSummary sleep) {
    final total = sleep.deep + sleep.rem + sleep.light + sleep.awake;
    if (total == Duration.zero) return const SizedBox.shrink();
    int flexOf(Duration d) => (d.inSeconds * 1000 / total.inSeconds).round().clamp(1, 100000);
    return ClipRRect(
      borderRadius: BorderRadius.circular(2.w),
      child: SizedBox(
        height: 1.6.h,
        child: Row(
          children: [
            if (sleep.deep > Duration.zero)
              Expanded(flex: flexOf(sleep.deep), child: Container(color: const Color(0xFF1C1C1E))),
            if (sleep.rem > Duration.zero)
              Expanded(flex: flexOf(sleep.rem), child: Container(color: const Color(0xFF5B3FBF))),
            if (sleep.light > Duration.zero)
              Expanded(
                  flex: flexOf(sleep.light),
                  child: Container(color: const Color(0xFF8E8E93).withValues(alpha: 0.4))),
            if (sleep.awake > Duration.zero)
              Expanded(
                  flex: flexOf(sleep.awake),
                  child: Container(color: const Color(0xFFFF3B30).withValues(alpha: 0.6))),
          ],
        ),
      ),
    );
  }

  Widget _sleepStageLegend(String label, Duration d, Color color) {
    final h = d.inMinutes ~/ 60;
    final m = d.inMinutes % 60;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        SizedBox(width: 1.w),
        Text('$label ${h > 0 ? '${h}h ' : ''}${m}m',
            style: TextStyle(fontSize: 11.sp, color: const Color(0xFF6E6E73))),
      ],
    );
  }
}
