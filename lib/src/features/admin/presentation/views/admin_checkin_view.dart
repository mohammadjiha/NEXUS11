import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import '../screens/gym_attendance_report_screen.dart';
import '../screens/player_attendance_history_screen.dart';

class AdminCheckinView extends ConsumerStatefulWidget {
  final String gymId;
  final String adminUid;
  /// When set, only players assigned to this coach are shown.
  final String? coachUid;
  const AdminCheckinView(
      {super.key, required this.gymId, required this.adminUid, this.coachUid});

  @override
  ConsumerState<AdminCheckinView> createState() => _AdminCheckinViewState();
}

class _AdminCheckinViewState extends ConsumerState<AdminCheckinView> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkIn(UserModel player) async {
    final repo = ref.read(adminRepositoryProvider);
    try {
      await repo.checkInPlayer(
        gymId: widget.gymId,
        playerUid: player.uid,
        playerName:
            '${player.firstName ?? ''} ${player.lastName ?? ''}'.trim(),
        addedByUid: widget.adminUid,
      );
      ref.invalidate(todayCheckInsProvider(widget.gymId));
      if (mounted) {
        AppSnackbar.success(
          context,
          L.t('${player.firstName ?? player.email} checked in ✅',
              'تم تسجيل حضور ${player.firstName ?? player.email} ✅'),
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackbar.error(
          context,
          e.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final playersAsync = ref.watch(adminPlayersProvider(widget.gymId));
    final checkinsAsync =
        ref.watch(todayCheckInsProvider(widget.gymId));

    final checkedInUids = checkinsAsync.maybeWhen(
      data: (list) => list.map((c) => c['playerUid'] as String).toSet(),
      orElse: () => <String>{},
    );
    // Recorded by the player's phone after 30 minutes inside the gym.
    final autoUids = checkinsAsync.maybeWhen(
      data: (list) => list
          .where((c) => c['auto'] == true)
          .map((c) => c['playerUid'] as String)
          .toSet(),
      orElse: () => <String>{},
    );

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A0F),
        surfaceTintColor: Colors.transparent,
        leading: AppBackButton(onPressed: () => Navigator.pop(context)),
        title: Text(
            widget.coachUid != null
                ? L.t('My Players Check-in', 'تسجيل حضور لاعبيّ')
                : L.t('Attendance / Check-in', 'الحضور / تسجيل الدخول'),
            style: TextStyle(
                color: Colors.white,
                fontSize: 16.sp,
                fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: L.t('Attendance report', 'تقرير الحضور'),
            icon: const Icon(Icons.insights_rounded, color: Color(0xFF34C759)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    GymAttendanceReportScreen(gymId: widget.gymId),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Today's summary
          checkinsAsync.when(
            loading: () => const SizedBox.shrink(),
            error: (e, _) => Padding(
              padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
              child: Container(
                padding: EdgeInsets.all(3.w),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF3B30).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(3.w),
                  border: Border.all(color: const Color(0xFFFF3B30).withValues(alpha: 0.3)),
                ),
                child: Row(children: [
                  const Icon(Icons.warning_amber_rounded,
                      color: Color(0xFFFF9500), size: 18),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      'Check-in data error: $e',
                      style: TextStyle(color: Colors.white54, fontSize: 9.sp),
                    ),
                  ),
                ]),
              ),
            ),
            data: (checkins) => Container(
              margin: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    const Color(0xFF34C759).withValues(alpha: 0.15),
                    const Color(0xFF34C759).withValues(alpha: 0.05),
                  ],
                ),
                borderRadius: BorderRadius.circular(4.w),
                border: Border.all(
                    color: const Color(0xFF34C759).withValues(alpha: 0.25)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF34C759).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.how_to_reg_rounded,
                        color: Color(0xFF34C759), size: 24),
                  ),
                  SizedBox(width: 3.w),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(L.t("Today's Attendance", 'حضور اليوم'),
                          style: TextStyle(
                              color: Colors.white54, fontSize: 10.sp)),
                      Text(L.t('${checkins.length} checked in', 'حضر ${checkins.length}'),
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w800)),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    _todayDate(),
                    style: TextStyle(
                        color: const Color(0xFF34C759),
                        fontSize: 10.sp,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),

          // Search
          Padding(
            padding:
                EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v.toLowerCase()),
              style:
                  TextStyle(color: Colors.white, fontSize: 12.sp),
              decoration: InputDecoration(
                hintText: L.t('Search player...', 'ابحث عن لاعب...'),
                hintStyle:
                    const TextStyle(color: Colors.white38),
                prefixIcon: const Icon(Icons.search_rounded,
                    color: Colors.white38),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.06),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.w),
                  borderSide: BorderSide.none,
                ),
                contentPadding: EdgeInsets.symmetric(
                    horizontal: 4.w, vertical: 1.5.h),
              ),
            ),
          ),

          // Players list
          Expanded(
            child: playersAsync.when(
              loading: () => const SkeletonListPage(count: 6),
              error: (e, _) => Center(
                  child: Text('error_with_detail'.trP(context, {'e': e}),
                      style:
                          const TextStyle(color: Colors.white54))),
              data: (players) {
                final active = players
                    .where((p) =>
                        p.isActive &&
                        !p.isSubscriptionExpired &&
                        (widget.coachUid == null ||
                            p.assignedCoachUid == widget.coachUid) &&
                        (_query.isEmpty ||
                            '${p.firstName} ${p.lastName} ${p.email}'
                                .toLowerCase()
                                .contains(_query)))
                    .toList();

                if (active.isEmpty) {
                  return Center(
                    child: Text(L.t('No active players found', 'لا يوجد لاعبون نشطون'),
                        style: TextStyle(
                            color: Colors.white38,
                            fontSize: 12.sp)),
                  );
                }

                return ListView.builder(
                  padding: EdgeInsets.symmetric(
                      horizontal: 4.w, vertical: 1.h),
                  itemCount: active.length,
                  itemBuilder: (_, i) {
                    final p = active[i];
                    final isCheckedIn =
                        checkedInUids.contains(p.uid);
                    return _PlayerCheckinTile(
                      player: p,
                      isCheckedIn: isCheckedIn,
                      isAuto: autoUids.contains(p.uid),
                      onCheckIn: () => _checkIn(p),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PlayerAttendanceHistoryScreen(
                            gymId: widget.gymId,
                            player: p,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),

        ],
      ),
    );
  }

  String _todayDate() {
    final now = DateTime.now();
    final months = L.isAr
        ? ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
           'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر']
        : ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
           'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[now.month - 1]} ${now.day}';
  }

  String _formatTime(String isoTime) {
    try {
      final dt = DateTime.parse(isoTime).toLocal();
      final h = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
      final m = dt.minute.toString().padLeft(2, '0');
      final ampm = dt.hour >= 12 ? 'PM' : 'AM';
      return '$h:$m $ampm';
    } catch (_) {
      return '';
    }
  }
}

