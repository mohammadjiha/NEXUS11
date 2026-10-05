import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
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

  /// The coach opens this from their (light, player-style) home; the admin
  /// from the (dark) admin panel. Same screen, same data and writes — only
  /// the palette follows where you came from.
  // The admin panel is in the player look too now — one palette for both.
  bool get _light => true;
  Color get _bg => _light ? Ax.ground : const Color(0xFF0A0A0F);
  Color get _ink => _light ? Ax.ink : Colors.white;
  Color get _muted => _light ? Ax.muted : Colors.white54;
  Color get _field => _light ? Colors.white : Colors.white.withValues(alpha: 0.06);
  Color get _good => _light ? Ax.goodText : const Color(0xFF34C759);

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

    // Everyone this screen is about (all active players, or a coach's own),
    // before the search filter — the summary counts them, not the gym.
    final pool = (playersAsync.asData?.value ?? const <UserModel>[])
        .where((p) =>
            p.isActive &&
            !p.isSubscriptionExpired &&
            (widget.coachUid == null || p.assignedCoachUid == widget.coachUid))
        .toList();
    final cameCount = pool.where((p) => checkedInUids.contains(p.uid)).length;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _light ? Colors.white : _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: _ink),
        leading: _light
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: Ax.ink),
                onPressed: () => Navigator.pop(context),
              )
            : AppBackButton(onPressed: () => Navigator.pop(context)),
        title: Text(
            widget.coachUid != null
                ? L.t('My Players Check-in', 'تسجيل حضور لاعبيّ')
                : L.t('Attendance / Check-in', 'الحضور / تسجيل الدخول'),
            style: _light
                ? Ax.title
                : TextStyle(color: Colors.white, fontSize: 16.sp, fontWeight: FontWeight.w700)),
        actions: [
          // Labelled: an unlabelled chart icon is easy to miss.
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => GymAttendanceReportScreen(gymId: widget.gymId),
              ),
            ),
            icon: Icon(Icons.insights_rounded, color: _good, size: 18.sp),
            label: Text(L.t('Report', 'التقرير'),
                style: TextStyle(color: _good, fontSize: 13.sp, fontWeight: FontWeight.w800)),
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
                      style: TextStyle(color: _muted, fontSize: 11.5.sp),
                    ),
                  ),
                ]),
              ),
            ),
            data: (checkins) => _light
                ? _lightSummary(cameCount, pool.length)
                : Container(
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
                                style: TextStyle(color: Colors.white54, fontSize: 12.sp)),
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
                              fontSize: 12.sp,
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
              style: TextStyle(color: _ink, fontSize: 12.sp),
              decoration: InputDecoration(
                hintText: L.t('Search player...', 'ابحث عن لاعب...'),
                hintStyle: TextStyle(color: _light ? Ax.muted : Colors.white38),
                prefixIcon: Icon(Icons.search_rounded,
                    color: _light ? Ax.muted : Colors.white38),
                filled: true,
                fillColor: _field,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.w),
                  borderSide: _light ? const BorderSide(color: Ax.line) : BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.w),
                  borderSide: _light ? const BorderSide(color: Ax.line) : BorderSide.none,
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
                      style: TextStyle(color: _muted))),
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
                            color: _light ? Ax.muted : Colors.white38,
                            fontSize: 12.sp)),
                  );
                }

                // Who still needs checking in comes first — that is the list
                // the coach is working through. Those already in follow,
                // under their own heading.
                final waiting = active.where((p) => !checkedInUids.contains(p.uid)).toList();
                final inside = active.where((p) => checkedInUids.contains(p.uid)).toList();

                Widget tile(UserModel p) => _PlayerCheckinTile(
                      player: p,
                      isCheckedIn: checkedInUids.contains(p.uid),
                      isAuto: autoUids.contains(p.uid),
                      light: _light,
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

                return ListView(
                  padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 4.h),
                  children: [
                    if (waiting.isNotEmpty) ...[
                      _groupLabel(L.t('Not in yet (${waiting.length})', 'لسا ما حضروا (${waiting.length})')),
                      for (final p in waiting) tile(p),
                    ],
                    if (inside.isNotEmpty) ...[
                      _groupLabel(L.t('Checked in (${inside.length})', 'حضروا (${inside.length})')),
                      for (final p in inside) tile(p),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupLabel(String text) => Padding(
        padding: EdgeInsets.only(top: 1.h, bottom: 1.h),
        child: Text(text,
            style: TextStyle(color: _muted, fontSize: 13.sp, fontWeight: FontWeight.w800)),
      );

  /// The coach's summary: their players, not the whole gym.
  Widget _lightSummary(int came, int total) {
    final pct = total == 0 ? 0.0 : came / total;
    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Ax.hero,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Ax.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(L.t("Today's attendance", 'حضور اليوم'),
                    style: TextStyle(color: Ax.onHeroMuted, fontSize: 12.sp, fontWeight: FontWeight.w700)),
              ),
              Text(_todayDate(),
                  style: TextStyle(color: Ax.onHeroMuted, fontSize: 12.sp, fontWeight: FontWeight.w700)),
            ],
          ),
          SizedBox(height: 0.6.h),
          Text(L.t('$came of $total came', 'حضر $came من $total'),
              style: TextStyle(color: Colors.white, fontSize: 19.sp, fontWeight: FontWeight.w900)),
          SizedBox(height: 1.2.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 8,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              valueColor: const AlwaysStoppedAnimation(Ax.goodOnHero),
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
  final bool light;

  const _PlayerCheckinTile({
    required this.player,
    required this.isCheckedIn,
    this.isAuto = false,
    this.light = false,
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
        color: light
            ? Colors.white
            : (isCheckedIn
                ? const Color(0xFF34C759).withValues(alpha: 0.06)
                : Colors.white.withValues(alpha: 0.04)),
        borderRadius: BorderRadius.circular(light ? 5.w : 3.w),
        border: light
            ? null
            : Border.all(
                color: isCheckedIn
                    ? const Color(0xFF34C759).withValues(alpha: 0.3)
                    : Colors.white.withValues(alpha: 0.07),
              ),
        boxShadow: light ? Ax.cardShadow : null,
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 7.w,
            backgroundColor: light
                ? (isCheckedIn ? Ax.goodBg : Ax.fill)
                : (isCheckedIn
                    ? const Color(0xFF34C759).withValues(alpha: 0.2)
                    : const Color(0xFFFF3B30).withValues(alpha: 0.15)),
            child: Text(
              initials.isNotEmpty ? initials : '?',
              style: TextStyle(
                  color: light
                      ? (isCheckedIn ? Ax.goodText : Ax.inkSoft)
                      : (isCheckedIn
                          ? const Color(0xFF34C759)
                          : const Color(0xFFFF3B30)),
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
                        color: light ? Ax.ink : Colors.white,
                        fontSize: 16.sp,
                        fontWeight: light ? FontWeight.w800 : FontWeight.w600)),
                if (player.subscriptionPlan != null)
                  Text(player.subscriptionPlan!,
                      style: TextStyle(
                          color: light ? Ax.muted : Colors.white38, fontSize: 13.sp)),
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
                            fontSize: 13.sp,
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
                    color: light ? Ax.goodBg : const Color(0xFF34C759).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_rounded,
                          color: light ? Ax.goodText : const Color(0xFF34C759), size: 18.sp),
                      SizedBox(width: 1.w),
                      Text(L.t('In', 'حضر'),
                          style: TextStyle(
                              color: light ? Ax.goodText : const Color(0xFF34C759),
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700)),
                    ],
                  ),
                )
              : ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: light ? Ax.orange : const Color(0xFF34C759),
                    elevation: 0,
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
                          color: light ? Ax.ink : Colors.white,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700)),
                ),
        ],
      ),
      ),
    );
  }
}
