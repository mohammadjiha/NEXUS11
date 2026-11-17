part of '../player_dashboard_screen.dart';

extension _PlayerDashboardScreenStateTopBar on _PlayerDashboardScreenState {
  /// Header, Bevel-style: no panel. The greeting sits small on the page
  /// ground with the bell and avatar in one white capsule beside it, and the
  /// date underneath is the page's title.
  ///
  /// It is pinned on a navy panel, like the other screens' headers; only
  /// the page under it scrolls.
  ///
  /// Every tap target is the same one it was — Profile, /admin, and the
  /// notifications sheet — and the admin button is still gated on
  /// isAdminLevel, not isPrivileged, so a coach never sees a shortcut that
  /// bounces them straight back.
  Widget _buildTopBar({
    required BuildContext context,
    required WidgetRef ref,
    required BodyMetrics metrics,
    String? firstName,
    String initials = '?',
  }) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final photoRef = avatarRef(photoUrl: me?.photoUrl, avatarId: me?.avatarId);

    final greeting = firstName != null
        ? '${L.t('Hello, ', 'مرحباً، ')}$firstName'
        : L.t('Hello', 'مرحباً');
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final hasMissingProfileData = !metrics.hasRequiredProfileData;

    void openProfile() => Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Light status-bar icons: they sit on the navy panel now.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Container(
        // The same navy panel as «جهّز خطتك» and the other screens' headers.
        padding: EdgeInsetsDirectional.only(
          start: NxSpace.gutter,
          end: NxSpace.gutter,
          top: MediaQuery.paddingOf(context).top + NxSpace.xs,
          bottom: NxSpace.lg,
        ),
        decoration: BoxDecoration(
          color: _kInk,
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(6.w)),
          boxShadow: Ax.heroShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Pressable(
                    onTap: openProfile,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          greeting,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NxType.body.copyWith(
                            color: _kOnHeroMuted,
                            fontWeight: NxType.emphasis,
                          ),
                        ),
                        if (hasMissingProfileData) ...[
                          SizedBox(height: NxSpace.xxs),
                          _headerChip(
                            PhosphorIconsDuotone.warningCircle,
                            L.t('Complete profile', 'أكمل ملفك'),
                            _kBlueText,
                            _kBlueBg,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                SizedBox(width: NxSpace.xs),
                // The capsule: admin (when allowed), the bell, the avatar.
                _headerCapsule(
                  context: context,
                  ref: ref,
                  photoRef: photoRef,
                  initials: initials,
                  hasMissingProfileData: hasMissingProfileData,
                  openProfile: openProfile,
                ),
              ],
            ),
            SizedBox(height: NxSpace.md),
            // The date is the title, as in the reference: what the page is
            // about is today.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                dashboardDateLabel(DateTime.now(), isAr),
                maxLines: 1,
                style: NxType.display.copyWith(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The white capsule: admin (when allowed), the bell, the avatar.
  /// Used by the pinned navy header.
  Widget _headerCapsule({
    required BuildContext context,
    required WidgetRef ref,
    required String photoRef,
    required String initials,
    required bool hasMissingProfileData,
    required VoidCallback openProfile,
  }) {
    return Container(
      padding: EdgeInsets.all(NxSpace.xxs),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
        boxShadow: _kCardShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Builder(
            builder: (context) {
              final role =
                  ref
                      .watch(currentUserModelProvider)
                      .asData
                      ?.value
                      ?.role ??
                  '';
              if (!AppRole.isAdminLevel(role)) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: EdgeInsetsDirectional.only(
                  end: NxSpace.xxs,
                ),
                child: _circleAction(
                  icon: PhosphorIconsDuotone.shieldCheck,
                  onTap: () => context.push('/admin'),
                ),
              );
            },
          ),
          _circleAction(
            icon: PhosphorIconsDuotone.bell,
            image: AppIcons.notifications,
            onTap: () => _showNotificationsModal(context, ref),
            badge: Consumer(
              builder: (context, ref, child) {
                final unreadCount = ref.watch(
                  unreadNotificationsCountProvider,
                );
                if (unreadCount == 0 && !hasMissingProfileData) {
                  return const SizedBox.shrink();
                }
                return PositionedDirectional(
                  top: -NxSpace.xxs,
                  end: -NxSpace.xxs,
                  child: Container(
                    constraints: BoxConstraints(minWidth: 6.2.w),
                    height: 6.2.w,
                    padding: EdgeInsets.symmetric(
                      horizontal: 1.2.w,
                    ),
                    decoration: BoxDecoration(
                      color: _kAccent,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: Colors.white,
                        width: 2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      // A profile that still needs filling in has no count
                      // behind it — it is a nudge, not a message — so it
                      // shows as a bare dot.
                      unreadCount == 0
                          ? ''
                          : unreadCount > 9
                          ? '9+'
                          : '$unreadCount',
                      // Forced strut: the digit comes from a fallback face
                      // and otherwise sits low and small in the badge.
                      strutStyle: StrutStyle(
                        fontSize: 13.sp,
                        height: 1,
                        forceStrutHeight: true,
                        leadingDistribution:
                            TextLeadingDistribution.even,
                      ),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        height: 1,
                        leadingDistribution:
                            TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SizedBox(width: NxSpace.xxs),
          Pressable(
            onTap: openProfile,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(
                  colors: [_kAccent, _kInk, _kAccent],
                ),
              ),
              child: Container(
                padding: const EdgeInsets.all(1.5),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: ClipOval(
                  child: SizedBox(
                    width: 10.w,
                    height: 10.w,
                    child: UserAvatar(
                      size: 10.w,
                      shape: BoxShape.rectangle,
                      imageRef: photoRef,
                      initials: initials,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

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
        width: 11.5.w,
        height: 11.5.w,
        decoration: const BoxDecoration(color: _kFill, shape: BoxShape.circle),
        child: Stack(
          // The badge hangs outside the button's box, so it must not be cut.
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            if (image != null)
              AppIcon(image, size: 7.5.w)
            else
              AppGlyph(icon, color: _kInk, size: NxIconSize.md),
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

  Widget _buildSectionHeader({
    required String title,
    required String linkText,
    required VoidCallback onTap,
  }) {
    // Bevel's section titles: a plain heading, and the way in as a small
    // white disc with an arrow at the end of the line. The link's words
    // stay as its accessible label.
    return Padding(
      padding: EdgeInsetsDirectional.only(top: NxSpace.xs, start: NxSpace.xxs),
      child: Row(
        children: [
          Expanded(child: Text(title, style: _title)),
          Semantics(
            button: true,
            label: linkText.replaceAll('←', '').replaceAll('→', '').trim(),
            child: Pressable(
              onTap: onTap,
              child: Container(
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: _kCardShadow,
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.arrowRight, matchTextDirection: true,
                  size: NxIconSize.sm,
                  color: _kInk,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Fitness metrics, Bevel-style: one wide card for the body (weight, laid
  // out like Bevel's «Today's stress»), the steps as an energy bar, and a
  // two-column «health monitor» grid — calories, heart rate, sleep, active
  // energy — where a metric with no reading says so instead of showing 0.
  //
  // Same data sources and the same destinations as the cards it replaces:
  // calories open Nutrition, weight opens the profile, steps open the steps
  // screen, and the watch metrics open «connect a device».
  Widget _buildTodayStatsCard(
    BuildContext context,
    WidgetRef ref,
    BodyMetrics metrics,
    Map<String, int> nutrition,
  ) {
    final cKcal = nutrition['cKcal'] ?? 0;
    final tKcal = nutrition['tKcal'] ?? 0;
    final kcalFraction = tKcal > 0 ? (cKcal / tKcal).clamp(0.0, 1.0) : 0.0;
    final kgUnit = 'kg_upper'.tr(context).toLowerCase();
    final kcalUnit = 'kcal_upper'.tr(context).toLowerCase();

    final heartRate = ref.watch(heartRateProvider).asData?.value;
    final sleep = ref.watch(sleepSummaryProvider).asData?.value;
    final burned = ref.watch(activeEnergyProvider).asData?.value ?? 0;

    void openNutrition() =>
        ref.read(bottomNavIndexProvider.notifier).setIndex(3);
    void openDevices() => Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const ConnectDeviceScreen()),
    );

    String? sleepText;
    if (sleep != null && sleep.totalAsleep > Duration.zero) {
      final h = sleep.totalAsleep.inHours;
      final m = sleep.totalAsleep.inMinutes % 60;
      sleepText = L.t('${h}h ${m}m', '$hس $mد');
    }

    return Column(
      children: [
        _WeightCard(metrics: metrics, kgUnit: kgUnit),
        SizedBox(height: NxSpace.sm),
        const _StepsBarCard(),
        SizedBox(height: NxSpace.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _MonitorTile(
                icon: PhosphorIconsDuotone.fire,
                image: AppIcons.calories,
                label: L.t('Calories', 'السعرات'),
                value: cKcal > 0 || tKcal > 0 ? _groupedInt(cKcal) : null,
                unit: kcalUnit,
                status: tKcal <= 0
                    ? 'dash_no_plan'.tr(context)
                    : cKcal > tKcal
                    ? 'dash_over'.tr(context)
                    : 'dash_on_track'.tr(context),
                statusColor: cKcal > tKcal && tKcal > 0
                    ? _kWarn
                    : _kOnline,
                fill: tKcal > 0 ? kcalFraction.toDouble() : null,
                color: _kCalories,
                onTap: openNutrition,
              ),
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: _MonitorTile(
                icon: PhosphorIconsDuotone.heart,
                image: AppIcons.heartRate,
                label: L.t('Heart rate', 'النبض'),
                value: heartRate != null && heartRate > 0 ? '$heartRate' : null,
                unit: L.t('bpm', 'ن/د'),
                status: 'dash_avg_hr'.tr(context),
                color: _kDanger,
                onTap: openDevices,
              ),
            ),
          ],
        ),
        SizedBox(height: NxSpace.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _MonitorTile(
                icon: PhosphorIconsDuotone.moon,
                image: AppIcons.sleep,
                label: L.t('Sleep', 'النوم'),
                value: sleepText,
                status: 'dash_sleep_last_night'.tr(context),
                color: _kBlue,
                onTap: openDevices,
              ),
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: _MonitorTile(
                icon: PhosphorIconsDuotone.lightning,
                image: AppIcons.activeEnergy,
                label: L.t('Active energy', 'طاقة محروقة'),
                value: burned > 0 ? _groupedInt(burned) : null,
                unit: kcalUnit,
                status: L.t('Today', 'اليوم'),
                color: _kAccentInk,
                onTap: openDevices,
              ),
            ),
          ],
        ),
        SizedBox(height: NxSpace.sm),

        // ── Wearables — one row, unchanged ────────────────────────────────
        Pressable(
          scale: 0.98,
          onTap: openDevices,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: NxSpace.md,
              vertical: NxSpace.sm,
            ),
            decoration: _cardDecoration,
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: const BoxDecoration(
                    color: _kFill,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: AppIcon(AppIcons.aiTracking, size: 8.w),
                ),
                SizedBox(width: NxSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Connect your watch', 'اربط ساعتك'),
                        style: NxType.body.copyWith(
                          fontWeight: NxType.emphasis,
                          color: _kInk,
                        ),
                      ),
                      Text(
                        '${'dash_sleep_last_night'.tr(context)} · ${'dash_avg_hr'.tr(context)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _label,
                      ),
                    ],
                  ),
                ),
                AppGlyph(
                  PhosphorIconsDuotone.arrowRight, matchTextDirection: true,
                  size: NxIconSize.sm,
                  color: _kMuted,
                ),
              ],
            ),
          ),
        ),
      ],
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

  /// The two coaches, merged into one dark card (reference: "Virtual AI
  /// Coach"). Previously two side-by-side white tiles.
  ///
  /// Both destinations survive the merge — the AI row still opens
  /// AiCoachChatScreen and the human row still builds the same
  /// "`<playerUid>_<coachUid>`" chat id, with the same "no coach assigned"
  /// snackbar when either uid is missing. The reference's "1,879 AI
  /// Conversations" counter is absent on purpose: AiCoachChatScreen keeps its
  /// messages in a plain in-memory list that is discarded when the screen
  /// closes, so there is no conversation history to count.
  // ── Diet & nutrition ───────────────────────────────────────────────────────
}
