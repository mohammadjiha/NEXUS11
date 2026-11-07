part of '../profile_screen.dart';

/// The white rounded card every profile section sits in.
///
/// [actionText] is only rendered as tappable when [onActionTap] is given.
/// Passing text without a callback used to produce a GestureDetector with
/// onTap: null — accent-coloured text that looks like a button and does
/// nothing, which is how "Current Week" and "All ->" both shipped.
class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.title,
    required this.child,
    this.actionText,
    this.onActionTap,
  });

  final String title;
  final Widget child;
  final String? actionText;
  final VoidCallback? onActionTap;

  @override
  Widget build(BuildContext context) {
    final action = actionText == null
        ? null
        : Text(
            actionText!,
            style: NxType.body.copyWith(
              fontWeight: NxType.emphasis,
              color: onActionTap == null ? Hp.muted : Hp.blueText,
            ),
          );

    return Container(
      margin: EdgeInsets.fromLTRB(
        NxSpace.gutter,
        0,
        NxSpace.gutter,
        NxSpace.md,
      ),
      decoration: Hp.card,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              NxSpace.md,
              NxSpace.md,
              NxSpace.md,
              NxSpace.xs,
            ),
            child: Row(
              children: [
                Expanded(child: Text(title, style: Hp.heading)),
                if (action != null)
                  onActionTap == null
                      ? action
                      : Pressable(onTap: onActionTap, child: action),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// The Records tab, with its own "how many are showing" state.
///
/// WHY IT IS A SEPARATE WIDGET
/// ───────────────────────────
/// ProfileScreen is a ConsumerWidget, so it cannot remember a count. This was
/// previously a method on it that mapped EVERY record into a Column:
///
///     Column(children: records.map((r) { ... }).toList())
///
/// No limit, no builder. profileRecordsProvider returns one entry per exercise
/// the player has ever logged, sorted by weight — after a year that is 80-150
/// cards, all constructed and laid out every single time the tab is opened,
/// inside a Column that cannot recycle any of them.
///
/// The section even said "All ->" next to the title, implying what was on
/// screen was a preview. It wasn't; it was everything, and the arrow was a
/// dead GestureDetector with onTap: null.
class _RecordsTab extends ConsumerStatefulWidget {
  const _RecordsTab();

  @override
  ConsumerState<_RecordsTab> createState() => _RecordsTabState();
}

class _RecordsTabState extends ConsumerState<_RecordsTab> {
  static const _pageSize = 5;

  /// How many records are rendered. Grows by [_pageSize] per tap.
  int _shown = _pageSize;

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(profileRecordsProvider);
    final total = records.length;
    final shown = records.take(_shown).toList();
    final remaining = total - shown.length;

    return _ProfileSection(
      title: 'personal_records'.tr(context),
      // Replaces the dead "All ->". A count is honest about what is on screen
      // and, unlike the arrow, cannot be mistaken for something to press.
      actionText: total == 0 ? null : '${shown.length} / $total',
      child: Padding(
        padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
        child: total == 0
            ? Center(
                child: Padding(
                  padding: EdgeInsets.all(4.w),
                  child: Text(
                    'no_records_yet_go_lift'.tr(context),
                    style: const TextStyle(color: Hp.muted),
                  ),
                ),
              )
            : Column(
                children: [
                  ...shown.map(_recordCard),
                  if (remaining > 0)
                    Pressable(
                      onTap: () => setState(
                        () => _shown = (_shown + _pageSize).clamp(0, total),
                      ),
                      child: Container(
                        width: double.infinity,
                        margin: EdgeInsets.only(top: 0.5.h),
                        padding: EdgeInsets.symmetric(vertical: 1.5.h),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Hp.fill,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        child: Text(
                          L.isAr
                              ? 'عرض ${remaining < _pageSize ? remaining : _pageSize} أكثر · باقي $remaining'
                              : 'Show ${remaining < _pageSize ? remaining : _pageSize} more · $remaining left',
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w700,
                            color: Hp.orangeText,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _recordCard(Map<String, dynamic> r) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.h),
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Row(
        children: [
          Container(
            width: 7.w,
            height: 7.w,
            decoration: BoxDecoration(
              color: Color(r['rankBg'] as int),
              borderRadius: BorderRadius.circular(2.w),
            ),
            alignment: Alignment.center,
            child: r['rank'] == '🏆'
                ? AppGlyph.emoji('🏆', size: 15.sp)
                : Text(
                    r['rank'] as String,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: Color(r['rankColor'] as int),
                    ),
                  ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r['name'] as String,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  r['date'] as String,
                  style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                r['val'] as String,
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
              SizedBox(height: 0.3.h),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.3.h),
                decoration: BoxDecoration(
                  color: Hp.good.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(1.5.w),
                ),
                child: Text(
                  r['badge'] as String,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.goodText,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Three big numbers, like the reference: workouts, streak, this week. The
/// arrows slide the window by one to reach the fourth (weight progress).
class _HeroStats extends StatefulWidget {
  const _HeroStats({required this.user});

  final Map<String, dynamic> user;

  @override
  State<_HeroStats> createState() => _HeroStatsState();
}

class _HeroStatsState extends State<_HeroStats> {
  int _offset = 0;

  // The provider decorates two of these with an emoji; here the flame goes
  // in front of the streak, as in the reference, and the trophy is dropped.
  static String _bare(Object? v) =>
      (v as String? ?? '').replaceAll('🔥', '').replaceAll('🏆', '').trim();

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final progress = _bare(u['progress']);
    final stats = <(String, String, bool, Color?)>[
      (_bare(u['workouts']), L.t('Workouts', 'تمرين'), false, null),
      (_bare(u['streak']), L.t('Streak', 'تتابع'), true, null),
      (_bare(u['thisWeek']), L.t('This week', 'هذا الأسبوع'), false, null),
      (
        progress,
        L.t('Progress', 'تقدّم'),
        false,
        progress.startsWith('-') ? Hp.goodText : null,
      ),
    ];
    final shown = stats.skip(_offset).take(3).toList();
    final numberSize = NxType.title.fontSize! * 1.15;

    Widget arrow(DuoIcon icon, bool enabled, int delta) => Semantics(
          button: true,
          enabled: enabled,
          child: Pressable(
            onTap: enabled ? () => setState(() => _offset += delta) : () {},
            child: SizedBox(
              width: 8.w,
              height: 12.w,
              child: AppGlyph(
                icon,
                size: NxIconSize.md,
                color: enabled ? Hp.muted : Hp.line,
              ),
            ),
          ),
        );

    return Row(
      children: [
        // Carets mirror on their own in Arabic (AppGlyph).
        arrow(
          PhosphorIconsDuotone.caretLeft,
          _offset > 0,
          -1,
        ),
        for (final (i, s) in shown.indexed) ...[
          if (i > 0) Container(width: 1, height: 9.w, color: Hp.line),
          Expanded(
            child: Column(
              children: [
                // One fixed-height line for every number, so a long value
                // («+10.0kg») shrinks inside it instead of sitting lower than
                // its neighbours and pushing its label down.
                SizedBox(
                  height: numberSize * 1.3,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (s.$3)
                          AppGlyph(PhosphorIconsDuotone.fire,
                              size: numberSize * 0.85, color: Hp.orange),
                        Text(
                          s.$1,
                          textDirection: TextDirection.ltr,
                          style: Hp.numeral.copyWith(
                            fontSize: numberSize,
                            color: s.$4 ?? Hp.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: NxSpace.xxs),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(s.$2, style: Hp.body.copyWith(color: Hp.muted)),
                ),
              ],
            ),
          ),
        ],
        arrow(
          PhosphorIconsDuotone.caretRight,
          _offset + 3 < stats.length,
          1,
        ),
      ],
    );
  }
}
