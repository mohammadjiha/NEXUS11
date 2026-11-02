import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../../../core/design/nexus_athletic.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../../wearables/providers/wearables_provider.dart';
import '../../../wearables/steps/step_service.dart' show StepBackground;
import '../widgets/metric_detail_scaffold.dart';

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
  static const double _kTitle = 16.0;
  static const double _kBigNumber = 38.0;
  static const double _kBigCaption = 14.0;
  static const double _kTileValue = 18.0;
  static const double _kTileLabel = 11.5;
  static const double _kSection = 14.5;
  static const double _kNote = 11.5;

  /// Tile colours, taken straight from the reference: warm for energy, neutral
  /// for distance, blue for time.
  static const _kTimeBlue = Ax.blue;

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
        backgroundColor: Colors.white,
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
                      _ring(steps, goal),
                      SizedBox(height: 3.h),
                      _headline(steps, stepsAsync.isLoading, goal),
                      SizedBox(height: 3.h),
                      _tiles(estimate, watchKcal),
                      SizedBox(height: 1.6.h),
                      _estimateNote(estimate, watchKcal),
                      SizedBox(height: 3.h),
                      _settingsCard(context, cfg),
                      SizedBox(height: 3.h),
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

  Widget _topBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
      child: Row(
        children: [
          Pressable(
            // maybePop, not pop: if this is ever the first route in its
            // navigator, pop() throws and the button looks dead instead.
            onTap: () => Navigator.of(context).maybePop(),
            child: Container(
              width: 11.w,
              height: 11.w,
              decoration: const BoxDecoration(
                color: kMdFill,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              // arrow_back_rounded carries matchTextDirection, so it points the
              // right way under RTL without being flipped by hand.
              child: AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true, size: 15.sp, color: kMdInk),
            ),
          ),
          Expanded(
            child: Text(
              L.t('Steps Taken', 'الخطوات'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: _kTitle.sp,
                fontWeight: FontWeight.w900,
                color: kMdInk,
              ),
            ),
          ),
          // Balances the back button so the title stays centred. The goal
          // and the counting switches live in a card on the page itself.
          SizedBox(width: 11.w),
        ],
      ),
    );
  }

  // ── Ring ────────────────────────────────────────────────────────────────────

  Widget _ring(int steps, int goal) {
    final progress = (steps / goal).clamp(0.0, 1.0).toDouble();

    return Center(
      child: SizedBox(
        width: 56.w,
        height: 56.w,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size(56.w, 56.w),
              painter: _StepRingPainter(
                progress: progress,
                track: kMdFill,
                fill: kBrandOrange,
                // The tail past the goal, so a 14,000-step day still reads as
                // over target instead of looking identical to exactly 10,000.
                overflow: NexusPalette.ink,
                overflowProgress:
                    ((steps - goal) / goal).clamp(0.0, 1.0),
                strokeWidth: 5.w,
              ),
            ),
            Container(
              width: 30.w,
              height: 30.w,
              decoration: BoxDecoration(
                color: kMdFill,
                borderRadius: BorderRadius.circular(9.w),
              ),
              alignment: Alignment.center,
              child: AppGlyph(
                PhosphorIconsDuotone.personSimpleWalk,
                size: 30.sp,
                color: kMdInk,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Headline ────────────────────────────────────────────────────────────────

  Widget _headline(int steps, bool loading, int goal) {
    final pct = ((steps / goal) * 100).round();

    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            // '0', not '—': an em dash at 38sp black set as a solid bar.
            loading && steps == 0 ? '0' : _grouped(steps),
            style: TextStyle(
              fontSize: _kBigNumber.sp,
              fontWeight: FontWeight.w900,
              color: loading && steps == 0 ? kMdLine : kMdInk,
              letterSpacing: -1.5,
              height: 1,
            ),
          ),
        ),
        SizedBox(height: 0.8.h),
        Text(
          steps > 0
              ? L.t(
                  '$pct% of your ${_grouped(goal)} step goal',
                  '$pct% من هدفك ${_grouped(goal)} خطوة',
                )
              : L.t('total steps', 'إجمالي الخطوات'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: _kBigCaption.sp,
            fontWeight: FontWeight.w600,
            color: kMdMuted,
          ),
        ),
      ],
    );
  }

  // ── Tiles ───────────────────────────────────────────────────────────────────

  /// The three derived figures. A tile whose input is missing shows '--' and
  /// says why in the note below, rather than borrowing an average body.
  Widget _tiles(_StepEstimate e, int watchKcal) {
    // A watch that reported active energy has actually measured it; the
    // estimate is only for phones with nothing on the wrist.
    final kcal = watchKcal > 0 ? '$watchKcal' : (e.kcal?.toString() ?? '--');

    return Row(
      children: [
        Expanded(
          child: _tile(
            icon: PhosphorIconsDuotone.fire,
            color: kBrandOrange,
            value: kcal,
            label: L.t('kcal', 'سعرة'),
          ),
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: _tile(
            icon: PhosphorIconsDuotone.mapPin,
            color: kMdMuted,
            value: e.km != null ? e.km!.toStringAsFixed(1) : '--',
            label: L.t('kilometer', 'كيلومتر'),
          ),
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: _tile(
            icon: PhosphorIconsDuotone.clock,
            color: _kTimeBlue,
            value: e.minutes?.toString() ?? '--',
            label: L.t('minute', 'دقيقة'),
          ),
        ),
      ],
    );
  }

  Widget _tile({
    required DuoIcon icon,
    required Color color,
    required String value,
    required String label,
  }) {
    return Column(
      children: [
        Container(
          width: 13.w,
          height: 13.w,
          // Tinted tile, coloured glyph — three SOLID tiles in orange, grey
          // and royal blue read as three unrelated buttons.
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(4.w),
          ),
          alignment: Alignment.center,
          child: AppGlyph(
            icon,
            size: 17.sp,
            color: color == kBrandOrange ? Ax.orangeText : color,
          ),
        ),
        SizedBox(height: 1.2.h),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontSize: _kTileValue.sp,
              fontWeight: FontWeight.w900,
              // A missing figure is light, not a heavy black dash.
              color: value == '--' ? kMdLine : kMdInk,
              height: 1.1,
            ),
          ),
        ),
        SizedBox(height: 0.3.h),
        Text(
          label,
          style: TextStyle(
            fontSize: _kTileLabel.sp,
            fontWeight: FontWeight.w600,
            color: kMdMuted,
          ),
        ),
      ],
    );
  }

  /// Says out loud that three of the four numbers above are calculated, and
  /// what from — because a player who has just entered a new weight should
  /// know why the calories moved without them walking further.
  Widget _estimateNote(_StepEstimate e, int watchKcal) {
    final String text;
    if (!e.hasBody) {
      text = L.t(
        'Distance and calories need your height and weight. Add them to your '
            'profile and they will appear here.',
        'المسافة والسعرات تحتاجان طولك ووزنك. أضِفهما إلى ملفك لتظهرا هنا.',
      );
    } else if (watchKcal > 0) {
      text = L.t(
        'Calories are from your connected device. Distance and time are '
            'estimated from your steps, height and an average walking pace.',
        'السعرات من جهازك المرتبط. المسافة والوقت تقديرٌ من خطواتك وطولك '
            'وسرعة مشيٍ متوسطة.',
      );
    } else {
      text = L.t(
        'Only the step count is measured. Distance, calories and time are '
            'estimated from it using your height, weight and an average '
            'walking pace.',
        'عدد الخطوات وحده مقيس. المسافة والسعرات والوقت تقديرٌ محسوب منه '
            'باستخدام طولك ووزنك وسرعة مشيٍ متوسطة.',
      );
    }

    return Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: _kNote.sp,
        fontWeight: FontWeight.w500,
        color: kMdMuted,
        height: 1.5,
      ),
    );
  }

  // ── Settings: goal, background counting, alerts ─────────────────────────────

  Widget _settingsCard(BuildContext context, StepConfig cfg) {
    final notifier = ref.read(stepConfigProvider.notifier);

    Widget divider() =>
        const Divider(height: 1, thickness: 0.6, color: kMdLine);

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.6.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        border: Border.all(color: kMdLine, width: 0.8),
      ),
      child: Column(
        children: [
          _settingRow(
            icon: PhosphorIconsDuotone.flag,
            title: L.t('Daily goal', 'هدفك اليومي'),
            subtitle: L.t(
              '${_grouped(cfg.goal)} steps',
              '${_grouped(cfg.goal)} خطوة',
            ),
            trailing: Text(
              L.t('Change', 'تعديل'),
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
                color: Ax.orangeText,
              ),
            ),
            onTap: () => _pickGoal(context, cfg.goal),
          ),
          // Off on Android for now (StepBackground.androidEnabled).
          if (StepBackground.available) ...[
            divider(),
            _settingRow(
              icon: PhosphorIconsDuotone.bellRinging,
              title: L.t('Count with the app closed', 'العدّ والتطبيق مسكّر'),
              subtitle: Platform.isAndroid
                  ? L.t(
                      'An ongoing notification shows your steps live',
                      'إشعار ثابت بيبيّن خطواتك لحظة بلحظة',
                    )
                  : L.t(
                      'Your iPhone counts on its own; we check in the background',
                      'الآيفون بيعدّ لحاله، ونحنا منتابع بالخلفية',
                    ),
              trailing: Switch.adaptive(
                value: cfg.background,
                activeTrackColor: kBrandOrange,
                onChanged: (on) async {
                  final running = await notifier.setBackground(on);
                  if (on && !running && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          L.t(
                            'Allow "Physical activity" and notifications for Nexus in settings, then try again.',
                            'اسمح لنكسس بـ«النشاط البدني» والإشعارات من الإعدادات وجرّب مرة ثانية.',
                          ),
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
          ],
          divider(),
          _settingRow(
            icon: PhosphorIconsDuotone.megaphone,
            title: L.t('Walking alerts', 'تنبيهات المشي'),
            subtitle: L.t(
              'Halfway, goal reached, 8 pm reminder, sitting too long',
              'نص الطريق، وصلت هدفك، تذكير ٨ المسا، قاعد كتير',
            ),
            trailing: Switch.adaptive(
              value: cfg.alerts,
              activeTrackColor: kBrandOrange,
              onChanged: (on) => notifier.setAlerts(on),
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingRow({
    required DuoIcon icon,
    required String title,
    required String subtitle,
    required Widget trailing,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.4.h),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: kMdFill,
                borderRadius: BorderRadius.circular(3.w),
              ),
              alignment: Alignment.center,
              child: AppGlyph(icon, size: 15.sp, color: kMdInk),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                      color: kMdInk,
                    ),
                  ),
                  SizedBox(height: 0.2.h),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w500,
                      color: kMdMuted,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 2.w),
            trailing,
          ],
        ),
      ),
    );
  }

  /// Bottom sheet: common goals as chips, plus −/+ in steps of 500.
  Future<void> _pickGoal(BuildContext context, int current) async {
    const presets = [5000, 6000, 7500, 8000, 10000, 12000, 15000, 20000];
    var value = current;

    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void bump(int by) => setSheet(
            () => value = (value + by).clamp(kMinStepGoal, kMaxStepGoal),
          );

          Widget round(DuoIcon icon, VoidCallback onTap) => Pressable(
            onTap: onTap,
            child: Container(
              width: 12.w,
              height: 12.w,
              decoration: const BoxDecoration(
                color: kMdFill,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: AppGlyph(icon, size: 18.sp, color: kMdInk),
            ),
          );

          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 2.h),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    L.t('Your daily step goal', 'هدفك اليومي للخطوات'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: kMdInk,
                    ),
                  ),
                  SizedBox(height: 2.4.h),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      round(PhosphorIconsDuotone.minus, () => bump(-500)),
                      SizedBox(width: 6.w),
                      Text(
                        _grouped(value),
                        style: TextStyle(
                          fontSize: 30.sp,
                          fontWeight: FontWeight.w900,
                          color: kMdInk,
                          letterSpacing: -1,
                        ),
                      ),
                      SizedBox(width: 6.w),
                      round(PhosphorIconsDuotone.plus, () => bump(500)),
                    ],
                  ),
                  SizedBox(height: 2.4.h),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 2.w,
                    runSpacing: 1.h,
                    children: [
                      for (final p in presets)
                        Pressable(
                          onTap: () => setSheet(() => value = p),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 3.6.w,
                              vertical: 1.h,
                            ),
                            decoration: BoxDecoration(
                              color: value == p ? kMdInk : kMdFill,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              _grouped(p),
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w800,
                                color: value == p ? Colors.white : kMdInk,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SizedBox(height: 1.6.h),
                  Text(
                    L.t(
                      'Not sure? 7,000–10,000 a day is a solid target for most adults.',
                      'مش متأكد؟ ٧٬٠٠٠ – ١٠٬٠٠٠ خطوة باليوم هدف ممتاز لأغلب الناس.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      color: kMdMuted,
                      height: 1.5,
                    ),
                  ),
                  SizedBox(height: 2.4.h),
                  SizedBox(
                    height: 6.4.h,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(ctx).pop(value),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kBrandOrange,
                        foregroundColor: Ax.onOrange,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      child: Text(
                        L.t('Save goal', 'احفظ الهدف'),
                        style: TextStyle(
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (!mounted) return;
    if (picked != null && picked != current) {
      await ref.read(stepConfigProvider.notifier).setGoal(picked);
    }
  }

  // ── Stats ───────────────────────────────────────────────────────────────────

  Widget _statsCard(int liveSteps, int goal) {
    final historyAsync = ref.watch(stepsHistoryProvider(_days));

    return Container(
      padding: EdgeInsets.fromLTRB(4.w, 2.4.h, 4.w, 2.4.h),
      decoration: BoxDecoration(
        color: kMdFill,
        borderRadius: BorderRadius.circular(6.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L.t('Steps Stats', 'إحصاءات الخطوات'),
            style: TextStyle(
              fontSize: _kSection.sp,
              fontWeight: FontWeight.w900,
              color: kMdInk,
            ),
          ),
          SizedBox(height: 1.8.h),
          _rangeTabs(),
          SizedBox(height: 2.4.h),
          historyAsync.when(
            loading: () => SizedBox(
              height: 18.h,
              child: const Center(child: CircularProgressIndicator()),
            ),
            error: (err, stack) => SizedBox(
              height: 18.h,
              child: Center(
                child: Text(
                  L.t('Could not read your history.', 'تعذّر قراءة سجلّك.'),
                  style: TextStyle(fontSize: 12.5.sp, color: kMdMuted),
                ),
              ),
            ),
            data: (history) => _chart(history, liveSteps, goal),
          ),
        ],
      ),
    );
  }

  /// Two tabs, not the shared MetricRangeTabs strip: that one offers 1y and
  /// All, and this data does not go back that far.
  Widget _rangeTabs() {
    Widget tab(int days, String label) {
      final selected = _days == days;
      return Expanded(
        child: Pressable(
          onTap: () => setState(() => _days = days),
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 1.1.h),
            decoration: BoxDecoration(
              color: selected ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(3.w),
              boxShadow: selected ? Ax.cardShadow : const [],
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w800,
                color: selected ? kMdInk : kMdMuted,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(1.2.w),
      decoration: BoxDecoration(
        color: kMdFill,
        borderRadius: BorderRadius.circular(4.w),
      ),
      // Pinned LTR: these are a left-to-right time axis in Latin script, and
      // under the app's RTL Directionality the row came out reversed.
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: [tab(7, '1w'), tab(30, '1m')]),
      ),
    );
  }

  Widget _chart(Map<String, int> rawHistory, int liveSteps, int goal) {
    final now = DateTime.now();

    // Today's bar comes from the LIVE count, not from the stored history.
    //
    // The store is written every 20 seconds at most (see StepTracker), so
    // without this the chart's last bar would visibly lag the big number
    // above it — two figures for the same day, disagreeing on screen.
    final history = Map<String, int>.from(rawHistory);
    if (liveSteps > 0) {
      final todayKey =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final stored = history[todayKey] ?? 0;
      if (liveSteps > stored) history[todayKey] = liveSteps;
    }

    if (history.isEmpty) {
      return _emptyHistory();
    }

    final bars = <_DayBar>[];
    for (int i = _days - 1; i >= 0; i--) {
      final day = DateTime(now.year, now.month, now.day - i);
      final key =
          '${day.year}-${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}';
      // Absent, not zero — see stepsHistoryProvider.
      bars.add(_DayBar(day: day, steps: history[key]));
    }

    final measured = bars.where((b) => b.steps != null).toList();
    final total = measured.fold<int>(0, (s, b) => s + b.steps!);
    final average = measured.isEmpty ? 0 : (total / measured.length).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 18.h,
          child: _StepBars(bars: bars, goal: goal),
        ),
        SizedBox(height: 2.h),
        Row(
          children: [
            Expanded(
              child: _summary(
                L.t('Total', 'الإجمالي'),
                _grouped(total),
              ),
            ),
            Expanded(
              child: _summary(
                L.t('Daily average', 'المعدّل اليومي'),
                _grouped(average),
              ),
            ),
            Expanded(
              child: _summary(
                L.t('Days tracked', 'أيام مسجّلة'),
                '${measured.length}',
              ),
            ),
          ],
        ),
        if (measured.length < _days) ...[
          SizedBox(height: 1.4.h),
          Text(
            L.t(
              'Days with no bar were not tracked. Nexus started keeping a '
                  'daily record from the day you updated the app.',
              'الأيام بلا عمود لم تُسجَّل. بدأ نكسس بحفظ سجلٍّ يومي من يوم '
                  'تحديثك للتطبيق.',
            ),
            style: TextStyle(
              fontSize: _kNote.sp,
              fontWeight: FontWeight.w500,
              color: kMdMuted,
              height: 1.5,
            ),
          ),
        ],
      ],
    );
  }

  Widget _summary(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: kMdInk,
              height: 1.1,
            ),
          ),
        ),
        SizedBox(height: 0.3.h),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: _kTileLabel.sp,
            fontWeight: FontWeight.w600,
            color: kMdMuted,
          ),
        ),
      ],
    );
  }

  Widget _emptyHistory() {
    return SizedBox(
      height: 18.h,
      child: Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppGlyph(PhosphorIconsDuotone.chartBar, size: 24.sp, color: kBrandOrange),
              SizedBox(height: 1.2.h),
              Text(
                L.t('No history yet', 'لا يوجد سجلّ بعد'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: kMdInk,
                ),
              ),
              SizedBox(height: 0.6.h),
              Text(
                L.t(
                  'Your steps are recorded once a day. Come back tomorrow to '
                      'see the chart fill in.',
                  'تُسجَّل خطواتك مرّةً كل يوم. عُد غداً لترى الرسم يمتلئ.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w500,
                  color: kMdMuted,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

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
}

// ── Estimates ────────────────────────────────────────────────────────────────

/// Distance, energy and time worked out from a step count.
///
/// Every field is nullable and stays null when its input is missing. There is
/// no default body here on purpose: a 1.5 m player and a 2 m player walking
/// the same 5,000 steps do not cover the same ground, and printing one number
/// for both is a guess wearing a decimal point.
class _StepEstimate {
  const _StepEstimate({
    required this.km,
    required this.kcal,
    required this.minutes,
    required this.hasBody,
  });

  final double? km;
  final int? kcal;
  final int? minutes;

  /// Whether height and weight were both available.
  final bool hasBody;

  factory _StepEstimate.from({
    required int steps,
    required double heightCm,
    required double weightKg,
  }) {
    if (steps <= 0) {
      return const _StepEstimate(
        km: null,
        kcal: null,
        minutes: null,
        hasBody: true,
      );
    }

    final hasHeight = heightCm > 50 && heightCm < 260;
    final hasWeight = weightKg > 20 && weightKg < 400;

    // Walking stride ≈ 0.415 × height. A widely used approximation, and the
    // only one available without a GPS track to measure against.
    final double? km = hasHeight ? (steps * heightCm * 0.415) / 100000 : null;

    // Net walking cost ≈ 0.5 kcal per kg of body weight per kilometre. "Net"
    // meaning above resting, which is what "calories burned" is taken to mean.
    final int? kcal = (km != null && hasWeight)
        ? (km * weightKg * 0.5).round()
        : null;

    // Average walking cadence ≈ 100 steps per minute. The weakest of the
    // three: it counts steps taken pacing a kitchen as walking minutes.
    final minutes = (steps / 100).round();

    return _StepEstimate(
      km: km,
      kcal: kcal,
      minutes: minutes > 0 ? minutes : null,
      hasBody: hasHeight && hasWeight,
    );
  }
}

// ── Painting ─────────────────────────────────────────────────────────────────

/// Today's progress as an arc, starting at 12 o'clock and running clockwise.
class _StepRingPainter extends CustomPainter {
  _StepRingPainter({
    required this.progress,
    required this.overflowProgress,
    required this.track,
    required this.fill,
    required this.overflow,
    required this.strokeWidth,
  });

  final double progress;
  final double overflowProgress;
  final Color track;
  final Color fill;
  final Color overflow;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      strokeWidth / 2,
      strokeWidth / 2,
      size.width - strokeWidth,
      size.height - strokeWidth,
    );
    const start = -math.pi / 2;

    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, start, math.pi * 2, false, base..color = track);

    if (progress > 0) {
      canvas.drawArc(
        rect,
        start,
        math.pi * 2 * progress,
        false,
        base..color = fill,
      );
    }

    // Drawn OVER the goal arc, from 12 o'clock again, so the second lap reads
    // as a second lap rather than as a longer first one.
    if (overflowProgress > 0) {
      canvas.drawArc(
        rect,
        start,
        math.pi * 2 * overflowProgress,
        false,
        base..color = overflow,
      );
    }
  }

  @override
  bool shouldRepaint(_StepRingPainter old) =>
      old.progress != progress ||
      old.overflowProgress != overflowProgress ||
      old.fill != fill;
}

