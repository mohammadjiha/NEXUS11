part of '../admin_more_view.dart';

extension _AdminMoreViewCoachCard on AdminMoreView {
  Widget _buildCoachCard(
    BuildContext context,
    WidgetRef ref,
    UserModel coach,
    List<UserModel> allPlayers,
    String gymId,
  ) {
    // Skip ghost/empty docs
    if (coach.uid.isEmpty) return const SizedBox.shrink();

    final assigned = allPlayers
        .where((p) => p.assignedCoachUid == coach.uid)
        .toList();
    final name = '${coach.firstName ?? ''} ${coach.lastName ?? ''}'.trim();
    final displayName = name.isNotEmpty
        ? name
        : coach.email.isNotEmpty
        ? coach.email.split('@').first
        : L.t('Coach', 'مدرب');
    final initials = displayName.isNotEmpty
        ? displayName[0].toUpperCase()
        : 'C';
    final isActive = coach.isActive;

    return GestureDetector(
      onTap: () => _showCoachDetailSheet(
        context,
        ref,
        coach,
        assigned,
        allPlayers,
        gymId,
      ),
      child: Container(
        margin: EdgeInsets.only(left: 4.w, right: 4.w, bottom: 1.5.h),
        // One colour all round. A rounded border whose sides differ in
        // colour is something Flutter refuses to paint — the card came out
        // blank. Active / suspended is the dot on the avatar instead.
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: isActive ? Hp.line : Hp.orange.withValues(alpha: 0.5)),
          borderRadius: BorderRadius.circular(4.w),
          boxShadow: Hp.cardShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header row
            Padding(
              padding: EdgeInsets.all(3.5.w),
              child: Row(
                children: [
                  Container(
                    width: 16.w,
                    height: 16.w,
                    decoration: BoxDecoration(
                      color: isActive
                          ? Hp.good.withValues(alpha: 0.15)
                          : Hp.orange.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initials,
                      style: TextStyle(
                        fontSize: 24.sp,
                        fontWeight: FontWeight.w900,
                        color: isActive
                            ? Hp.goodText
                            : Hp.orangeText,
                      ),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: TextStyle(
                            fontSize: 19.sp,
                            fontWeight: FontWeight.w800,
                            color: Hp.ink,
                          ),
                        ),
                        if (coach.email.isNotEmpty) ...[
                          SizedBox(height: 0.3.h),
                          Text(
                            coach.email,
                            style: TextStyle(
                              fontSize: 15.sp,
                              color: Hp.muted,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 2.5.w,
                      vertical: 0.6.h,
                    ),
                    decoration: BoxDecoration(
                      color: isActive
                          ? Hp.good.withValues(alpha: 0.15)
                          : Hp.orange.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Text(
                      isActive
                          ? L.t('Active', 'نشط')
                          : L.t('Suspended', 'موقوف'),
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w800,
                        color: isActive
                            ? Hp.goodText
                            : Hp.orangeText,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  AppGlyph(
                    PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                    color: Hp.muted,
                    size: 20.sp,
                  ),
                ],
              ),
            ),
            // Stats row
            Container(
              padding: EdgeInsets.symmetric(vertical: 1.8.h),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: Hp.line,
                    width: 0.5,
                  ),
                ),
              ),
              child: Row(
                children: [
                  _buildCoachStat(
                    '${assigned.length}',
                    L.t('PLAYERS', 'اللاعبون'),
                  ),
                  _buildCoachStat(
                    assigned.isEmpty
                        ? '—'
                        : '${assigned.fold(0.0, (sum, p) => sum + (p.amountRemaining ?? 0)).toStringAsFixed(0)} JD',
                    L.t('PENDING', 'المستحقات'),
                  ),
                  _buildCoachStat(
                    coach.phone?.trim().isNotEmpty ?? false
                        ? coach.phone!
                        : '—',
                    L.t('PHONE', 'الهاتف'),
                    isLast: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoachStat(String val, String lbl, {bool isLast = false}) {
    return Expanded(
      child: Container(
        decoration: isLast
            ? null
            : const BoxDecoration(
                border: Border(
                  right: BorderSide(
                    color: Hp.line,
                    width: 0.5,
                  ),
                ),
              ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              val,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
                height: 1,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: 0.5.h),
            Text(
              lbl,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
                color: Hp.muted,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Coach detail sheet ────────────────────────────────────────────────────

  void _showCoachDetailSheet(
    BuildContext context,
    WidgetRef ref,
    UserModel coach,
    List<UserModel> assignedPlayers,
    List<UserModel> allPlayers,
    String gymId,
  ) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CoachDetailSheet(
        coach: coach,
        assignedPlayers: assignedPlayers,
        allPlayers: allPlayers,
        gymId: gymId,
        adminRepo: ref.read(adminRepositoryProvider),
        onRefresh: () {
          ref.invalidate(adminCoachesProvider(gymId));
          ref.invalidate(adminPlayersProvider(gymId));
        },
      ),
    );
  }

  // ── Gym Settings sheet ────────────────────────────────────────────────────

  void _showGymSettingsSheet(
    BuildContext context,
    WidgetRef ref,
    String gymId,
  ) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _GymSettingsSheet(
        gymId: gymId,
        adminRepo: ref.read(adminRepositoryProvider),
      ),
    );
  }

  // ── Invite Codes sheet ────────────────────────────────────────────────────

  // ── Invite coach sheet ────────────────────────────────────────────────────

  void _showInviteCoachSheet(
    BuildContext context,
    WidgetRef ref,
    String gymId,
  ) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _InviteCoachSheet(
        gymId: gymId,
        onInvited: () => ref.invalidate(adminCoachesProvider(gymId)),
      ),
    );
  }
}
