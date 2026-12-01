part of '../player_dashboard_screen.dart';

extension _PlayerDashboardScreenStateTopBar on _PlayerDashboardScreenState {
  /// The header row on the hero panel, as the mockup draws it: the avatar,
  /// «مرحباً» over the first name and the bell at the start; today's date in
  /// a frosted capsule at the end.
  ///
  /// Every tap target is the same one it was — Profile, /admin, and the
  /// notifications sheet — and the admin button is still gated on
  /// isAdminLevel, not isPrivileged.
  Widget _buildTopBar({
    required BuildContext context,
    required WidgetRef ref,
    required BodyMetrics metrics,
    String? firstName,
    String initials = '?',
  }) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final photoRef = avatarRef(photoUrl: me?.photoUrl, avatarId: me?.avatarId);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final hasMissingProfileData = !metrics.hasRequiredProfileData;
    final isAdmin = AppRole.isAdminLevel(me?.role ?? '');

    void openProfile() => Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
    );

    // «الأربعاء 2 ديسمبر» → weekday over «2 ديسمبر».
    final dateParts = dashboardDateLabel(DateTime.now(), isAr).split(' ');
    final weekday = dateParts.first;
    final dayMonth = dateParts.skip(1).join(' ');

    return Row(
      children: [
        Semantics(
          button: true,
          label: L.t('Profile', 'ملفك'),
          child: Pressable(
            onTap: openProfile,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.85),
                  width: 2,
                ),
              ),
              child: ClipOval(
                child: SizedBox(
                  width: 11.w,
                  height: 11.w,
                  child: UserAvatar(
                    size: 11.w,
                    shape: BoxShape.rectangle,
                    imageRef: photoRef,
                    initials: initials,
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: NxSpace.xs),
        // Name and bell together; the date keeps the far end.
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Pressable(
                  onTap: openProfile,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        L.t('Hello', 'مرحباً'),
                        style: NxType.caption.copyWith(color: _kOnHeroMuted),
                      ),
                      Text(
                        firstName ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NxType.heading.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      if (hasMissingProfileData)
                        Padding(
                          padding: EdgeInsets.only(top: NxSpace.xxs),
                          child: _headerChip(
                            PhosphorIconsDuotone.warningCircle,
                            L.t('Complete profile', 'أكمل ملفك'),
                            _kBlueText,
                            _kBlueBg,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: NxSpace.xs),
              _circleAction(
                icon: PhosphorIconsDuotone.bell,
                onTap: () => _showNotificationsModal(context, ref),
                badge: _bellBadge(hasMissingProfileData),
              ),
              if (isAdmin) ...[
                SizedBox(width: NxSpace.xxs),
                _circleAction(
                  icon: PhosphorIconsDuotone.shieldCheck,
                  onTap: () => context.push('/admin'),
                ),
              ],
            ],
          ),
        ),
        SizedBox(width: NxSpace.sm),
        // Today's date, with the calendar glyph in its own square.
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  weekday,
                  style: NxType.caption.copyWith(color: _kOnHeroMuted),
                ),
                Text(
                  dayMonth,
                  style: NxType.body.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            SizedBox(width: NxSpace.xs),
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(3.w),
                border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.calendarBlank,
                size: NxIconSize.sm,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// The unread count on the bell; a bare dot when only the profile needs
  /// filling in.
  Widget _bellBadge(bool hasMissingProfileData) => Consumer(
    builder: (context, ref, child) {
      final unreadCount = ref.watch(unreadNotificationsCountProvider);
      if (unreadCount == 0 && !hasMissingProfileData) {
        return const SizedBox.shrink();
      }
      return PositionedDirectional(
        top: -NxSpace.xxs,
        end: -NxSpace.xxs,
        child: Container(
          constraints: BoxConstraints(minWidth: 5.4.w),
          height: 5.4.w,
          padding: EdgeInsets.symmetric(horizontal: 1.w),
          decoration: BoxDecoration(
            color: _kViolet,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: _kHeroTop, width: 2),
          ),
          alignment: Alignment.center,
          child: Text(
            unreadCount == 0
                ? ''
                : unreadCount > 9
                ? '9+'
                : '$unreadCount',
            strutStyle: StrutStyle(
              fontSize: 11.sp,
              height: 1,
              forceStrutHeight: true,
              leadingDistribution: TextLeadingDistribution.even,
            ),
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              height: 1,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          ),
        ),
      );
    },
  );

  /// Round button used for the header's admin / bell actions.
  Widget _circleAction({
    required DuoIcon icon,
    required VoidCallback onTap,
    Widget? badge,
    String? image,
  }) {
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 10.w,
        height: 10.w,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: Stack(
          // The badge hangs outside the button's box, so it must not be cut.
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            if (image != null)
              AppIcon(image, size: 7.5.w, tintable: false)
            else
              AppGlyph(icon, color: Colors.white, size: NxIconSize.md),
            ?badge,
          ],
        ),
      ),
    );
  }

  Widget _headerChip(DuoIcon icon, String label, Color fg, Color bg) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: NxSpace.xs,
        vertical: NxSpace.xxs * 0.6,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppGlyph(icon, size: NxIconSize.xs, color: fg),
          SizedBox(width: NxSpace.xxs),
          Text(
            label,
            style: NxType.caption.copyWith(
              fontWeight: NxType.emphasis,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  void _showNotificationsModal(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => const NotificationsSheet(homeColors: true),
    );
  }

  /// «ينتهي اشتراكك …» with the count in the form Arabic gives it: يوم واحد،
  /// يومين، 3–10 أيام، 11+ يوم. English is one/other.
  String _subExpiresText(int days) {
    if (days == 0) {
      return L.t('Your subscription ends today', 'اشتراكك بخلص اليوم');
    }
    final ar = switch (days) {
      1 => 'يوم واحد',
      2 => 'يومين',
      <= 10 => '$days أيام',
      _ => '$days يوم',
    };
    return L.t(
      'Your subscription ends in $days ${days == 1 ? 'day' : 'days'}',
      'اشتراكك بخلص بعد $ar',
    );
  }
}
