part of '../super_admin_gym_detail_screen.dart';

class _StatsStrip extends StatelessWidget {
  final AsyncValue<List<Map<String, dynamic>>> coachesAsync;
  final AsyncValue<List<Map<String, dynamic>>> playersAsync;

  const _StatsStrip({required this.coachesAsync, required this.playersAsync});

  @override
  Widget build(BuildContext context) {
    final coachCount  = coachesAsync.asData?.value.length ?? 0;
    final playerCount = playersAsync.asData?.value.length ?? 0;
    final active = playersAsync.asData?.value
            .where((p) => p['isActive'] as bool? ?? true)
            .length ??
        0;

    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Hp.danger, Color(0xFFC0392B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        children: [
          _Stat(coachCount.toString(), L.t('coaches', 'مدرب')),
          _vDivider(),
          _Stat(playerCount.toString(), L.t('players', 'لاعب')),
          _vDivider(),
          _Stat(active.toString(), L.t('active', 'نشط')),
        ],
      ),
    );
  }

  Widget _vDivider() => Container(
        width: 0.5,
        height: 5.h,
        color: Colors.white24,
        margin: EdgeInsets.symmetric(horizontal: 2.w),
      );
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  const _Stat(this.value, this.label);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(value,
              style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  height: 1)),
          SizedBox(height: 0.4.h),
          Text(label,
              style: TextStyle(
                  fontSize: 8.sp,
                  color: Colors.white70,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ── Section header ────────────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  final int? count;

  const _SectionHeader(
      {required this.icon, required this.label, this.count});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: Hp.danger, size: 16.sp),
        SizedBox(width: 2.w),
        Text(label,
            style: TextStyle(
                color: Colors.white,
                fontSize: 13.sp,
                fontWeight: FontWeight.w800)),
        if (count != null) ...[
          SizedBox(width: 2.w),
          Container(
            padding:
                EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.2.h),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text('$count',
                style: TextStyle(
                    color: Colors.white70,
                    fontSize: 9.sp,
                    fontWeight: FontWeight.w700)),
          ),
        ],
      ],
    );
  }
}

// ── Coach card ────────────────────────────────────────────────────────────────

class _CoachCard extends StatelessWidget {
  final Map<String, dynamic> coach;
  final List<Map<String, dynamic>> allPlayers;

  const _CoachCard({required this.coach, required this.allPlayers});

  @override
  Widget build(BuildContext context) {
    final uid       = coach['uid'] as String? ?? '';
    final firstName = coach['firstName'] as String? ?? '';
    final lastName  = coach['lastName'] as String? ?? '';
    final name      = '$firstName $lastName'.trim();
    final email     = coach['email'] as String? ?? '';
    final phone     = coach['phone'] as String? ?? '';
    final isActive  = coach['isActive'] as bool? ?? true;

    final assignedPlayers =
        allPlayers.where((p) => p['assignedCoachUid'] == uid).toList();

    return Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        border: Border.all(
            color: Hp.danger.withValues(alpha: 0.2), width: 0.5),
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Avatar
              Container(
                width: 12.w,
                height: 12.w,
                decoration: BoxDecoration(
                  color: Hp.danger.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  name.isNotEmpty ? name[0].toUpperCase() : '?',
                  style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.danger),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name.isEmpty ? email : name,
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w800)),
                    SizedBox(height: 0.3.h),
                    Text(email,
                        style:
                            TextStyle(color: Colors.white38, fontSize: 9.sp)),
                    if (phone.isNotEmpty)
                      Text(phone,
                          style: TextStyle(
                              color: Colors.white38, fontSize: 9.sp)),
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(
                    horizontal: 2.5.w, vertical: 0.4.h),
                decoration: BoxDecoration(
                  color: isActive
                      ? Hp.good.withValues(alpha: 0.15)
                      : Colors.red.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  isActive ? L.t('Active', 'نشط') : L.t('Suspended', 'موقوف'),
                  style: TextStyle(
                    fontSize: 8.sp,
                    fontWeight: FontWeight.w700,
                    color: isActive
                        ? Hp.good
                        : Hp.danger,
                  ),
                ),
              ),
            ],
          ),

          if (assignedPlayers.isNotEmpty) ...[
            SizedBox(height: 1.5.h),
            Divider(color: Colors.white.withValues(alpha: 0.06)),
            SizedBox(height: 1.h),
            Text(L.t('Assigned players (${assignedPlayers.length})', 'اللاعبون المسندون (${assignedPlayers.length})'),
                style: TextStyle(
                    color: Colors.white54,
                    fontSize: 9.sp,
                    fontWeight: FontWeight.w600)),
            SizedBox(height: 0.8.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 0.8.h,
              children: assignedPlayers.map((p) {
                final pFirst = p['firstName'] as String? ?? '';
                final pLast  = p['lastName'] as String? ?? '';
                final pName  = '$pFirst $pLast'.trim();
                final pActive = p['isActive'] as bool? ?? true;
                return Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 2.5.w, vertical: 0.5.h),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.1), width: 0.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: pActive
                              ? Hp.good
                              : Colors.red,
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: 1.5.w),
                      Text(pName.isEmpty ? '?' : pName,
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 9.sp,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                );
              }).toList(),
            ),
          ] else ...[
            SizedBox(height: 1.h),
            Text(L.t('No assigned players', 'لا يوجد لاعبون مسندون'),
                style:
                    TextStyle(color: Colors.white24, fontSize: 9.sp)),
          ],
        ],
      ),
    );
  }
}

