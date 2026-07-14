import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../data/admin_repository.dart';

/// Gym-wide attendance report. For a chosen period it shows the total number
/// of check-ins, how many distinct players attended, and a ranking of players
/// by how many times each visited. Visible to the gym owner and coaches (both
/// see the same gym-wide totals). Uses the gym's natural LIGHT theme.
class GymAttendanceReportScreen extends ConsumerStatefulWidget {
  final String gymId;
  const GymAttendanceReportScreen({super.key, required this.gymId});

  @override
  ConsumerState<GymAttendanceReportScreen> createState() =>
      _GymAttendanceReportScreenState();
}

enum _Period { week, twoWeeks, threeWeeks, month, custom }

class _GymAttendanceReportScreenState
    extends ConsumerState<GymAttendanceReportScreen> {
  _Period _period = _Period.week;
  DateTimeRange? _customRange;

  // ── Light palette (matches AppTheme.lightTheme) ──────────────────────────
  static const _green = Color(0xFF34C759);
  static const _bg = Color(0xFFF5F5F7);
  static const _card = Colors.white;
  static const _ink = Color(0xFF1C1C1E);
  static const _ink2 = Color(0xFF6E6E73);
  static const _ink3 = Color(0xFF8E8E93);
  static const _line = Color(0xFFE5E5EA);

  int _periodDays(_Period p) {
    switch (p) {
      case _Period.week:
        return 7;
      case _Period.twoWeeks:
        return 14;
      case _Period.threeWeeks:
        return 21;
      case _Period.month:
        return 30;
      case _Period.custom:
        return 0;
    }
  }

  String _key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  ({DateTime from, DateTime to}) _activeRange() {
    if (_period == _Period.custom && _customRange != null) {
      return (from: _customRange!.start, to: _customRange!.end);
    }
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: _periodDays(_period) - 1));
    return (from: from, to: now);
  }

  @override
  Widget build(BuildContext context) {
    final range = _activeRange();
    final reportAsync = ref.watch(gymCheckInHistoryProvider((
      gymId: widget.gymId,
      fromKey: _key(range.from),
      toKey: _key(range.to),
    )));

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: _ink),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          L.t('Attendance Report', 'تقرير الحضور'),
          style: TextStyle(
              color: _ink, fontSize: 18.sp, fontWeight: FontWeight.w700),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 0),
            child: _buildPeriodChips(),
          ),
          SizedBox(height: 2.h),
          Expanded(
            child: reportAsync.when(
              loading: () =>
                  const Center(child: CircularProgressIndicator(color: _green)),
              error: (e, _) => Center(
                child: Padding(
                  padding: EdgeInsets.all(6.w),
                  child: Text('${L.t('Error', 'خطأ')}: $e',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _ink2)),
                ),
              ),
              data: (records) {
                // Aggregate per player.
                final counts = <String, int>{};
                final names = <String, String>{};
                for (final r in records) {
                  final uid = r['playerUid'] as String?;
                  if (uid == null) continue;
                  counts[uid] = (counts[uid] ?? 0) + 1;
                  names[uid] = (r['playerName'] as String?)?.trim().isNotEmpty ==
                          true
                      ? (r['playerName'] as String).trim()
                      : (names[uid] ?? '—');
                }
                final ranked = counts.entries.toList()
                  ..sort((a, b) => b.value.compareTo(a.value));

                return ListView(
                  padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 4.h),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _statCard(
                            L.t('Total check-ins', 'إجمالي الحضور'),
                            '${records.length}',
                            Icons.how_to_reg_rounded,
                          ),
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: _statCard(
                            L.t('Players attended', 'لاعبون حضروا'),
                            '${counts.length}',
                            Icons.groups_rounded,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 2.5.h),
                    Text(
                      L.t('Most active players', 'الأكثر حضوراً'),
                      style: TextStyle(
                          color: _ink,
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 1.h),
                    if (ranked.isEmpty)
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 4.h),
                        child: Center(
                          child: Text(
                            L.t('No check-ins in this period',
                                'لا حضور خلال هذه المدة'),
                            style: TextStyle(color: _ink3, fontSize: 14.sp),
                          ),
                        ),
                      )
                    else
                      ...ranked.asMap().entries.map((e) {
                        final rank = e.key + 1;
                        final uid = e.value.key;
                        return _rankTile(rank, names[uid] ?? '—', e.value.value);
                      }),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _statCard(String label, String value, IconData icon) {
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          _green.withValues(alpha: 0.16),
          _green.withValues(alpha: 0.05),
        ]),
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: _green.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: _green, size: 22.sp),
          SizedBox(height: 1.h),
          Text(value,
              style: TextStyle(
                  color: _ink,
                  fontSize: 25.sp,
                  fontWeight: FontWeight.w900)),
          SizedBox(height: 0.3.h),
          Text(label, style: TextStyle(color: _ink2, fontSize: 12.sp)),
        ],
      ),
    );
  }

  Widget _rankTile(int rank, String name, int visits) {
    final medal = rank == 1
        ? const Color(0xFFFFB300) // amber gold (readable on light)
        : rank == 2
            ? const Color(0xFF9E9E9E)
            : rank == 3
                ? const Color(0xFFB87333)
                : _ink3;
    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          Container(
            width: 8.w,
            height: 8.w,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: medal.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Text('$rank',
                style: TextStyle(
                    color: medal,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800)),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: _ink,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w600)),
          ),
          Text(
            L.t('$visits visits', '$visits مرة'),
            style: TextStyle(
                color: _green, fontSize: 14.sp, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodChips() {
    Widget chip(String label, _Period p) {
      final selected = _period == p;
      return Padding(
        padding: EdgeInsets.only(right: 2.w),
        child: GestureDetector(
          onTap: () async {
            if (p == _Period.custom) {
              final now = DateTime.now();
              final picked = await showDateRangePicker(
                context: context,
                firstDate: DateTime(now.year - 3),
                lastDate: now,
                initialDateRange: _customRange ??
                    DateTimeRange(
                        start: now.subtract(const Duration(days: 7)),
                        end: now),
              );
              if (picked != null) {
                setState(() {
                  _customRange = picked;
                  _period = _Period.custom;
                });
              }
            } else {
              setState(() => _period = p);
            }
          },
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
            decoration: BoxDecoration(
              color: selected ? _green : _card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: selected ? _green : _line),
            ),
            child: Text(label,
                style: TextStyle(
                    color: selected ? Colors.white : _ink2,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700)),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip(L.t('Week', 'أسبوع'), _Period.week),
          chip(L.t('2 Weeks', 'أسبوعين'), _Period.twoWeeks),
          chip(L.t('3 Weeks', '3 أسابيع'), _Period.threeWeeks),
          chip(L.t('Month', 'شهر'), _Period.month),
          chip(L.t('Custom', 'مخصص'), _Period.custom),
        ],
      ),
    );
  }
}