// ─── Player Check-in Tile ─────────────────────────────────────────────────────

class _PlayerCheckinTile extends StatelessWidget {
  final UserModel player;
  final bool isCheckedIn;
  final bool isAuto;
  final VoidCallback onCheckIn;
  final VoidCallback onTap;

  const _PlayerCheckinTile({
    required this.player,
    required this.isCheckedIn,
    this.isAuto = false,
    required this.onCheckIn,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final name =
        '${player.firstName ?? ''} ${player.lastName ?? ''}'.trim();
    final initials =
        '${player.firstName?.isNotEmpty ?? false ? player.firstName![0] : ''}${player.lastName?.isNotEmpty ?? false ? player.lastName![0] : ''}'
            .toUpperCase();

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        color: isCheckedIn
            ? const Color(0xFF34C759).withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: isCheckedIn
              ? const Color(0xFF34C759).withValues(alpha: 0.3)
              : Colors.white.withValues(alpha: 0.07),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 7.w,
            backgroundColor: isCheckedIn
                ? const Color(0xFF34C759).withValues(alpha: 0.2)
                : const Color(0xFFFF3B30).withValues(alpha: 0.15),
            child: Text(
              initials.isNotEmpty ? initials : '?',
              style: TextStyle(
                  color: isCheckedIn
                      ? const Color(0xFF34C759)
                      : const Color(0xFFFF3B30),
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(width: 4.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name.isNotEmpty ? name : player.email,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w600)),
                if (player.subscriptionPlan != null)
                  Text(player.subscriptionPlan!,
                      style: TextStyle(
                          color: Colors.white38, fontSize: 13.sp)),
                if (isCheckedIn && isAuto)
                  Padding(
                    padding: EdgeInsets.only(top: 0.4.h),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.location_on_rounded,
                            size: 12.sp, color: const Color(0xFF64A0FF)),
                        SizedBox(width: 1.w),
                        Text(
                          L.t('Automatic (location)', 'تلقائي من الموقع'),
                          style: TextStyle(
                            color: const Color(0xFF64A0FF),
                            fontSize: 11.5.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          isCheckedIn
              ? Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 5.w, vertical: 1.5.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFF34C759).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_rounded,
                          color: const Color(0xFF34C759), size: 18.sp),
                      SizedBox(width: 1.w),
                      Text(L.t('In', 'حضر'),
                          style: TextStyle(
                              color: const Color(0xFF34C759),
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700)),
                    ],
                  ),
                )
              : ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF34C759),
                    padding: EdgeInsets.symmetric(
                        horizontal: 5.w, vertical: 1.5.h),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onCheckIn,
                  child: Text('check_in_btn'.tr(context),
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700)),
                ),
        ],
      ),
      ),
    );
  }
}
