part of '../spotter_widgets.dart';

bool _isStaff(UserModel? u) =>
    const {'coach', 'owner', 'admin', 'gym_admin'}
        .contains((u?.role ?? '').toLowerCase());

String _mmss(Duration d) {
  final s = d.inSeconds.clamp(0, 5999);
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// "I take spot requests" (member) / "I'm on duty" (coach).
///
/// Turning it on checks the phone is inside the gym, then records presence
/// for 2 hours (4 for staff). It is off by default and stays the member's
/// choice; while on, it quietly renews itself whenever the app is opened in
/// the gym.
class SpotAvailabilityCard extends ConsumerStatefulWidget {
  const SpotAvailabilityCard({super.key, this.dark = false, this.tile = false});

  /// Coach screens use a white card on grey; the player's use the Ax card.
  final bool dark;

  /// Half a row on the player's workout tab («أدوات الصالة»), next to NEXUS
  /// Scan: icon, chats and the switch on top, the title and one line under
  /// them. No margin of its own.
  final bool tile;

  @override
  ConsumerState<SpotAvailabilityCard> createState() =>
      _SpotAvailabilityCardState();
}

class _SpotAvailabilityCardState extends ConsumerState<SpotAvailabilityCard> {
  bool _busy = false;
  bool _refreshed = false;

  Future<void> _toggle(UserModel me, bool on) async {
    final gymId = me.gymId;
    if (gymId == null || gymId.isEmpty) return;
    setState(() => _busy = true);
    try {
      if (on) {
        final c = await SpotterService.markPresent(
          gymId: gymId,
          uid: me.uid,
          accepting: true,
          hours: _isStaff(me) ? 4 : 2,
        );
        if (!mounted) return;
        if (!c.inside) {
          AppSnackbar.auto(context, c.message);
          return;
        }
        await SpotterService.setAcceptingPref(true);
      } else {
        await SpotterService.setAcceptingPref(false);
        await SpotterService.clearPresence(gymId, me.uid);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId;
    if (me == null || gymId == null || gymId.isEmpty) {
      return const SizedBox.shrink();
    }
    if (!_refreshed) {
      _refreshed = true;
      SpotterService.refreshQuietly(gymId: gymId, uid: me.uid);
    }
    final pres = ref.watch(spotPresenceProvider((gymId, me.uid))).asData?.value;
    final on = pres != null && pres.$1;
    final staff = _isStaff(me);
    final stats = staff ? null : ref.watch(spotterStatsProvider(me.uid)).asData?.value;
    final record = staff ? null : ref.watch(spotRecordProvider(me.uid)).asData?.value;

    final title = staff
        ? L.t('On duty for spot requests', 'مناوب لطلبات المساندة')
        : L.t('I take spot requests', 'بستقبل طلبات مساندة');
    final String sub;
    if (on) {
      final t = TimeOfDay.fromDateTime(pres.$2).format(context);
      sub = L.t('In the gym · until $t', 'بالنادي · لحد $t');
    } else {
      sub = staff
          ? L.t('Members in the gym can ask you for a spot',
              'اللاعبين بالنادي بيقدروا يطلبوا منك مساندة')
          : L.t('Help members at your level or below with a spot',
              'ساعد لاعبين بمستواك أو أقل لما يحتاجوا مساندة');
    }

    final iconChip = Container(
      width: 10.w,
      height: 10.w,
      decoration: BoxDecoration(
        color: on ? Hp.goodBg : Hp.fill,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      // Full colour while on; faded while off, as the grey glyph was.
      child: Opacity(
        opacity: on ? 1 : 0.55,
        child: AppIcon(AppIcons.spotMe, size: 7.5.w),
      ),
    );
    final titleRow = Row(
      children: [
        Flexible(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
            ),
          ),
        ),
        if (stats != null && stats.$3) ...[
          SizedBox(width: 1.5.w),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.2.h),
            decoration: BoxDecoration(
              color: Hp.orangeBg,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              L.t('Trusted', 'موثوق'),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w900,
                color: Hp.orangeText,
              ),
            ),
          ),
        ],
      ],
    );
    final subText = Text(
      (record?.completed ?? 0) > 0 && !on
          ? L.t('You have helped ${record!.completed} times',
              'ساعدت ${record.completed} مرة')
          : sub,
      maxLines: widget.tile ? 2 : null,
      overflow: widget.tile ? TextOverflow.ellipsis : null,
      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.35),
    );
    // «محادثات المساندة»: active requests, people helped, archive.
    final chats = IconButton(
      tooltip: L.t('Spotting chats', 'محادثات المساندة'),
      onPressed: () => context.push('/spot_chats'),
      visualDensity: widget.tile ? VisualDensity.compact : null,
      icon: AppGlyph(PhosphorIconsDuotone.chats, color: Hp.inkSoft, size: 19.sp),
    );
    final toggle = _busy
        ? SizedBox(
            width: 18.sp,
            height: 18.sp,
            child: const CircularProgressIndicator(
              strokeWidth: 2,
              color: Hp.orange,
            ),
          )
        : Switch(
            value: on,
            onChanged: (v) => _toggle(me, v),
            materialTapTargetSize:
                widget.tile ? MaterialTapTargetSize.shrinkWrap : null,
            // The platform default drew a black outline and thumb here.
            thumbColor: const WidgetStatePropertyAll(Colors.white),
            trackColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.selected) ? Hp.orange : Hp.faint,
            ),
            trackOutlineColor:
                const WidgetStatePropertyAll(Colors.transparent),
          );

    if (widget.tile) {
      return Container(
        padding: EdgeInsets.all(3.6.w),
        decoration: Hp.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                iconChip,
                // Half a 384-dp phone is 13 dp short of the chip, chats and
                // switch side by side: the controls shrink there instead of
                // pushing the chip off the card.
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [chats, toggle],
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            SizedBox(height: 1.4.h),
            titleRow,
            SizedBox(height: 0.2.h),
            subText,
          ],
        ),
      );
    }

    return Container(
      // On the player's workout page it sits between cards inset 4.4.w
      // (PlanSourceBanner, the today card) — same inset, same edges. The
      // coach home wraps it in its own padding.
      margin: widget.dark
          ? EdgeInsets.only(bottom: 1.6.h)
          : EdgeInsets.fromLTRB(4.4.w, 0.6.h, 4.4.w, 1.6.h),
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.4.h),
      decoration: widget.dark
          ? BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4.w),
              border: Border.all(color: Hp.line),
            )
          : Hp.card,
      child: Row(
        children: [
          iconChip,
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [titleRow, subText],
            ),
          ),
          chats,
          toggle,
        ],
      ),
    );
  }
}

/// The requester's flow: fill in → waiting → accepted → rate.
class SpotRequestSheet extends ConsumerStatefulWidget {
  const SpotRequestSheet({super.key, this.exercise = '', this.weight = 0});
  final String exercise;
  final double weight;

  static Future<void> show(BuildContext context,
      {String exercise = '', double weight = 0}) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) => SpotRequestSheet(exercise: exercise, weight: weight),
    );
  }

  @override
  ConsumerState<SpotRequestSheet> createState() => _SpotRequestSheetState();
}
