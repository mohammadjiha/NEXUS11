import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

/// Per-player attendance history. Shows how many times a player checked in
/// over a chosen period (week / 2w / 3w / month / custom range), a monthly
/// calendar with attended days marked, and a dated list of every visit.
///
/// Reads the existing `gyms/{gymId}/checkins` records — nothing about how
/// check-ins are recorded changes. Uses the gym's natural LIGHT theme.
class PlayerAttendanceHistoryScreen extends ConsumerStatefulWidget {
  final String gymId;
  final UserModel player;
  const PlayerAttendanceHistoryScreen({
    super.key,
    required this.gymId,
    required this.player,
  });

  @override
  ConsumerState<PlayerAttendanceHistoryScreen> createState() =>
      _PlayerAttendanceHistoryScreenState();
}

enum _Period { week, twoWeeks, threeWeeks, month, custom }

class _PlayerAttendanceHistoryScreenState
    extends ConsumerState<PlayerAttendanceHistoryScreen> {
  _Period _period = _Period.week;
  DateTimeRange? _customRange;

  // Which month the calendar is currently showing.
  late DateTime _calMonth;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _calMonth = DateTime(now.year, now.month);
  }

  // ── Light palette (matches AppTheme.lightTheme) ──────────────────────────
  static const _green = Hp.good;
  static const _bg = Hp.ground; // scaffold
  static const _card = Colors.white; // cards
  static const _ink = Hp.ink; // primary text
  static const _ink2 = Hp.inkSoft; // secondary text
  static const _ink3 = Hp.muted; // tertiary text
  static const _line = Hp.line; // borders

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

  /// The active [from, to] range (both at day granularity, inclusive).
  ({DateTime from, DateTime to}) _activeRange() {
    if (_period == _Period.custom && _customRange != null) {
      final f = _customRange!.start;
      final t = _customRange!.end;
      return (
        from: DateTime(f.year, f.month, f.day),
        to: DateTime(t.year, t.month, t.day, 23, 59, 59),
      );
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 23, 59, 59);
    final from = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: _periodDays(_period) - 1));
    return (from: from, to: today);
  }

  static DateTime? _parseKey(Map<String, dynamic> rec) {
    final key = rec['dateKey'] as String?;
    final fromKey = key == null ? null : DateTime.tryParse(key);
    if (fromKey != null) return fromKey;
    final iso = rec['checkedInAt'] as String?;
    final d = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    if (d != null) return DateTime(d.year, d.month, d.day);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final historyAsync = ref.watch(playerCheckInHistoryProvider(
      (gymId: widget.gymId, playerUid: widget.player.uid),
    ));

    final name =
        '${widget.player.firstName ?? ''} ${widget.player.lastName ?? ''}'
            .trim();

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: AppBackButton(onPressed: () => Navigator.pop(context)),
        title: Text(
          L.t('Attendance History', 'سجل الحضور'),
          style: TextStyle(
              color: _ink, fontSize: 18.sp, fontWeight: FontWeight.w700),
        ),
      ),
      body: historyAsync.when(
        loading: () => const SkeletonListPage(),
        error: (e, _) => Center(
          child: Padding(
            padding: EdgeInsets.all(6.w),
            child: Text('${L.t('Error', 'خطأ')}: $e',
                textAlign: TextAlign.center,
                style: const TextStyle(color: _ink2)),
          ),
        ),
        data: (history) {
          final attendedKeys = <String>{
            for (final r in history)
              if (r['dateKey'] is String) r['dateKey'] as String,
          };

          final range = _activeRange();
          final inRange = history.where((r) {
            final d = _parseKey(r);
            if (d == null) return false;
            return !d.isBefore(DateTime(range.from.year, range.from.month,
                    range.from.day)) &&
                !d.isAfter(range.to);
          }).toList();

          return ListView(
            padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 4.h),
            children: [
              _buildHeader(name),
              SizedBox(height: 2.h),
              _buildPeriodChips(),
              SizedBox(height: 2.h),
              _buildCountCard(inRange.length, range),
              SizedBox(height: 2.5.h),
              _MonthCalendar(
                month: _calMonth,
                attendedKeys: attendedKeys,
                onPrev: () => setState(() =>
                    _calMonth = DateTime(_calMonth.year, _calMonth.month - 1)),
                onNext: () => setState(() =>
                    _calMonth = DateTime(_calMonth.year, _calMonth.month + 1)),
              ),
              SizedBox(height: 2.5.h),
              Text(
                L.t('Visits in this period', 'الزيارات خلال هذه المدة'),
                style: TextStyle(
                    color: _ink,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 1.h),
              if (inRange.isEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 3.h),
                  child: Center(
                    child: Text(
                      L.t('No visits in this period', 'لا زيارات خلال هذه المدة'),
                      style: TextStyle(color: _ink3, fontSize: 14.sp),
                    ),
                  ),
                )
              else
                ...inRange.map(_buildVisitTile),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(String name) {
    final initials =
        '${widget.player.firstName?.isNotEmpty ?? false ? widget.player.firstName![0] : ''}${widget.player.lastName?.isNotEmpty ?? false ? widget.player.lastName![0] : ''}'
            .toUpperCase();
    return Row(
      children: [
        UserAvatar(
          size: 14.w,
          photoUrl: widget.player.photoUrl,
          avatarId: widget.player.avatarId,
          initials: initials,
        ),
        SizedBox(width: 3.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name.isNotEmpty ? name : widget.player.email,
                  style: TextStyle(
                      color: _ink,
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w800)),
              if (widget.player.subscriptionPlan != null)
                Text(widget.player.subscriptionPlan!,
                    style: TextStyle(color: _ink3, fontSize: 14.sp)),
            ],
          ),
        ),
      ],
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
                    color: selected ? Hp.ink : _ink2,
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

  Widget _buildCountCard(int count, ({DateTime from, DateTime to}) range) {
    final label = _period == _Period.custom && _customRange != null
        ? '${_fmtDate(range.from)} → ${_fmtDate(range.to)}'
        : L.t('Last ${_periodDays(_period)} days',
            'آخر ${_periodDays(_period)} يوم');
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(5.w),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          _green.withValues(alpha: 0.16),
          _green.withValues(alpha: 0.06),
        ]),
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: _green.withValues(alpha: 0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: _ink2, fontSize: 13.sp)),
          SizedBox(height: 0.6.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('$count',
                  style: TextStyle(
                      color: _ink,
                      fontSize: 30.sp,
                      fontWeight: FontWeight.w900)),
              SizedBox(width: 2.w),
              Text(L.t('visits', 'مرة حضور'),
                  style: TextStyle(
                      color: _ink2,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVisitTile(Map<String, dynamic> rec) {
    final d = _parseKey(rec);
    final time = _fmtTime(rec['checkedInAt'] as String?);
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
          AppIcon(AppIcons.calendar, size: (18.sp) * 1.3),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(d != null ? _fmtDateLong(d) : '—',
                style: TextStyle(
                    color: _ink,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w600)),
          ),
          if (time.isNotEmpty)
            Text(time, style: TextStyle(color: _ink2, fontSize: 14.sp)),
        ],
      ),
    );
  }

  static const _monthsEn = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];
  static const _monthsAr = [
    'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
    'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
  ];

  String _fmtDate(DateTime d) {
    final m = (L.isAr ? _monthsAr : _monthsEn)[d.month - 1];
    return '${d.day} $m';
  }

  String _fmtDateLong(DateTime d) {
    final m = (L.isAr ? _monthsAr : _monthsEn)[d.month - 1];
    return '${d.day} $m ${d.year}';
  }

  String _fmtTime(String? iso) {
    if (iso == null) return '';
    try {
      final dt = DateTime.parse(iso).toLocal();
      final h = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
      final m = dt.minute.toString().padLeft(2, '0');
      final ampm = dt.hour >= 12 ? 'PM' : 'AM';
      return '$h:$m $ampm';
    } catch (caught) {
      logIgnoredError(caught, 'admin.player_attendance_history_screen');
      return '';
    }
  }
}