// ── Player tile ───────────────────────────────────────────────────────────────

final _saPlayerPaymentsProvider =
    StreamProvider.autoDispose.family<List<PaymentRecord>, String>((ref, uid) {
  return ref.watch(adminRepositoryProvider).getPlayerPaymentsStream(uid);
});

/// Live stream of the player's stored financial totals so the payment summary
/// reflects edits/deletions made from any role instead of re-summing records.
final _saPlayerDocProvider =
    StreamProvider.autoDispose.family<Map<String, dynamic>, String>((ref, uid) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .snapshots()
      .map((doc) => doc.data() ?? const <String, dynamic>{});
});

class _PlayerTile extends ConsumerWidget {
  final Map<String, dynamic> player;
  const _PlayerTile({required this.player});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final firstName = player['firstName'] as String? ?? '';
    final lastName  = player['lastName'] as String? ?? '';
    final name      = '$firstName $lastName'.trim();
    final email     = player['email'] as String? ?? '';
    final plan      = player['subscriptionPlan'] as String? ?? '—';
    final isActive  = player['isActive'] as bool? ?? true;
    final coachName = player['assignedCoachName'] as String?;
    final uid         = player['uid'] as String? ?? '';
    final totalAmount = (player['totalAmount'] as num?)?.toDouble() ?? 0.0;

    return GestureDetector(
      onTap: () => _showPaymentSheet(context, ref, uid, name.isEmpty ? email : name, totalAmount),
      child: Container(
        margin: EdgeInsets.only(bottom: 1.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          border: Border.all(
              color: Colors.white.withValues(alpha: 0.07), width: 0.5),
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : '?',
                style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: Colors.white),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name.isEmpty ? email : name,
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700)),
                  SizedBox(height: 0.2.h),
                  Text(
                    [
                      plan,
                      if (coachName != null && coachName.isNotEmpty)
                        L.t('Coach: $coachName', 'مدرب: $coachName'),
                    ].join('  •  '),
                    style: TextStyle(color: Colors.white38, fontSize: 8.sp),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded,
                color: Colors.white24, size: 18),
            SizedBox(width: 1.w),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: isActive ? Hp.good : Colors.red,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showPaymentSheet(BuildContext context, WidgetRef ref, String uid,
      String displayName, double totalAmount) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SuperAdminPaymentSheet(
        uid: uid,
        displayName: displayName,
        totalAmount: totalAmount,
      ),
    );
  }
}

// ── Super Admin Payment Sheet ─────────────────────────────────────────────────
