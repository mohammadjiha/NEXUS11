import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../providers/wearables_provider.dart';

/// Real heart-rate detail — no simulated values. The "live" number is the
/// most recent actual reading from Apple Health / Health Connect,
/// re-queried on a timer (watches sync every few minutes at best, so this
/// re-checks rather than fabricates a value in between readings).
class HeartRateDetailScreen extends ConsumerStatefulWidget {
  const HeartRateDetailScreen({super.key});

  @override
  ConsumerState<HeartRateDetailScreen> createState() => _HeartRateDetailScreenState();
}

class _HeartRateDetailScreenState extends ConsumerState<HeartRateDetailScreen> {
  Timer? _refreshTimer;
  int _ticks = 0;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      ref.invalidate(heartRateProvider);
      // The chart and low/avg/high used to stay on the values from when the
      // screen opened while the big number kept moving. A full 24h re-read
      // every 2 minutes keeps them in step without hammering the store.
      if (++_ticks % 4 == 0) {
        ref.invalidate(heartRateSamplesProvider);
        ref.invalidate(heartRateRangeProvider);
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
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
          'heart_rate'.tr(context),
          style: TextStyle(
            fontSize: 19.sp,
            fontWeight: FontWeight.w800,
            color: Ax.ink,
            letterSpacing: -0.3,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: 5.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: 1.h),
            _buildHero(context, ref),
            SizedBox(height: 1.5.h),
            _buildHRChart(context, ref),
          ],
        ),
      ),
    );
  }

  Widget _buildHero(BuildContext context, WidgetRef ref) {
    final hrAsync = ref.watch(heartRateProvider);
    // From every reading in the window — the chart's list is thinned out and
    // would understate the high and overstate the low.
    final range = ref.watch(heartRateRangeProvider).asData?.value;

    return Container(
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
              const Icon(Icons.favorite_rounded, color: Colors.white, size: 14),
              SizedBox(width: 1.5.w),
              Text(
                'last_reading_label'.tr(context),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                  color: Colors.white.withValues(alpha: 0.6),
                  letterSpacing: 0.7,
                ),
              ),
            ],
          ),
          SizedBox(height: 0.5.h),
          hrAsync.when(
            data: (val) => Text(
              val?.toString() ?? '--',
              style: TextStyle(
                fontSize: 48.sp,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                letterSpacing: -2,
                height: 1,
              ),
            ),
            loading: () => SizedBox(
              width: 24.sp,
              height: 24.sp,
              child: const CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
            ),
            error: (_, _) => Text('--',
                style: TextStyle(fontSize: 48.sp, fontWeight: FontWeight.w900, color: Colors.white)),
          ),
          SizedBox(height: 0.3.h),
          Text(
            'bpm',
            style: TextStyle(fontSize: 12.5.sp, color: Colors.white.withValues(alpha: 0.6)),
          ),
          SizedBox(height: 2.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildHeroStat(range?.min.toString() ?? '--', 'today_low'.tr(context)),
              _buildHeroStat(range?.avg.toString() ?? '--', 'average_label'.tr(context)),
              _buildHeroStat(range?.max.toString() ?? '--', 'today_high'.tr(context)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroStat(String val, String label) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          val,
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Colors.white),
        ),
        SizedBox(height: 0.2.h),
        Text(
          label,
          style: TextStyle(fontSize: 12.5.sp, color: Colors.white.withValues(alpha: 0.5), fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _buildHRChart(BuildContext context, WidgetRef ref) {
    final samplesAsync = ref.watch(heartRateSamplesProvider);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.4.w),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Ax.surface,
        borderRadius: BorderRadius.circular(4.5.w),
        boxShadow: Ax.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'heart_rate_today'.tr(context),
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.ink),
          ),
          SizedBox(height: 0.5.h),
          Text(
            'last_24_hours'.tr(context),
            style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
          ),
          SizedBox(height: 2.h),
          samplesAsync.when(
            data: (samples) {
              if (samples.isEmpty) {
                return Padding(
                  padding: EdgeInsets.symmetric(vertical: 3.h),
                  child: Center(
                    child: Text(
                      'no_hr_data_today'.tr(context),
                      style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
                    ),
                  ),
                );
              }
              final maxVal = samples.map((s) => s.bpm).reduce((a, b) => a > b ? a : b).clamp(100, 220);
              return Column(
                children: [
                  SizedBox(
                    height: 10.h,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: samples.map((s) {
                        final color = s.bpm > 141
                            ? Ax.danger
                            : s.bpm > 100
                                ? Ax.orange
                                : s.bpm > 70
                                    ? Ax.blue
                                    : Ax.good;
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 0.3.w),
                            child: Container(
                              height: (s.bpm / maxVal) * 10.h,
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.vertical(top: Radius.circular(1.w)),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(DateFormat('h:mm a').format(samples.first.time),
                          style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
                      Text(DateFormat('h:mm a').format(samples.last.time),
                          style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
                    ],
                  ),
                ],
              );
            },
            loading: () => const Center(
                child: Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: CircularProgressIndicator(color: Ax.danger),
            )),
            error: (_, _) => Text('hr_data_error'.tr(context),
                style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
          ),
        ],
      ),
    );
  }
}
