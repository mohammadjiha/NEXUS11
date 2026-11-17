import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../../wearables/providers/wearables_provider.dart';
import '../../../wearables/steps/step_service.dart' show StepBackground;
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'steps_detail_screen/top_bar.dart';
part 'steps_detail_screen/stats_card.dart';
part 'steps_detail_screen/step_estimate.dart';

/// Steps Taken — today's count against the goal, what it works out to, and how
/// the last week or month looked.
///
/// Built as its own Scaffold rather than on MetricDetailScaffold: that scaffold
/// leads with an icon and a headline number, and this screen leads with a ring.
///
/// WHAT IS MEASURED AND WHAT IS ESTIMATED
/// ──────────────────────────────────────
/// Only the step count is measured. The reference sheet puts kcal, kilometres
/// and minutes beside it as though all four came off a sensor; on this phone
/// they do not. Distance and energy are computed from the player's own height
/// and weight, and time from an average walking cadence — so they are labelled
/// as estimates and disappear entirely when the body metrics they need are
/// missing, rather than quietly falling back to an average stranger.
///
/// Active energy from a connected watch IS measured, and is preferred over the
/// estimate whenever a watch has reported any.
class StepsDetailScreen extends ConsumerStatefulWidget {
  const StepsDetailScreen({super.key});

  @override
  ConsumerState<StepsDetailScreen> createState() => _StepsDetailScreenState();
}

class _StepsDetailScreenState extends ConsumerState<StepsDetailScreen> {
  /// 7 or 30. Not offered longer: the history comes from at most 31 per-day
  /// platform queries plus a local log that starts the day the app is updated,
  /// so a "1y" tab would be a mostly-empty chart with a confident label.
  int _days = 7;

  // ── Type scale ──────────────────────────────────────────────────────────────
  static const double _kTileValue = 18.0;

  static const double _kTileLabel = 11.5;

  static const double _kSection = 14.5;

  static const double _kNote = 11.5;

  @override
  Widget build(BuildContext context) {
    final stepsAsync = ref.watch(stepsProvider);
    final steps = stepsAsync.asData?.value ?? 0;
    final metrics = ref.watch(bodyMetricsProvider).value ?? const BodyMetrics();
    final watchKcal = ref.watch(activeEnergyProvider).asData?.value ?? 0;
    final goal = ref.watch(stepGoalProvider);
    final cfg = ref.watch(stepConfigProvider);

    final estimate = _StepEstimate.from(
      steps: steps,
      heightCm: metrics.height,
      weightKg: metrics.weight,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(context),
              Expanded(
                child: SingleChildScrollView(
                  // Not the PrimaryScrollController: this page is pushed over
                  // other live scrollables, and sharing one hands the new page
                  // the old page's offset.
                  primary: false,
                  padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _heroCard(steps, stepsAsync.isLoading, goal),
                      SizedBox(height: 1.6.h),
                      _tiles(estimate, watchKcal),
                      SizedBox(height: 1.4.h),
                      _estimateNote(estimate, watchKcal),
                      SizedBox(height: 2.2.h),
                      _settingsCard(context, cfg),
                      SizedBox(height: 1.6.h),
                      _statsCard(steps, goal),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Chrome ──────────────────────────────────────────────────────────────────

  /// 2574 → "2,574". intl's NumberFormat would localise the digits to Arabic-
  /// Indic under an ar locale, and every other number on this screen is Latin.
  static String _grouped(int n) {
    final s = n.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return n < 0 ? '-$buf' : buf.toString();
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}

// ── Estimates ────────────────────────────────────────────────────────────────