/// One day of the chart. [steps] is null when nothing measured that day.
class _DayBar {
  const _DayBar({required this.day, required this.steps});
  final DateTime day;
  final int? steps;
}

/// Daily bars, with a dashed line at the goal.
///
/// Bars rather than the reference's smooth area chart: that one plots a running
/// total through a single day against the same curve for the day before, and
/// neither source here reports WHEN a step was taken — only how many there
/// were by the end of the day. A line drawn through daily totals would imply
/// an intraday shape that was never measured.
class _StepBars extends StatelessWidget {
  const _StepBars({required this.bars, required this.goal});

  final List<_DayBar> bars;
  final int goal;

  @override
  Widget build(BuildContext context) {
    final measured = bars.where((b) => b.steps != null).map((b) => b.steps!);
    // The goal is always in range, so a quiet week still reads as a quiet week
    // instead of rescaling itself into looking like a good one.
    final peak = math.max(
      goal,
      measured.isEmpty ? goal : measured.reduce(math.max),
    );

    // Labels only on the ends and the middle; thirty of them would be a smear.
    final labelled = <int>{0, bars.length ~/ 2, bars.length - 1};

    return Directionality(
      // The x-axis runs old → new left to right, like every other chart here.
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final gap = bars.length > 10 ? 0.6.w : 1.4.w;
          final labelHeight = 2.2.h;
          final chartHeight = constraints.maxHeight - labelHeight;

          return Stack(
            children: [
              // The goal line, behind the bars.
              Positioned(
                left: 0,
                right: 0,
                top: chartHeight * (1 - goal / peak),
                child: CustomPaint(
                  size: Size(constraints.maxWidth, 1),
                  painter: _DashedLinePainter(color: kMdLine),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (int i = 0; i < bars.length; i++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: gap / 2),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            SizedBox(
                              height: chartHeight,
                              child: _bar(bars[i], peak, chartHeight),
                            ),
                            SizedBox(
                              height: labelHeight,
                              child: labelled.contains(i)
                                  ? FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        '${bars[i].day.day}/'
                                        '${bars[i].day.month}',
                                        style: TextStyle(
                                          fontSize: 9.5.sp,
                                          fontWeight: FontWeight.w600,
                                          color: kMdMuted,
                                        ),
                                      ),
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _bar(_DayBar bar, int peak, double chartHeight) {
    // Untracked: a hollow stub at the bottom. Not a full-height grey bar,
    // which would read as a huge day, and not nothing at all, which would
    // silently shift every other bar sideways.
    if (bar.steps == null) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          height: 0.5.h,
          decoration: BoxDecoration(
            color: kMdLine,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
      );
    }

    // A minimum so a 200-step day is still visible as a day that happened.
    final h = math.max(
      0.8.h,
      chartHeight * (bar.steps! / peak).clamp(0.0, 1.0),
    );

    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        height: h,
        decoration: BoxDecoration(
          // Goal met is the brand orange; short of it is a muted version of
          // the same colour, so the bar says whether the day landed without
          // needing a second colour or a legend.
          color: bar.steps! >= goal
              ? kBrandOrange
              : kBrandOrange.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  _DashedLinePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;

    const dash = 4.0;
    const space = 4.0;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(math.min(x + dash, size.width), 0),
        paint,
      );
      x += dash + space;
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter old) => old.color != color;
}
