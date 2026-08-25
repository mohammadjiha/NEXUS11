import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../providers/dashboard_providers.dart';

/// Macro split over a range, from the grams daily_meal_plan_screen already
/// records per day.
///
/// The reference legend reads Fat / Protein / Carbs / **Macro**, which is a
/// category error — fat, protein and carbs ARE the macros, so the fourth bar
/// has nothing distinct to measure. This shows the three real ones.
///
/// Built as its own Scaffold rather than on MetricDetailScaffold: the reference
/// puts a left-aligned title with the range selector beside it, and the shared
/// scaffold centres the title and stacks a headline number under it. Forcing
/// one into the other would have meant fighting both.
// ── Sizing ───────────────────────────────────────────────────────────────────
//
// This screen reads MediaQuery directly instead of using Sizer's .w/.h/.sp.
// Sizer was ruled out as the cause of the blank page (it was not), but the
// explicit form stayed: it is one function call with a visible source, and it
// made the DBG readout that eventually cracked this possible.
//
// Top-level rather than methods on the State, because _BarColumn is its own
// widget and cannot reach into the State to size itself.
double _w(BuildContext c, double percent) =>
    MediaQuery.sizeOf(c).width * percent / 100;

double _h(BuildContext c, double percent) =>
    MediaQuery.sizeOf(c).height * percent / 100;

/// Sizer's .sp is roughly a percentage of the shorter side; 390 is the width
/// of the phone the type scale was tuned on, so this keeps text where it was.
double _sp(BuildContext c, double value) =>
    value * (MediaQuery.sizeOf(c).width / 390);

class MacroDetailScreen extends ConsumerStatefulWidget {
  const MacroDetailScreen({super.key});

  @override
  ConsumerState<MacroDetailScreen> createState() => _MacroDetailScreenState();
}

class _MacroDetailScreenState extends ConsumerState<MacroDetailScreen> {

  KcalRange _range = KcalRange.month;

  // ── Type scale ──────────────────────────────────────────────────────────────
  static const double _kTitle = 23.0;
  static const double _kSubtitle = 13.0;
  static const double _kLegend = 14.0;
  static const double _kBarPct = 12.5;

  static const _rangeLabels = <KcalRange, String>{
    KcalRange.week: '1w',
    KcalRange.month: '1m',
    KcalRange.year: '1y',
    KcalRange.all: 'All',
  };

  @override
  Widget build(BuildContext context) {
    final totals = ref.watch(macroTotalsProvider(_range));
    final gUnit = L.t('g', 'غ');

    final bars = <_Bar>[
      _Bar(
        label: L.t('Protein', 'بروتين'),
        grams: totals.protein,
        share: totals.share(totals.protein),
        color: NexusPalette.protein,
        icon: Icons.egg_alt_rounded,
      ),
      _Bar(
        label: L.t('Carbs', 'كربوهيدرات'),
        grams: totals.carbs,
        share: totals.share(totals.carbs),
        color: NexusPalette.carbs,
        icon: Icons.bakery_dining_rounded,
      ),
      _Bar(
        label: L.t('Fat', 'دهون'),
        grams: totals.fat,
        share: totals.share(totals.fat),
        color: NexusPalette.fat,
        icon: Icons.opacity_rounded,
      ),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: Colors.white,
        // No scroll view: the content is a fixed set — a button, a title,
        // three bars, three rows and a note — and fits without one.
        //
        // A long hunt blamed the scrollable for this page rendering blank. It
        // was not the scrollable. See _BarColumn: a FractionallySizedBox was
        // asking for a fraction of an unbounded height, and the chart it
        // failed to lay out was tall enough to push everything after it off
        // the screen.
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              _w(context, 5.5),
              _h(context, 1),
              _w(context, 5.5),
              _h(context, 2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _topBar(context),
                SizedBox(height: _h(context, 2)),
                _titleRow(context, totals, gUnit),
                SizedBox(height: _h(context, 3)),

                // A measured height, not Expanded.
                //
                // Expanded was the last flexible thing left in a layout that
                // has already refused to behave on this route, and the result
                // was a chart with no height and text stacked on itself. A
                // plain number cannot be negotiated away.
                _bars(context, bars),

                SizedBox(height: _h(context, 3)),

                // Bars and legend are drawn in BOTH states. An earlier version
                // replaced everything with an empty-state card when nothing was
                // logged, which is how a page ends up showing a title and
                // nothing else. Empty bars and a legend of zeroes still say
                // what the screen measures.
                _legend(context, bars, gUnit),
                SizedBox(height: _h(context, 1)),
                totals.isEmpty ? _emptyNote(context) : _weightNote(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Chrome ──────────────────────────────────────────────────────────────────

  Widget _topBar(BuildContext context) {
    return Row(
      children: [
        GestureDetector(
          // maybePop, not pop: if this screen is ever the first route in its
          // navigator, pop() throws and the button appears dead. maybePop
          // simply does nothing, which is at least honest.
          onTap: () => Navigator.of(context).maybePop(),
          // Opaque so the whole circle is tappable, not just the glyph. A
          // GestureDetector over a Container with no behavior only receives
          // taps that land on painted pixels.
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: _w(context, 11),
            height: _w(context, 11),
            decoration: const BoxDecoration(
              color: NexusPalette.fill,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.arrow_back_rounded,
              size: _sp(context, 18),
              color: NexusPalette.ink,
            ),
          ),
        ),
      ],
    );
  }

  Widget _titleRow(BuildContext context, MacroTotals totals, String gUnit) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                L.t('Macro Stats', 'الماكروز'),
                style: TextStyle(
                  fontSize: _sp(context, _kTitle),
                  fontWeight: FontWeight.w800,
                  color: NexusPalette.ink,
                  letterSpacing: -0.5,
                  height: 1.2,
                ),
                strutStyle: StrutStyle(
                  fontSize: _sp(context, _kTitle),
                  height: 1.2,
                  forceStrutHeight: true,
                ),
              ),
              SizedBox(height: _h(context, 0.5)),
              Text(
                totals.isEmpty
                    ? L.t('Nothing logged in this range.',
                        'لا تسجيل في هذه المدة.')
                    : L.t(
                        '${totals.total}$gUnit across ${totals.days} '
                            'logged day(s).',
                        '${totals.total}$gUnit خلال ${totals.days} '
                            'يوماً مسجّلاً.',
                      ),
                style: TextStyle(
                  fontSize: _sp(context, _kSubtitle),
                  fontWeight: FontWeight.w500,
                  color: NexusPalette.muted,
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: _w(context, 2)),
        _rangeChip(context),
      ],
    );
  }

