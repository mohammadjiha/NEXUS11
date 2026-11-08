part of '../admin_players_view.dart';

extension _AdminPlayersViewStateAssignCoachDialog on _AdminPlayersViewState {
  Future<void> _showAssignCoachDialog(
    BuildContext context,
    UserModel player,
    String gymId,
  ) async {
    final coaches = ref.read(adminCoachesProvider(gymId)).asData?.value ?? [];

    if (coaches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.t('No coaches available', 'لا يوجد كوتشات'))),
      );
      return;
    }

    final selected = await showDialog<UserModel>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(
          L.t('Assign Coach', 'تعيين كوتش'),
          style: TextStyle(
            color: Hp.ink,
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: coaches.length,
            itemBuilder: (_, i) {
              final c = coaches[i];
              final cName = '${c.firstName ?? ''} ${c.lastName ?? ''}'.trim();
              return ListTile(
                leading: UserAvatar(
                  size: 11.w,
                  photoUrl: c.photoUrl,
                  avatarId: c.avatarId,
                  initials: cName.isNotEmpty ? cName[0].toUpperCase() : '',
                ),
                title: Text(
                  cName.isEmpty ? c.email : cName,
                  style: const TextStyle(color: Hp.ink),
                ),
                subtitle: Text(
                  c.email,
                  style: TextStyle(color: Hp.muted, fontSize: 11.5.sp),
                ),
                onTap: () => Navigator.pop(ctx, c),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: const TextStyle(color: Hp.muted),
            ),
          ),
        ],
      ),
    );

    if (selected == null || !context.mounted) return;

    final coachName = '${selected.firstName ?? ''} ${selected.lastName ?? ''}'
        .trim();
    final adminRepo = ref.read(adminRepositoryProvider);

    try {
      await adminRepo.assignCoachToPlayer(
        playerUid: player.uid,
        coachUid: selected.uid,
        coachName: coachName.isEmpty ? selected.email : coachName,
        gymId: gymId,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              L.t('Coach assigned successfully', 'تم تعيين الكوتش بنجاح'),
            ),
            backgroundColor: Hp.good,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Hp.danger,
          ),
        );
      }
    }
  }

  // ── Player row ────────────────────────────────────────────────────────────────

  Widget _buildPlayerRow(
    BuildContext context,
    WidgetRef ref,
    UserModel player,
    String gymId,
  ) {
    final now = DateTime.now();
    bool isExpiring = false;
    int daysLeft = 999;
    if (player.subscriptionEnd != null) {
      daysLeft = player.subscriptionEnd!.difference(now).inDays;
      if (daysLeft >= 0 && daysLeft <= 7) isExpiring = true;
    }

    // Expired outranks the manual isActive flag: the account is already
    // auto-blocked, so it must not render with the green "active" border.
    final borderColor = player.isSubscriptionExpired
        ? Hp.muted
        : isExpiring
            ? Hp.orange
            : (player.isActive
                ? Hp.good
                : Hp.danger);
    final badgeColor = isExpiring
        ? Hp.orange
        : Hp.blue;

    return GestureDetector(
      onTap: () => _showPlayerDetailSheet(context, ref, player, gymId),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.8.h),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(
            color: Hp.line,
            width: 0.5,
          ),
          borderRadius: BorderRadius.circular(3.5.w),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3.5.w),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Colored left accent bar
                Container(width: 3, color: borderColor),
                // Card content
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.all(3.w),
                    child: Row(
                      children: [
                        // Avatar
                        Container(
                          width: 13.w,
                          height: 13.w,
                          decoration: const BoxDecoration(
                            color: Hp.line,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            (player.firstName?.isNotEmpty ?? false
                                    ? player.firstName![0]
                                    : '?')
                                .toUpperCase(),
                            style: TextStyle(
                              fontSize: 19.sp,
                              fontWeight: FontWeight.w800,
                              color: borderColor,
                            ),
                          ),
                        ),
                        SizedBox(width: 3.w),
                        // Name + status + coach
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${player.firstName ?? ''} ${player.lastName ?? ''}'
                                        .trim()
                                        .isEmpty
                                    ? player.email
                                    : '${player.firstName ?? ''} ${player.lastName ?? ''}'
                                          .trim(),
                                style: TextStyle(
                                  fontSize: 16.5.sp,
                                  fontWeight: FontWeight.w800,
                                  color: Hp.ink,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              SizedBox(height: 0.3.h),
                              Text(
                                isExpiring
                                    ? L.t(
                                        'Expires in $daysLeft days',
                                        'ينتهي خلال $daysLeft يوم',
                                      )
                                    : (player.isActive
                                          ? L.t('Active', 'نشط')
                                          : L.t('Suspended', 'موقوف')),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  color: isExpiring
                                      ? Hp.orangeText
                                      : (player.isActive
                                            ? Hp.goodText
                                            : Hp.danger),
                                ),
                              ),
                              if (bodyDataStateOfModel(player) !=
                                  BodyDataState.ok) ...[
                                SizedBox(height: 0.3.h),
                                BodyDataStatusPill(player: player),
                              ],
                              SizedBox(height: 0.2.h),
                              Row(
                                children: [
                                  AppGlyph(
                                    PhosphorIconsDuotone.barbell,
                                    size: 12.sp,
                                    color: Hp.faint,
                                  ),
                                  SizedBox(width: 1.w),
                                  Flexible(
                                    child: Text(
                                      player.assignedCoachName
                                                  ?.trim()
                                                  .isNotEmpty ??
                                              false
                                          ? player.assignedCoachName!
                                          : L.t('No coach', 'بدون كوتش'),
                                      style: TextStyle(
                                        fontSize: 13.sp,
                                        color:
                                            player.assignedCoachName
                                                    ?.trim()
                                                    .isNotEmpty ??
                                                false
                                            ? Hp.blueText
                                            : Hp.muted,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 2.w),
                        // Plan badge + date + chevron
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (player.subscriptionPlan != null &&
                                player.subscriptionPlan!.isNotEmpty)
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 3.w,
                                  vertical: 0.8.h,
                                ),
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(2.w),
                                ),
                                child: Text(
                                  player.subscriptionPlan!,
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w800,
                                    color: isExpiring ? Hp.orangeText : Hp.blueText,
                                  ),
                                ),
                              ),
                            SizedBox(height: 0.5.h),
                            Text(
                              player.subscriptionEnd != null
                                  ? DateFormat(
                                      'MMM d',
                                    ).format(player.subscriptionEnd!)
                                  : '',
                              style: TextStyle(
                                fontSize: 13.sp,
                                color: Hp.muted,
                              ),
                            ),
                            SizedBox(height: 0.5.h),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Its own tap target inside a tappable card.
                                // HitTestBehavior.opaque on the button means
                                // it wins the gesture, so this does not open
                                // the detail sheet by accident.
                                WhatsAppDuesButton(
                                  phone: player.phone,
                                  playerName:
                                      '${player.firstName ?? ''} ${player.lastName ?? ''}'
                                          .trim(),
                                  amountDue: player.amountRemaining,
                                  compact: true,
                                ),
                                SizedBox(width: 1.5.w),
                                AppGlyph(
                                  PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                                  color: Hp.muted,
                                  size: 16.sp,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Player detail bottom sheet ────────────────────────────────────────────────

  void _showPlayerDetailSheet(
    BuildContext context,
    WidgetRef ref,
    UserModel player,
    String gymId,
  ) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PlayerDetailSheet(
        player: player,
        gymId: gymId,
        adminRepo: ref.read(adminRepositoryProvider),
        onRefresh: () => ref.invalidate(adminPlayersProvider(gymId)),
      ),
    );
  }

  // ── Add player bottom sheet ───────────────────────────────────────────────────

  void _showAddPlayerSheet(BuildContext context, WidgetRef ref, String gymId) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddPlayerSheet(
        gymId: gymId,
        onAdded: () => ref.invalidate(adminPlayersProvider(gymId)),
      ),
    );
  }
}