/// A compact month grid. Days that have a check-in (present in [attendedKeys]
/// as 'YYYY-MM-DD') are filled green. Arrows move between months. Light theme.
class _MonthCalendar extends StatelessWidget {
  final DateTime month; // any day in the month; only year+month used
  final Set<String> attendedKeys;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  const _MonthCalendar({
    required this.month,
    required this.attendedKeys,
    required this.onPrev,
    required this.onNext,
  });

  static const _green = Hp.good;
  static const _card = Colors.white;
  static const _ink = Hp.ink;
  static const _ink2 = Hp.inkSoft;
  static const _ink3 = Hp.muted;
  static const _line = Hp.line;

  static const _monthsEn = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];
  static const _monthsAr = [
    'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
    'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'
  ];

  String _key(int year, int m, int day) =>
      '$year-${m.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final year = month.year;
    final m = month.month;
    final daysInMonth = DateTime(year, m + 1, 0).day;
    // weekday of the 1st: DateTime.weekday is 1=Mon..7=Sun. Grid starts Sunday.
    final firstWeekday = DateTime(year, m).weekday % 7; // Sun=0..Sat=6
    final title = '${(L.isAr ? _monthsAr : _monthsEn)[m - 1]} $year';

    final now = DateTime.now();
    final headers = L.isAr
        ? ['أحد', 'إثن', 'ثلا', 'أرب', 'خمي', 'جمع', 'سبت']
        : ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];

    final cells = <Widget>[];
    for (var i = 0; i < firstWeekday; i++) {
      cells.add(const SizedBox.shrink());
    }
    for (var day = 1; day <= daysInMonth; day++) {
      final attended = attendedKeys.contains(_key(year, m, day));
      final isToday = now.year == year && now.month == m && now.day == day;
      cells.add(Container(
        decoration: BoxDecoration(
          color: attended ? _green : Colors.transparent,
          shape: BoxShape.circle,
          border: isToday && !attended
              ? Border.all(color: _green.withValues(alpha: 0.7))
              : null,
        ),
        alignment: Alignment.center,
        child: Text('$day',
            style: TextStyle(
                color: attended ? Hp.ink : _ink2,
                fontSize: 13.sp,
                fontWeight:
                    attended ? FontWeight.w800 : FontWeight.w500)),
      ));
    }

    return Container(
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: _line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                icon: const AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true, color: _ink2),
                onPressed: onPrev,
              ),
              Expanded(
                child: Text(title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: _ink,
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800)),
              ),
              IconButton(
                icon: const AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true, color: _ink2),
                onPressed: onNext,
              ),
            ],
          ),
          SizedBox(height: 0.5.h),
          Row(
            children: headers
                .map((h) => Expanded(
                      child: Text(h,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: _ink3,
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700)),
                    ))
                .toList(),
          ),
          SizedBox(height: 1.h),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 1.h,
            crossAxisSpacing: 1.w,
            children: cells,
          ),
        ],
      ),
    );
  }
}
