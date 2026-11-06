part of '../player_dashboard_screen.dart';

/// The rings card's last row: this week, Saturday to Friday, from the same
/// week pool the workout tab draws (one disc per day: green trained, red
/// missed, orange today), and how many of the plan's workouts are done.
class _WeekStrip extends ConsumerWidget {
  const _WeekStrip({required this.onTap});

  final VoidCallback onTap;

  static const _arDays = ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج'];
  static const _enDays = ['S', 'S', 'M', 'T', 'W', 'T', 'F'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final week = ref.watch(weekPoolProvider);
    final trained =
        week.days.where((d) => d.outcome == DayOutcome.done).length;
    final planned = week.done.length + week.remaining.length;

    final String headline;
    if (planned > 0) {
      headline = L.t(
        '${week.done.length} of $planned workouts this week',
        'تمرّنت ${week.done.length} من $planned هالأسبوع',
      );
    } else if (trained > 0) {
      headline = L.t(
        '$trained training ${trained == 1 ? 'day' : 'days'} this week',
        trained == 1 ? 'تمرّنت يوم هالأسبوع' : 'تمرّنت $trained أيام هالأسبوع',
      );
    } else {
      headline = L.t('No training yet this week', 'ما تمرّنت لسّا هالأسبوع');
    }
    final days = L.code == 'ar' ? _arDays : _enDays;

    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(NxSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    headline,
                    style: NxType.body.copyWith(
                      color: _kInk,
                      fontWeight: NxType.strong,
                    ),
                  ),
                ),
                _cornerArrow(),
              ],
            ),
            SizedBox(height: NxSpace.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < week.days.length && i < 7; i++)
                  _day(days[i], week.days[i].outcome),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _day(String label, DayOutcome outcome) {
    final today = outcome == DayOutcome.today;
    // Solid discs: trained green, missed red, today orange, later grey.
    final (Color fill, DuoIcon? mark) = switch (outcome) {
      DayOutcome.done => (_kWorkout, PhosphorIconsDuotone.check),
      DayOutcome.rest => (_kMissed, PhosphorIconsDuotone.x),
      DayOutcome.today => (_kAccent, null),
      DayOutcome.upcoming => (_kFill, null),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 11.w,
          height: 11.w,
          decoration: BoxDecoration(shape: BoxShape.circle, color: fill),
          child: mark == null
              ? null
              : AppGlyph(mark, size: NxIconSize.md, color: Colors.white),
        ),
        SizedBox(height: NxSpace.xs),
        Text(
          label,
          style: NxType.body.copyWith(
            color: today ? _kAccentInk : _kMuted,
            fontWeight: today ? NxType.strong : NxType.emphasis,
          ),
        ),
      ],
    );
  }
}

/// «12,345» — thousands grouped with commas, as the cards always showed.
String _groupedInt(int n) {
  final s = n.abs().toString();
  final buf = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

/// A section's white card, with Bevel's softer edge: a faint hairline and a
/// long, light shadow.
BoxDecoration get _softCard => BoxDecoration(
  color: Colors.white,
  borderRadius: NxRadius.lgAll,
  border: Border.all(color: _kInk.withValues(alpha: 0.04)),
  boxShadow: _kCardShadow,
);

/// The thin arrow Bevel puts in a card's top corner. Mirrors in Arabic.
Widget _cornerArrow() => AppGlyph(
  PhosphorIconsDuotone.arrowRight, matchTextDirection: true,
  size: NxIconSize.sm,
  color: _kMuted.withValues(alpha: 0.7),
);