  Widget _rangeChip(BuildContext context) {
    return PopupMenuButton<KcalRange>(
      onSelected: (r) => setState(() => _range = r),
      initialValue: _range,
      color: Colors.white,
      elevation: 8,
      position: PopupMenuPosition.under,
      constraints: BoxConstraints(minWidth: _w(context, 30)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(_w(context, 4))),
      itemBuilder: (context) => [
        for (final entry in _rangeLabels.entries)
          PopupMenuItem<KcalRange>(
            value: entry.key,
            height: _h(context, 5),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    entry.value,
                    style: TextStyle(
                      fontSize: _sp(context, 13),
                      fontWeight: entry.key == _range
                          ? FontWeight.w800
                          : FontWeight.w600,
                      color: entry.key == _range
                          ? NexusPalette.ink
                          : NexusPalette.muted,
                    ),
                  ),
                ),
                if (entry.key == _range)
                  Icon(Icons.check_rounded,
                      size: _sp(context, 16), color: NexusPalette.brand),
              ],
            ),
          ),
      ],
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: _w(context, 3.5), vertical: _h(context, 1)),
        decoration: BoxDecoration(
          color: NexusPalette.fill,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.calendar_today_rounded,
                size: _sp(context, 13), color: NexusPalette.ink),
            SizedBox(width: _w(context, 1.8)),
            Text(
              _rangeLabels[_range] ?? '',
              style: TextStyle(
                fontSize: _sp(context, 12.5),
                fontWeight: FontWeight.w700,
                color: NexusPalette.ink,
              ),
            ),
            Icon(Icons.keyboard_arrow_down_rounded,
                size: _sp(context, 16), color: NexusPalette.muted),
          ],
        ),
      ),
    );
  }

  // ── Chart ───────────────────────────────────────────────────────────────────

  Widget _bars(BuildContext context, List<_Bar> bars) {
    return SizedBox(
      // 28% of the screen: tall enough for the tallest bar to carry its icon
      // and percentage, short enough that the legend and the note below still
      // fit without scrolling.
      height: _h(context, 28),
      width: double.infinity,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < bars.length; i++) ...[
            if (i > 0) SizedBox(width: _w(context, 3)),
            Expanded(child: _BarColumn(bar: bars[i], pctSize: _kBarPct)),
          ],
        ],
      ),
    );
  }

  Widget _legend(BuildContext context, List<_Bar> bars, String gUnit) {
    return Column(
      children: [
        for (var i = 0; i < bars.length; i++)
          Container(
            padding: EdgeInsets.symmetric(vertical: _h(context, 1.5)),
            decoration: BoxDecoration(
              border: i == 0
                  ? null
                  : Border(
                      top: BorderSide(color: NexusPalette.line, width: 0.5)),
            ),
            child: Row(
              children: [
                Container(
                  width: _w(context, 2.6),
                  height: _w(context, 2.6),
                  decoration: BoxDecoration(
                    color: bars[i].color,
                    shape: BoxShape.circle,
                  ),
                ),
                SizedBox(width: _w(context, 3)),
                Expanded(
                  child: Text(
                    bars[i].label,
                    style: TextStyle(
                      fontSize: _sp(context, _kLegend),
                      fontWeight: FontWeight.w700,
                      color: NexusPalette.ink,
                    ),
                  ),
                ),
                Text(
                  '${bars[i].grams}$gUnit',
                  style: TextStyle(
                    fontSize: _sp(context, _kLegend),
                    fontWeight: FontWeight.w800,
                    color: bars[i].grams == 0
                        ? NexusPalette.faint
                        : NexusPalette.ink,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _emptyNote(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(_w(context, 4)),
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(_w(context, 5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.restaurant_menu_rounded,
              size: _sp(context, 16), color: NexusPalette.muted),
          SizedBox(width: _w(context, 2.5)),
          Expanded(
            child: Text(
              L.t(
                'Macros are recorded when you tick meals off your plan. '
                    'Nothing has been logged in this range yet.',
                'تُسجَّل الماكروز عندما تعلّم وجباتك في خطتك. لا يوجد تسجيل '
                    'في هذه المدة بعد.',
              ),
              style: TextStyle(
                fontSize: _sp(context, 12.5),
                fontWeight: FontWeight.w500,
                color: NexusPalette.muted,
                height: 1.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _weightNote(BuildContext context) {
    return Text(
      // Without this the 9-vs-4 kcal/g difference silently misleads: a fat bar
      // half the height of the carb bar is still the larger share of the day's
      // energy.
      L.t(
        'Shares are by weight. Fat carries 9 kcal per gram against 4 for '
            'protein and carbs, so its share of your calories is larger than '
            'it looks here.',
        'النسب بالوزن. الدهون ٩ سعرات لكل غرام مقابل ٤ للبروتين '
            'والكربوهيدرات، فحصّتها من سعراتك أكبر مما تبدو هنا.',
      ),
      style: TextStyle(
        fontSize: _sp(context, 11),
        fontWeight: FontWeight.w500,
        color: NexusPalette.muted,
        height: 1.6,
      ),
    );
  }
}

class _Bar {
  const _Bar({
    required this.label,
    required this.grams,
    required this.share,
    required this.color,
    required this.icon,
  });

  final String label;
  final int grams;
  final double share;
  final Color color;
  final IconData icon;
}

/// One column: a full-height track with the coloured bar sitting at its bottom.
class _BarColumn extends StatelessWidget {
  const _BarColumn({required this.bar, required this.pctSize});

  final _Bar bar;
  final double pctSize;

  @override
  Widget build(BuildContext context) {
    final raw = bar.share;
    // NaN and infinity are both possible from a division, and either one makes
    // a height unusable.
    final safe = raw.isFinite ? raw.clamp(0.0, 1.0) : 0.0;
    final empty = bar.grams <= 0;
    // Floor of 0.18 so a small share still has room for its icon and its
    // percentage; the number printed inside carries the exact value.
    final fraction = empty ? 0.18 : safe.clamp(0.18, 1.0);

    return Container(
      decoration: BoxDecoration(
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(_w(context, 4)),
      ),
      clipBehavior: Clip.antiAlias,
      // LayoutBuilder, not FractionallySizedBox.
      //
      // THIS is why the chart never drew. The previous version put a
      // FractionallySizedBox inside a Column — and a Column hands its children
      // UNBOUNDED height. A fraction of infinity is not a number, so the bar
      // was asked to be infinitely tall and nothing was painted, including the
      // grey track around it.
      //
      // LayoutBuilder reads the height the Row actually allocated, and the bar
      // is then a plain SizedBox of real pixels.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxHeight;
          // Defensive: if this is ever placed somewhere unbounded again, fall
          // back to a fixed height rather than repeating the same failure
          // silently.
          final trackHeight = available.isFinite ? available : 160.0;
          final barHeight = trackHeight * fraction;
          // Below this there is no room for both the icon and the number.
          final showIcon = barHeight >= 82;

          return Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              SizedBox(
                width: double.infinity,
                height: barHeight,
                child: Container(
                  decoration: BoxDecoration(
                    // An empty macro keeps its slot but loses its colour — the
                    // column is still there to be compared against, it just
                    // has nothing in it.
                    color: empty ? NexusPalette.line : bar.color,
                    borderRadius: BorderRadius.circular(_w(context, 4)),
                  ),
                  padding: EdgeInsets.symmetric(
                    horizontal: _w(context, 1),
                    vertical: showIcon ? _h(context, 1.4) : _h(context, 0.6),
                  ),
                  // The icon is dropped from a short bar rather than crammed
                  // into it. A 10% share is about forty pixels tall, and an
                  // icon plus a percentage needs roughly ninety — which is
                  // what produced "BOTTOM OVERFLOWED BY 17 PIXELS" across the
                  // two smaller macros. The percentage is the part that
                  // carries information, so it is the part that stays.
                  child: Column(
                    mainAxisAlignment: showIcon
                        ? MainAxisAlignment.spaceBetween
                        : MainAxisAlignment.center,
                    children: [
                      if (showIcon)
                        Icon(
                          bar.icon,
                          size: _sp(context, 17),
                          color: empty ? NexusPalette.muted : Colors.white,
                        ),
                      // FittedBox so a long label in a narrow column shrinks
                      // instead of overflowing sideways.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${(safe * 100).round()}%',
                          style: TextStyle(
                            fontSize: _sp(context, pctSize),
                            fontWeight: FontWeight.w800,
                            color: empty ? NexusPalette.muted : Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
