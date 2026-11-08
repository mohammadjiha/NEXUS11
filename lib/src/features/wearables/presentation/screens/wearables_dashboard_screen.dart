import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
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
    } catch (caught) {
      logIgnoredError(caught, 'wearables.wearables_dashboard_screen');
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
      backgroundColor: Hp.ground,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 0),
              child: Row(
                children: [
                  _chip(
                    label: MaterialLocalizations.of(context).backButtonTooltip,
                    onTap: () => Navigator.pop(context),
                    // AppGlyph mirrors arrowLeft in Arabic on its own.
                    child: AppGlyph(PhosphorIconsDuotone.arrowLeft, size: 16.sp, color: Hp.ink),
                  ),
                  Expanded(
                    child: Text(
                      'health_dashboard_title'.tr(context),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  _chip(
                    label: 'sync_updated'.tr(context),
                    onTap: _syncing ? null : () => _sync(),
                    child: _syncing
                        ? SizedBox(
                            width: 15.sp,
                            height: 15.sp,
                            child: const CircularProgressIndicator(strokeWidth: 2, color: Hp.orange),
                          )
                        : AppGlyph(PhosphorIconsDuotone.arrowsClockwise, size: 16.sp, color: Hp.ink),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: Hp.orange,
                onRefresh: () => _sync(showFeedback: false),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 5.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeartRateCard(context, ref),
                      SizedBox(height: 1.6.h),
                      _buildActivityRow(context, ref),
                      SizedBox(height: 1.6.h),
                      _buildSleepCard(context, ref),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A round header button: the same chip as the connect screen's back.
  Widget _chip({required String label, required VoidCallback? onTap, required Widget child}) =>
      Semantics(
        button: true,
        label: label,
        child: SizedBox(
          width: 12.w,
          height: 12.w,
          child: Material(
            color: Hp.surface,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, child: Center(child: child)),
          ),
        ),
      );

  /// An icon in a soft indigo square, as on the connect screen.
  Widget _iconTile(DuoIcon icon, {Color fg = Hp.orange, Color bg = Hp.orangeBg, double? box}) =>
      Container(
        width: box ?? 10.w,
        height: box ?? 10.w,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(3.w)),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: 16.sp, color: fg),
      );

  Widget _buildHeartRateCard(BuildContext context, WidgetRef ref) {
    final hrAsync = ref.watch(heartRateProvider);
    final myMetrics = ref.watch(myHealthMetricsStreamProvider);
    final muted = TextStyle(fontSize: 12.5.sp, color: Hp.onHeroMuted, height: 1.5);

    // Navy, like the home header — the red block read as an alarm even
    // when nothing was wrong.
    return Material(
      color: Hp.hero,
      borderRadius: BorderRadius.circular(5.w),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const HeartRateDetailScreen()),
        ),
        child: Padding(
          padding: EdgeInsets.all(4.5.w),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _iconTile(PhosphorIconsDuotone.heartbeat,
                      fg: Hp.onHeroAccent, bg: Hp.heroRaised),
                  SizedBox(width: 2.5.w),
                  Expanded(
                    child: Text(
                      'heart_rate'.tr(context),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  AppGlyph(PhosphorIconsDuotone.caretRight, size: 15.sp, color: Hp.onHeroMuted),
                ],
              ),
              SizedBox(height: 2.2.h),
              hrAsync.when(
                data: (val) => val == null
                    // Nothing read yet: say so in words, not a 42sp "--"
                    // that drew as an empty white bar.
                    ? Text(
                        'no_data_available'.tr(context),
                        style: TextStyle(
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            val.toString(),
                            style: TextStyle(
                              fontSize: 40.sp,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: -1.5,
                              height: 1,
                            ),
                          ),
                          SizedBox(width: 1.5.w),
                          Text('bpm',
                              style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                  color: Hp.onHeroAccent)),
                        ],
                      ),
                loading: () => SizedBox(
                  width: 20.sp,
                  height: 20.sp,
                  child: const CircularProgressIndicator(color: Hp.onHeroAccent, strokeWidth: 2),
                ),
                error: (_, _) => Text(
                  'no_data_available'.tr(context),
                  style: TextStyle(
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              SizedBox(height: 1.h),
              myMetrics.when(
                data: (data) {
                  final updatedAt = data?['updatedAt'];
                  if (updatedAt == null) {
                    return Text('tap_sync_for_latest'.tr(context), style: muted);
                  }
                  final dt = (updatedAt as dynamic).toDate() as DateTime;
                  return Text(
                    '${'last_sync_label'.tr(context)}${DateFormat('h:mm a').format(dt)}',
                    style: muted,
                  );
                },
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),
            ],
          ),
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
    return Row(
      children: [
        Expanded(
          child: _statTile(
            icon: PhosphorIconsDuotone.personSimpleWalk,
            label: 'wearables_steps_today'.tr(context),
            // 0 is "no data", not "no steps": not measured yet.
            value: (steps ?? 0) > 0 ? fmt.format(steps) : null,
          ),
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: _statTile(
            icon: PhosphorIconsDuotone.fire,
            label: 'wearables_active_kcal'.tr(context),
            value: kcal > 0 ? fmt.format(kcal) : null,
            unit: 'kcal',
          ),
        ),
      ],
    );
  }

  /// [value] null means nothing was read: the tile says so in words
  /// instead of a heavy "--".
  Widget _statTile({
    required DuoIcon icon,
    required String label,
    required String? value,
    String? unit,
  }) {
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _iconTile(icon),
          SizedBox(height: 1.4.h),
          Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: Hp.muted,
            ),
          ),
          SizedBox(height: 0.6.h),
          if (value == null)
            Text(
              'no_data_available'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: Hp.faint,
                height: 1.4,
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(
                    value,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 22.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                      letterSpacing: -0.6,
                      height: 1,
                    ),
                  ),
                ),
                if (unit != null) ...[
                  SizedBox(width: 1.w),
                  Text(unit, style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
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
      padding: EdgeInsets.all(4.5.w),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _iconTile(PhosphorIconsDuotone.moon),
              SizedBox(width: 2.5.w),
              Text(
                'last_night_sleep'.tr(context),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          sleepAsync.when(
            data: (sleep) {
              if (sleep == null) {
                return Container(
                  padding: EdgeInsets.all(3.5.w),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppGlyph(PhosphorIconsDuotone.info, size: 16.sp, color: Hp.muted),
                      SizedBox(width: 2.w),
                      Expanded(
                        child: Text(
                          'no_sleep_data'.tr(context),
                          style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.6),
                        ),
                      ),
                    ],
                  ),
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
                    'excellent': Hp.goodText,
                    'good': Hp.orangeText,
                    'poor': Hp.danger,
                  }[sleep.quality] ??
                  Hp.muted;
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
                          color: Hp.ink,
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
                            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                        Text('${'wake_time_label'.tr(context)}${DateFormat('h:mm a').format(sleep.wakeTime!)}',
                            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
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
                        _sleepStageLegend('sleep_stage_deep'.tr(context), sleep.deep, Hp.ink),
                        _sleepStageLegend('REM', sleep.rem, Hp.orange),
                        _sleepStageLegend('sleep_stage_light'.tr(context), sleep.light, Hp.faint),
                        if (sleep.awake > Duration.zero)
                          _sleepStageLegend('sleep_stage_awake'.tr(context), sleep.awake, Hp.danger),
                      ],
                    ),
                  ],
                ],
              );
            },
            loading: () => const Center(
                child: Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: CircularProgressIndicator(color: Hp.orange),
            )),
            error: (_, _) => Text('sleep_data_error'.tr(context),
                style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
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
              Expanded(flex: flexOf(sleep.deep), child: Container(color: Hp.ink)),
            if (sleep.rem > Duration.zero)
              Expanded(flex: flexOf(sleep.rem), child: Container(color: Hp.orange)),
            if (sleep.light > Duration.zero)
              Expanded(
                  flex: flexOf(sleep.light),
                  child: Container(color: Hp.faint)),
            if (sleep.awake > Duration.zero)
              Expanded(
                  flex: flexOf(sleep.awake),
                  child: Container(color: Hp.danger.withValues(alpha: 0.6))),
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
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
      ],
    );
  }
}
