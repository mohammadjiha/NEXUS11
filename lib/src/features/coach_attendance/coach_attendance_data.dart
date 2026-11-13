import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/app_localizations.dart';
import '../user/data/user_repository.dart' show firestoreProvider;

/// Automatic attendance — what the app reads and shows.
///
/// Nothing here decides attendance: the server does (functions/attendance.js,
/// presence_engine.js) and is the only writer of the records below. The app
/// reads them, lets the club's owner/admin set the rules and the coaches'
/// hours, and asks the server for audited corrections.
///
///   gyms/{gymId}.attendanceSettings          the club's rules (owner/admin)
///   gyms/{gymId}/coachShifts/{coachUid}      weekly hours (owner/admin)
///   gyms/{gymId}/presenceState/{uid}         where each member is now
///   gyms/{gymId}/attendanceSessions/{id}     each confirmed presence period
///   gyms/{gymId}/attendanceDays/{uid_date}   a coach's day against the hours
///   gyms/{gymId}/attendanceCorrections/{id}  the corrections' audit log

String dayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _hhmm(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

TimeOfDay? parseHhmm(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(v.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (h > 23 || min > 59) return null;
  return TimeOfDay(hour: h, minute: min);
}

/// 9:05 ص / 5:30 م — or 9:05 AM in English.
String formatClock(TimeOfDay t) {
  final h12 = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
  final mm = t.minute.toString().padLeft(2, '0');
  return '$h12:$mm ${t.period == DayPeriod.am ? L.t('AM', 'ص') : L.t('PM', 'م')}';
}

String formatMs(num? ms) => ms == null
    ? '—'
    : formatClock(
        TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(ms.toInt())),
      );

String formatMinutes(num m) {
  final total = m.round();
  final h = total ~/ 60;
  final r = total % 60;
  if (h == 0) return L.t('$r min', '$r د');
  return r == 0 ? L.t('${h}h', '$hس') : L.t('${h}h ${r}m', '$hس $rد');
}

String weekdayName(int d) => switch (d) {
  1 => L.t('Monday', 'الاثنين'),
  2 => L.t('Tuesday', 'الثلاثاء'),
  3 => L.t('Wednesday', 'الأربعاء'),
  4 => L.t('Thursday', 'الخميس'),
  5 => L.t('Friday', 'الجمعة'),
  6 => L.t('Saturday', 'السبت'),
  _ => L.t('Sunday', 'الأحد'),
};

/// Saturday first, as the week runs in the region.
const kWeekOrder = [6, 7, 1, 2, 3, 4, 5];

// ── Settings ────────────────────────────────────────────────────────────────

/// The club's attendance rules. Defaults match the server's
/// (presence_engine.js DEFAULT_SETTINGS); the server clamps every value.
class AttendanceSettings {
  const AttendanceSettings({
    this.coachEntryConfirmMin = 10,
    this.coachExitGraceMin = 60,
    this.playerConfirmMin = 30,
    this.playerExitGraceMin = 10,
    this.lateGraceMin = 10,
    this.breakPaid = false,
    this.overtimeCountAll = false,
  });

  final int coachEntryConfirmMin;
  final int coachExitGraceMin;
  final int playerConfirmMin;
  final int playerExitGraceMin;
  final int lateGraceMin;

  /// Time away inside the shift counts as work.
  final bool breakPaid;

  /// Every minute present outside the shift counts as overtime (otherwise
  /// only what the admin approves).
  final bool overtimeCountAll;

  static AttendanceSettings fromGym(Map<String, dynamic>? gym) {
    final m = gym?['attendanceSettings'];
    if (m is! Map) return const AttendanceSettings();
    int n(String k, int d) => (m[k] as num?)?.round() ?? d;
    return AttendanceSettings(
      coachEntryConfirmMin: n('coachEntryConfirmMin', 10),
      coachExitGraceMin: n('coachExitGraceMin', 60),
      playerConfirmMin: n('playerConfirmMin', 30),
      playerExitGraceMin: n('playerExitGraceMin', 10),
      lateGraceMin: n('lateGraceMin', 10),
      breakPaid: m['breakPolicy'] == 'paid',
      overtimeCountAll: m['overtimePolicy'] == 'count_all',
    );
  }

  Map<String, dynamic> toMap() => {
    'coachEntryConfirmMin': coachEntryConfirmMin,
    'coachExitGraceMin': coachExitGraceMin,
    'playerConfirmMin': playerConfirmMin,
    'playerExitGraceMin': playerExitGraceMin,
    'lateGraceMin': lateGraceMin,
    'breakPolicy': breakPaid ? 'paid' : 'unpaid',
    'overtimePolicy': overtimeCountAll ? 'count_all' : 'approved_only',
  };
}

// ── Schedule ────────────────────────────────────────────────────────────────

class ShiftPeriod {
  const ShiftPeriod(this.start, this.end);
  final TimeOfDay start;
  final TimeOfDay end;

  /// The period runs past midnight.
  bool get overnight =>
      end.hour * 60 + end.minute <= start.hour * 60 + start.minute;

  String get label => '${formatClock(start)} – ${formatClock(end)}';

  Map<String, String> toMap() => {'start': _hhmm(start), 'end': _hhmm(end)};

  static ShiftPeriod? fromMap(Object? m) {
    if (m is! Map) return null;
    final s = parseHhmm(m['start']);
    final e = parseHhmm(m['end']);
    return s == null || e == null ? null : ShiftPeriod(s, e);
  }
}

/// A coach's weekly hours: for each weekday (1 = Monday … 7 = Sunday) zero
/// or more periods. A day with none is a day off.
class WeeklySchedule {
  const WeeklySchedule(this.days);
  final Map<int, List<ShiftPeriod>> days;

  static const empty = WeeklySchedule({});

  List<ShiftPeriod> on(int weekday) => days[weekday] ?? const [];

  bool get isEmpty => days.values.every((l) => l.isEmpty);

  /// Detect overlapping intervals, including overnight and Sunday/Monday.
  bool get hasOverlap {
    final ranges = <(int, int)>[];
    for (final e in days.entries) {
      for (final p in e.value) {
        final start = (e.key - 1) * 1440 + p.start.hour * 60 + p.start.minute;
        var end = (e.key - 1) * 1440 + p.end.hour * 60 + p.end.minute;
        if (end <= start) end += 1440;
        ranges.add((start, end));
      }
    }
    for (var i = 0; i < ranges.length; i++) {
      for (var j = i + 1; j < ranges.length; j++) {
        for (final offset in [-10080, 0, 10080]) {
          if (ranges[i].$1 < ranges[j].$2 + offset &&
              ranges[j].$1 + offset < ranges[i].$2) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Reads `schedule` and the older single shift (start, end, days).
  static WeeklySchedule fromDoc(Map<String, dynamic>? d) {
    if (d == null) return empty;
    final sched = d['schedule'];
    if (sched is Map) {
      return WeeklySchedule({
        for (final e in sched.entries)
          if (int.tryParse('${e.key}') case final k? when k >= 1 && k <= 7)
            k: [
              for (final p in (e.value is List ? e.value as List : const []))
                ?ShiftPeriod.fromMap(p),
            ],
      });
    }
    final single = ShiftPeriod.fromMap(d);
    if (single == null) return empty;
    final days = [
      for (final x in (d['days'] as List? ?? const []))
        if (x is num) x.toInt(),
    ];
    return WeeklySchedule({
      for (var w = 1; w <= 7; w++)
        if (days.isEmpty || days.contains(w)) w: [single],
    });
  }

  Map<String, dynamic> toMap() => {
    'schedule': {
      for (final e in days.entries)
        '${e.key}': [for (final p in e.value) p.toMap()],
    },
  };

  /// Scheduled minutes on [weekday].
  int minutesOn(int weekday) => on(weekday).fold(0, (a, p) {
    var m =
        (p.end.hour * 60 + p.end.minute) - (p.start.hour * 60 + p.start.minute);
    if (m <= 0) m += 24 * 60;
    return a + m;
  });
}

// ── Records ─────────────────────────────────────────────────────────────────

/// Where a member is now, as the server last decided.
class PresenceNow {
  const PresenceNow({
    required this.uid,
    required this.name,
    required this.role,
    required this.phase,
    this.lastSampleAt,
    this.entryAt,
    this.exitAt,
    this.sessionEntryAt,
    this.mockSeen = false,
  });

  final String uid;
  final String name;
  final String role;

  /// Outside | EntryPending | Inside | ExitPending | LocationUnverified
  final String phase;
  final int? lastSampleAt;
  final int? entryAt;
  final int? exitAt;
  final int? sessionEntryAt;
  final bool mockSeen;

  static PresenceNow fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    final eng = m['engine'] is Map
        ? Map<String, dynamic>.from(m['engine'] as Map)
        : const <String, dynamic>{};
    final sess = eng['session'] is Map
        ? Map<String, dynamic>.from(eng['session'] as Map)
        : null;
    return PresenceNow(
      uid: d.id,
      name: (m['name'] as String?) ?? '',
      role: (m['role'] as String?) ?? '',
      phase: (m['phase'] as String?) ?? 'Outside',
      lastSampleAt: (m['lastSampleAt'] as num?)?.toInt(),
      entryAt: (eng['entryAt'] as num?)?.toInt(),
      exitAt: (sess?['exitDetectedAt'] as num?)?.toInt(),
      sessionEntryAt: (sess?['entryDetectedAt'] as num?)?.toInt(),
      mockSeen: m['mockSeenAt'] != null,
    );
  }
}

(String, Color) phaseLabel(String phase) => switch (phase) {
  'Inside' => (L.t('In the gym', 'داخل النادي'), const Color(0xFF047857)),
  'EntryPending' => (
    L.t('Arriving (confirming)', 'وصل — قيد التأكيد'),
    const Color(0xFF4F46E5),
  ),
  'ExitPending' => (
    L.t('Stepped out (pending)', 'طلع مؤقتاً — خروج قيد التأكيد'),
    const Color(0xFFB45309),
  ),
  'LocationUnverified' => (
    L.t('Location unverified', 'تعذّر التحقق من الموقع'),
    const Color(0xFFB91C1C),
  ),
  _ => (L.t('Not in the gym', 'برّا النادي'), const Color(0xFF6B7280)),
};

class AttendancePeriod {
  const AttendancePeriod({
    required this.sessionId,
    required this.start,
    required this.end,
    required this.open,
    required this.estimated,
    required this.breaks,
  });
  final String sessionId;
  final int start;
  final int? end;
  final bool open;
  final bool estimated;
  final List<(int, int?)> breaks;
}

class DayShift {
  const DayShift({
    required this.startText,
    required this.endText,
    required this.status,
    required this.lateMin,
    required this.earlyLeaveMin,
    this.arrivedAt,
  });
  final String startText;
  final String endText;
  final String status;
  final int lateMin;
  final int earlyLeaveMin;
  final int? arrivedAt;

  String get label {
    final s = parseHhmm(startText);
    final e = parseHhmm(endText);
    return s == null || e == null
        ? '$startText – $endText'
        : '${formatClock(s)} – ${formatClock(e)}';
  }
}

/// A coach's day, as the server summed it up (attendanceDays).
class AttendanceDay {
  const AttendanceDay({
    required this.id,
    required this.userId,
    required this.name,
    required this.dateKey,
    required this.status,
    required this.shifts,
    required this.periods,
    required this.presenceMin,
    required this.inShiftMin,
    required this.outsideShiftMin,
    required this.breakMin,
    required this.unverifiedMin,
    required this.lateMin,
    required this.earlyLeaveMin,
    required this.overtimeCandidateMin,
    required this.overtimeCountedMin,
    required this.approvedOvertimeMin,
    required this.creditedMin,
    required this.corrected,
    this.firstInAt,
    this.lastOutAt,
  });

  final String id;
  final String userId;
  final String name;
  final String dateKey;

  /// present | late | left_early | unverified | absent | not_yet |
  /// not_arrived | day_off | extra
  final String status;
  final List<DayShift> shifts;
  final List<AttendancePeriod> periods;
  final int presenceMin;
  final int inShiftMin;
  final int outsideShiftMin;
  final int breakMin;
  final int unverifiedMin;
  final int lateMin;
  final int earlyLeaveMin;
  final int overtimeCandidateMin;
  final int overtimeCountedMin;
  final int approvedOvertimeMin;
  final int creditedMin;
  final bool corrected;

  /// First arrival and last leave of the day (ms), when known.
  final int? firstInAt;
  final int? lastOutAt;

  bool get open => periods.any((p) => p.open);

  static AttendanceDay fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    int n(String k) => (m[k] as num?)?.round() ?? 0;
    return AttendanceDay(
      id: d.id,
      userId: (m['userId'] as String?) ?? '',
      name: (m['name'] as String?) ?? '',
      dateKey: (m['dateKey'] as String?) ?? '',
      status: (m['status'] as String?) ?? 'present',
      shifts: [
        for (final s in (m['shifts'] as List? ?? const []))
          if (s is Map)
            DayShift(
              startText: '${s['startText'] ?? ''}',
              endText: '${s['endText'] ?? ''}',
              status: '${s['status'] ?? ''}',
              lateMin: (s['lateMin'] as num?)?.round() ?? 0,
              earlyLeaveMin: (s['earlyLeaveMin'] as num?)?.round() ?? 0,
              arrivedAt: (s['arrivedAt'] as num?)?.toInt(),
            ),
      ],
      periods: [
        for (final p in (m['periods'] as List? ?? const []))
          if (p is Map && p['start'] is num)
            AttendancePeriod(
              sessionId: '${p['sessionId'] ?? ''}',
              start: (p['start'] as num).toInt(),
              end: (p['end'] as num?)?.toInt(),
              open: p['open'] == true,
              estimated: p['estimated'] == true,
              breaks: [
                for (final b in (p['breaks'] as List? ?? const []))
                  if (b is Map && b['from'] is num)
                    ((b['from'] as num).toInt(), (b['to'] as num?)?.toInt()),
              ],
            ),
      ],
      presenceMin: n('presenceMin'),
      inShiftMin: n('inShiftMin'),
      outsideShiftMin: n('outsideShiftMin'),
      breakMin: n('breakMin'),
      unverifiedMin: n('unverifiedMin'),
      lateMin: n('lateMin'),
      earlyLeaveMin: n('earlyLeaveMin'),
      overtimeCandidateMin: n('overtimeCandidateMin'),
      overtimeCountedMin: n('overtimeCountedMin'),
      approvedOvertimeMin: n('approvedOvertimeMin'),
      creditedMin: n('creditedMin'),
      corrected: m['corrected'] == true,
      firstInAt: (m['firstInAt'] as num?)?.toInt(),
      lastOutAt: (m['lastOutAt'] as num?)?.toInt(),
    );
  }
}

(String, Color) dayStatusLabel(String s) => switch (s) {
  'present' => (L.t('Present', 'حاضر'), const Color(0xFF047857)),
  'late' => (L.t('Late', 'متأخر'), const Color(0xFFB45309)),
  'left_early' => (L.t('Left early', 'غادر مبكراً'), const Color(0xFFB45309)),
  'unverified' => (
    L.t('Not fully verified', 'غير مكتمل التحقق'),
    const Color(0xFFB91C1C),
  ),
  'absent' => (L.t('Absent', 'غايب'), const Color(0xFFB91C1C)),
  'not_arrived' => (L.t('Not arrived', 'لسا ما وصل'), const Color(0xFFB45309)),
  'not_yet' => (
    L.t('Shift not started', 'الدوام لسا ما بلّش'),
    const Color(0xFF6B7280),
  ),
  'extra' => (L.t('Outside schedule', 'خارج الجدول'), const Color(0xFF4F46E5)),
  _ => (L.t('Day off', 'عطلة'), const Color(0xFF6B7280)),
};

/// Totals over many days, plus absences: scheduled days in the past with no
/// presence at all (a day with no record is still counted when the
/// schedule says the coach should have worked it).
class PeriodTotals {
  PeriodTotals(
    this.days, {
    required WeeklySchedule schedule,
    required DateTime from,
    required DateTime to,
    DateTime? now,
  }) {
    final today = DateTime(
      (now ?? DateTime.now()).year,
      (now ?? DateTime.now()).month,
      (now ?? DateTime.now()).day,
    );
    final byKey = {for (final d in days) d.dateKey: d};
    for (
      var d = from;
      !d.isAfter(to);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      final rec = byKey[dayKey(d)];
      final scheduled = schedule.on(d.weekday).isNotEmpty;
      if (scheduled) scheduledDays++;
      if (rec != null && rec.periods.isNotEmpty) {
        presentDays++;
      } else if (scheduled && d.isBefore(today)) {
        absentDays++;
      }
    }
    for (final d in days) {
      presenceMin += d.presenceMin;
      creditedMin += d.creditedMin;
      lateMin += d.lateMin;
      earlyLeaveMin += d.earlyLeaveMin;
      breakMin += d.breakMin;
      overtimeCandidateMin += d.overtimeCandidateMin;
      overtimeCountedMin += d.overtimeCountedMin;
      if (d.lateMin > 0) lateDays++;
      if (d.status == 'unverified') unverifiedDays++;
    }
  }

  final List<AttendanceDay> days;
  int scheduledDays = 0;
  int presentDays = 0;
  int absentDays = 0;
  int lateDays = 0;
  int unverifiedDays = 0;
  int presenceMin = 0;
  int creditedMin = 0;
  int lateMin = 0;
  int earlyLeaveMin = 0;
  int breakMin = 0;
  int overtimeCandidateMin = 0;
  int overtimeCountedMin = 0;
}

class AttendanceCorrection {
  const AttendanceCorrection({
    required this.field,
    required this.before,
    required this.after,
    required this.reason,
    required this.byName,
    required this.at,
    required this.dateKey,
    required this.userId,
  });
  final String field;
  final Object? before;
  final Object? after;
  final String reason;
  final String byName;
  final DateTime? at;
  final String dateKey;
  final String userId;

  static AttendanceCorrection fromDoc(
    DocumentSnapshot<Map<String, dynamic>> d,
  ) {
    final m = d.data() ?? const <String, dynamic>{};
    return AttendanceCorrection(
      field: '${m['field'] ?? ''}',
      before: m['before'],
      after: m['after'],
      reason: '${m['reason'] ?? ''}',
      byName: '${m['byName'] ?? ''}',
      at: (m['at'] as Timestamp?)?.toDate(),
      dateKey: '${m['dateKey'] ?? ''}',
      userId: '${m['userId'] ?? ''}',
    );
  }
}

// ── Repository ──────────────────────────────────────────────────────────────

final attendanceRepositoryProvider = Provider<AttendanceRepository>(
  (ref) => AttendanceRepository(ref.watch(firestoreProvider)),
);

class AttendanceRepository {
  AttendanceRepository(this._db, {FirebaseFunctions? functions})
    : _fnOverride = functions;
  final FirebaseFirestore _db;
  final FirebaseFunctions? _fnOverride;

  FirebaseFunctions get _fn =>
      _fnOverride ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  DocumentReference<Map<String, dynamic>> _gym(String gymId) =>
      _db.collection('gyms').doc(gymId);

  Stream<AttendanceSettings> watchSettings(String gymId) =>
      _gym(gymId).snapshots().map((d) => AttendanceSettings.fromGym(d.data()));

  Future<void> setSettings(String gymId, AttendanceSettings s) => _gym(
    gymId,
  ).set({'attendanceSettings': s.toMap()}, SetOptions(merge: true));

  Stream<WeeklySchedule> watchOpeningHours(String gymId) => _gym(gymId)
      .collection('attendanceConfig')
      .doc('openingHours')
      .snapshots()
      .map((d) => WeeklySchedule.fromDoc(d.data()));

  Future<void> setOpeningHours(
    String gymId,
    WeeklySchedule s, {
    required String setBy,
  }) => _gym(gymId).collection('attendanceConfig').doc('openingHours').set({
    ...s.toMap(),
    'updatedBy': setBy,
    'updatedAt': FieldValue.serverTimestamp(),
  });

  Stream<WeeklySchedule> watchSchedule(String gymId, String coachUid) =>
      _gym(gymId)
          .collection('coachShifts')
          .doc(coachUid)
          .snapshots()
          .map((d) => WeeklySchedule.fromDoc(d.data()));

  Stream<Map<String, WeeklySchedule>> watchSchedules(String gymId) =>
      _gym(gymId)
          .collection('coachShifts')
          .snapshots()
          .map(
            (q) => {
              for (final d in q.docs) d.id: WeeklySchedule.fromDoc(d.data()),
            },
          );

  Future<void> setSchedule(
    String gymId,
    String coachUid,
    WeeklySchedule s, {
    required String setBy,
  }) => _gym(gymId).collection('coachShifts').doc(coachUid).set({
    ...s.toMap(),
    'coachUid': coachUid,
    'updatedBy': setBy,
    'updatedAt': FieldValue.serverTimestamp(),
  });

  Stream<PresenceNow?> watchMyPresence(String gymId, String uid) => _gym(gymId)
      .collection('presenceState')
      .doc(uid)
      .snapshots()
      .map((d) => d.exists ? PresenceNow.fromDoc(d) : null);

  /// Every coach's current phase (owner/admin).
  Stream<List<PresenceNow>> watchCoachesNow(String gymId) => _gym(gymId)
      .collection('presenceState')
      .where('role', isEqualTo: 'coach')
      .snapshots()
      .map((q) => [for (final d in q.docs) PresenceNow.fromDoc(d)]);

  /// Every coach's day on [dateKey] (owner/admin).
  Stream<List<AttendanceDay>> watchDay(String gymId, String dateKey) =>
      _gym(gymId)
          .collection('attendanceDays')
          .where('dateKey', isEqualTo: dateKey)
          .snapshots()
          .map((q) => [for (final d in q.docs) AttendanceDay.fromDoc(d)]);

  /// Every coach's days in a range (owner/admin).
  Stream<List<AttendanceDay>> watchRange(
    String gymId,
    String fromKey,
    String toKey,
  ) => _gym(gymId)
      .collection('attendanceDays')
      .where('dateKey', isGreaterThanOrEqualTo: fromKey)
      .where('dateKey', isLessThanOrEqualTo: toKey)
      .snapshots()
      .map((q) => [for (final d in q.docs) AttendanceDay.fromDoc(d)]);

  /// One coach's days in a range, newest first (the coach, or owner/admin).
  Stream<List<AttendanceDay>> watchUserRange(
    String gymId,
    String uid,
    String fromKey,
    String toKey,
  ) => _gym(gymId)
      .collection('attendanceDays')
      .where('userId', isEqualTo: uid)
      .where('dateKey', isGreaterThanOrEqualTo: fromKey)
      .where('dateKey', isLessThanOrEqualTo: toKey)
      .orderBy('dateKey', descending: true)
      .snapshots()
      .map((q) => [for (final d in q.docs) AttendanceDay.fromDoc(d)]);

  /// Players' check-ins on [dateKey] — the gym's existing records.
  Stream<List<Map<String, dynamic>>> watchPlayerCheckins(
    String gymId,
    String dateKey,
  ) => _gym(gymId)
      .collection('checkins')
      .where('dateKey', isEqualTo: dateKey)
      .snapshots()
      .map((q) => [for (final d in q.docs) d.data()]);

  Stream<List<AttendanceCorrection>> watchCorrections(
    String gymId,
    String uid,
  ) => _gym(gymId)
      .collection('attendanceCorrections')
      .where('userId', isEqualTo: uid)
      .snapshots()
      .map(
        (q) => [
          for (final d in q.docs) AttendanceCorrection.fromDoc(d),
        ]..sort((a, b) => (b.at ?? DateTime(0)).compareTo(a.at ?? DateTime(0))),
      );

  /// An audited correction: the original record stays, the server logs who,
  /// when, why, before and after. [field]: entryDetectedAt | exitDetectedAt
  /// | void (with [sessionId]) or approvedOvertimeMin (with [userId] and
  /// [dateKey]).
  Future<void> correct({
    required String gymId,
    required String field,
    required Object value,
    required String reason,
    String? sessionId,
    String? userId,
    String? dateKey,
  }) => _fn.httpsCallable('correctAttendance').call<dynamic>(<String, dynamic>{
    'gymId': gymId,
    'field': field,
    'value': value,
    'reason': reason,
    'sessionId': ?sessionId,
    'userId': ?userId,
    'dateKey': ?dateKey,
  });
}

// ── Providers ───────────────────────────────────────────────────────────────

typedef GymUser = ({String gymId, String uid});
typedef GymDay = ({String gymId, String dateKey});
typedef GymUserRange = ({String gymId, String uid, String from, String to});
typedef GymRange = ({String gymId, String from, String to});

final attendanceSettingsProvider = StreamProvider.autoDispose
    .family<AttendanceSettings, String>(
      (ref, gymId) =>
          ref.watch(attendanceRepositoryProvider).watchSettings(gymId),
    );

final coachScheduleProvider = StreamProvider.autoDispose
    .family<WeeklySchedule, GymUser>(
      (ref, k) =>
          ref.watch(attendanceRepositoryProvider).watchSchedule(k.gymId, k.uid),
    );

final coachSchedulesProvider = StreamProvider.autoDispose
    .family<Map<String, WeeklySchedule>, String>(
      (ref, gymId) =>
          ref.watch(attendanceRepositoryProvider).watchSchedules(gymId),
    );

final myPresenceProvider = StreamProvider.autoDispose
    .family<PresenceNow?, GymUser>(
      (ref, k) => ref
          .watch(attendanceRepositoryProvider)
          .watchMyPresence(k.gymId, k.uid),
    );

final coachesNowProvider = StreamProvider.autoDispose
    .family<List<PresenceNow>, String>(
      (ref, gymId) =>
          ref.watch(attendanceRepositoryProvider).watchCoachesNow(gymId),
    );

final attendanceDayProvider = StreamProvider.autoDispose
    .family<List<AttendanceDay>, GymDay>(
      (ref, k) =>
          ref.watch(attendanceRepositoryProvider).watchDay(k.gymId, k.dateKey),
    );

final attendanceRangeProvider = StreamProvider.autoDispose
    .family<List<AttendanceDay>, GymRange>(
      (ref, k) => ref
          .watch(attendanceRepositoryProvider)
          .watchRange(k.gymId, k.from, k.to),
    );

final userAttendanceRangeProvider = StreamProvider.autoDispose
    .family<List<AttendanceDay>, GymUserRange>(
      (ref, k) => ref
          .watch(attendanceRepositoryProvider)
          .watchUserRange(k.gymId, k.uid, k.from, k.to),
    );

final playerCheckinsProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, GymDay>(
      (ref, k) => ref
          .watch(attendanceRepositoryProvider)
          .watchPlayerCheckins(k.gymId, k.dateKey),
    );

final attendanceCorrectionsProvider = StreamProvider.autoDispose
    .family<List<AttendanceCorrection>, GymUser>(
      (ref, k) => ref
          .watch(attendanceRepositoryProvider)
          .watchCorrections(k.gymId, k.uid),
    );

final clubOpeningHoursProvider = StreamProvider.autoDispose
    .family<WeeklySchedule, String>(
      (ref, gymId) =>
          ref.watch(attendanceRepositoryProvider).watchOpeningHours(gymId),
    );
