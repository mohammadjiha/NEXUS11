import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../providers/wearables_provider.dart';
import '../../services/health_service.dart';
import '../../services/health_sync_service.dart';
import 'heart_rate_detail_screen.dart';

/// Real heart-rate, sleep, steps and active-calorie data pulled from Apple
/// Health / Health Connect.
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
    var ok = false;
    try {
      ok = await HealthSyncService.syncNow();
    } catch (_) {
      // Offline or refused — still re-read what is on the phone.
    }
    if (!mounted) return;
    // Every reader, not just heart rate and sleep: steps and calories were
    // left on their first value no matter how often sync was tapped.
    ref.refreshWearableReads();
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
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        elevation: 0,
        centerTitle: true,
        leading: AppBackButton(onPressed: () => Navigator.pop(context)),
        title: Text(
          'health_dashboard_title'.tr(context),
          style: TextStyle(
            fontSize: 19.sp,
            fontWeight: FontWeight.w800,
            color: Ax.ink,
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          IconButton(
            icon: _syncing
                ? SizedBox(
                    width: 16.sp,
                    height: 16.sp,
                    child: const CircularProgressIndicator(strokeWidth: 2, color: Ax.ink),
                  )
                : Icon(Icons.sync_rounded, color: Ax.ink, size: 18.sp),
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
              _buildActivityRow(context, ref),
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
          color: Ax.danger,
          borderRadius: BorderRadius.circular(5.5.w),
          boxShadow: Ax.cardShadow,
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
                    fontSize: 12.5.sp,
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
              error: (_, _) => Text('no_data_available'.tr(context),
                  style: TextStyle(fontSize: 14.sp, color: Colors.white.withValues(alpha: 0.8))),
            ),
            SizedBox(height: 0.5.h),
            myMetrics.when(
              data: (data) {
                final updatedAt = data?['updatedAt'];
                if (updatedAt == null) {
                  return Text('tap_sync_for_latest'.tr(context),
                      style: TextStyle(fontSize: 12.5.sp, color: Colors.white.withValues(alpha: 0.6)));
                }
                final dt = (updatedAt as dynamic).toDate() as DateTime;
                return Text(
                  '${'last_sync_label'.tr(context)}${DateFormat('h:mm a').format(dt)}',
                  style: TextStyle(fontSize: 12.5.sp, color: Colors.white.withValues(alpha: 0.6)),
                );
              },
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  /// Steps and active calories today — the same figures the home screen
  /// shows (watch first, phone sensor as the fallback for steps).
  Widget _buildActivityRow(BuildContext context, WidgetRef ref) {
    final steps = ref.watch(stepsProvider).asData?.value;
    final kcal = ref.watch(activeEnergyProvider).asData?.value ?? 0;
    final fmt = NumberFormat.decimalPattern();
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w),
      child: Row(
        children: [
          Expanded(
            child: _statTile(
              icon: Icons.directions_walk_rounded,
              color: Ax.blueText,
              label: 'wearables_steps_today'.tr(context),
              // 0 is shown as "--": not measured yet is not "no steps".
              value: (steps ?? 0) > 0 ? fmt.format(steps) : '--',
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: _statTile(
              icon: Icons.local_fire_department_rounded,
              color: Ax.orangeText,
              label: 'wearables_active_kcal'.tr(context),
              value: kcal > 0 ? fmt.format(kcal) : '--',
              unit: 'kcal',
            ),
          ),
        ],
      ),
    );
  }

  Widget _statTile({
    required IconData icon,
    required Color color,
    required String label,
    required String value,
    String? unit,
  }) {
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Ax.surface,
        borderRadius: BorderRadius.circular(4.5.w),
        boxShadow: Ax.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 16.sp),
              SizedBox(width: 1.5.w),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.muted,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 24.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.ink,
                    letterSpacing: -0.6,
                    height: 1,
                  ),
                ),
              ),
              if (unit != null && value != '--') ...[
                SizedBox(width: 1.w),
                Text(unit, style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSleepCard(BuildContext context, WidgetRef ref) {
    final sleepAsync = ref.watch(sleepSummaryProvider);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.4.w),
      padding: EdgeInsets.all(4.4.w),
      decoration: BoxDecoration(
        color: Ax.surface,
        borderRadius: BorderRadius.circular(4.5.w),
        boxShadow: Ax.cardShadow,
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
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.ink,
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
                  style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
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
                    'excellent': Ax.goodText,
                    'good': Ax.orangeText,
                    'poor': Ax.danger,
                  }[sleep.quality] ??
                  Ax.muted;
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
                          color: Ax.ink,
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
                              fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: qualityColor),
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
                            style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
                        Text('${'wake_time_label'.tr(context)}${DateFormat('h:mm a').format(sleep.wakeTime!)}',
                            style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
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
                        _sleepStageLegend('sleep_stage_deep'.tr(context), sleep.deep, Ax.ink),
                        _sleepStageLegend('REM', sleep.rem, const Color(0xFF5B3FBF)),
                        _sleepStageLegend('sleep_stage_light'.tr(context), sleep.light, Ax.faint),
                        if (sleep.awake > Duration.zero)
                          _sleepStageLegend('sleep_stage_awake'.tr(context), sleep.awake, Ax.danger),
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
            error: (_, _) => Text('sleep_data_error'.tr(context),
                style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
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
              Expanded(flex: flexOf(sleep.deep), child: Container(color: Ax.ink)),
            if (sleep.rem > Duration.zero)
              Expanded(flex: flexOf(sleep.rem), child: Container(color: const Color(0xFF5B3FBF))),
            if (sleep.light > Duration.zero)
              Expanded(
                  flex: flexOf(sleep.light),
                  child: Container(color: Ax.faint)),
            if (sleep.awake > Duration.zero)
              Expanded(
                  flex: flexOf(sleep.awake),
                  child: Container(color: Ax.danger.withValues(alpha: 0.6))),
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
            style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
      ],
    );
  }
}
