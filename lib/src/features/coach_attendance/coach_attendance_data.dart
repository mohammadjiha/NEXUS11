import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/app_localizations.dart';
import '../spotter/spotter_service.dart';
import '../user/data/user_repository.dart' show firestoreProvider;

/// Coach attendance — «دوام المدرّب».
///
/// The owner sets each coach's shift (gyms/{gymId}/coachShifts/{coachUid}):
/// from what time to what time, and on which days. The coach checks in and
/// out from their home screen; check-in only works inside the gym's circle
/// (the same location and radius the owner set for Spotter, gyms/{gymId}.
/// spotGeo). Both times are SERVER times, so the phone's clock cannot fake
/// them. One record per coach per day:
///   gyms/{gymId}/coachAttendance/{coachUid}_{yyyy-MM-dd}
/// The owner/admin sees every record live, and gets a notification on each
/// check-in and check-out (functions/coach_attendance.js).

/// Minutes after the shift starts before a check-in counts as late.
const kLateGraceMinutes = 10;

String coachAttendanceDayKey(DateTime d) =>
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
  final am = t.period == DayPeriod.am;
  return '$h12:$mm ${am ? L.t('AM', 'ص') : L.t('PM', 'م')}';
}

String formatDateTimeClock(DateTime d) =>
    formatClock(TimeOfDay.fromDateTime(d));

/// A coach's working hours, set by the owner.
class CoachShift {
  const CoachShift({required this.start, required this.end, this.days = const []});

  final TimeOfDay start;
  final TimeOfDay end;

  /// Working days as DateTime.weekday (1 = Monday … 7 = Sunday).
  /// Empty means every day.
  final List<int> days;

  static CoachShift? fromMap(Map<String, dynamic>? m) {
    if (m == null) return null;
    final s = parseHhmm(m['start']);
    final e = parseHhmm(m['end']);
    if (s == null || e == null) return null;
    final days = <int>[
      for (final d in (m['days'] as List? ?? const []))
        if (d is num && d >= 1 && d <= 7) d.toInt(),
    ];
    return CoachShift(start: s, end: e, days: days);
  }

  Map<String, dynamic> toMap() => {
        'start': _hhmm(start),
        'end': _hhmm(end),
        'days': days,
      };

  String get startText => _hhmm(start);
  String get endText => _hhmm(end);

  bool worksOn(DateTime d) => days.isEmpty || days.contains(d.weekday);

  /// "9:00 ص – 5:00 م"
  String get label => '${formatClock(start)} – ${formatClock(end)}';

  /// The shift's start and end on [day]. An end before the start means the
  /// shift runs past midnight.
  (DateTime, DateTime) on(DateTime day) {
    final s = DateTime(day.year, day.month, day.day, start.hour, start.minute);
    var e = DateTime(day.year, day.month, day.day, end.hour, end.minute);
    if (!e.isAfter(s)) e = e.add(const Duration(days: 1));
    return (s, e);
  }
}

/// One coach's attendance on one day.
class CoachAttendanceRecord {
  const CoachAttendanceRecord({
    required this.id,
    required this.coachUid,
    required this.coachName,
    required this.dateKey,
    this.checkInAt,
    this.checkOutAt,
    this.checkInDistance,
    this.checkOutDistance,
    this.checkOutInside,
    this.shiftStart,
    this.shiftEnd,
  });

  final String id;
  final String coachUid;
  final String coachName;
  final String dateKey;
  final DateTime? checkInAt;
  final DateTime? checkOutAt;
  final int? checkInDistance;
  final int? checkOutDistance;
  final bool? checkOutInside;

  /// The shift as it was when the coach checked in ("HH:mm").
  final String? shiftStart;
  final String? shiftEnd;

  bool get checkedOut => checkOutAt != null;

  CoachShift? get shift => CoachShift.fromMap({'start': shiftStart, 'end': shiftEnd});

  static CoachAttendanceRecord fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    DateTime? ts(Object? v) => v is Timestamp ? v.toDate() : null;
    return CoachAttendanceRecord(
      id: d.id,
      coachUid: (m['coachUid'] as String?) ?? '',
      coachName: (m['coachName'] as String?) ?? '',
      dateKey: (m['dateKey'] as String?) ?? '',
      checkInAt: ts(m['checkInAt']),
      checkOutAt: ts(m['checkOutAt']),
      checkInDistance: (m['checkInDistance'] as num?)?.toInt(),
      checkOutDistance: (m['checkOutDistance'] as num?)?.toInt(),
      checkOutInside: m['checkOutInside'] as bool?,
      shiftStart: m['shiftStart'] as String?,
      shiftEnd: m['shiftEnd'] as String?,
    );
  }

  /// Minutes late against the shift (0 when on time or no shift).
  int lateMinutes() {
    final s = shift;
    final inAt = checkInAt;
    if (s == null || inAt == null) return 0;
    final day = DateTime.tryParse(dateKey) ?? inAt;
    final (start, _) = s.on(day);
    final late = inAt.difference(start).inMinutes;
    return late > kLateGraceMinutes ? late : 0;
  }

  /// Minutes left before the shift's end (0 when stayed to the end).
  int earlyLeaveMinutes() {
    final s = shift;
    final outAt = checkOutAt;
    if (s == null || outAt == null) return 0;
    final day = DateTime.tryParse(dateKey) ?? outAt;
    final (_, end) = s.on(day);
    final early = end.difference(outAt).inMinutes;
    return early > 0 ? early : 0;
  }

  /// Time inside, from check-in to check-out (or to now while still in).
  Duration worked([DateTime? now]) {
    final a = checkInAt;
    if (a == null) return Duration.zero;
    final b = checkOutAt ?? now ?? DateTime.now();
    final d = b.difference(a);
    return d.isNegative ? Duration.zero : d;
  }
}

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  if (h == 0) return L.t('$m min', '$m د');
  return L.t('${h}h ${m}m', '$hس $mد');
}

final coachAttendanceRepositoryProvider = Provider<CoachAttendanceRepository>(
  (ref) => CoachAttendanceRepository(ref.watch(firestoreProvider)),
);

class CoachAttendanceRepository {
  CoachAttendanceRepository(this._db);
  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _gym(String gymId) =>
      _db.collection('gyms').doc(gymId);

  CollectionReference<Map<String, dynamic>> _records(String gymId) =>
      _gym(gymId).collection('coachAttendance');

  DocumentReference<Map<String, dynamic>> _shift(String gymId, String coachUid) =>
      _gym(gymId).collection('coachShifts').doc(coachUid);

  static String recordId(String coachUid, String dateKey) => '${coachUid}_$dateKey';

  // ── Shifts ────────────────────────────────────────────────────────────────

  Stream<CoachShift?> watchShift(String gymId, String coachUid) =>
      _shift(gymId, coachUid).snapshots().map((d) => CoachShift.fromMap(d.data()));

  /// Every coach's shift in the gym, by coach uid (owner only).
  Stream<Map<String, CoachShift>> watchShifts(String gymId) =>
      _gym(gymId).collection('coachShifts').snapshots().map((q) => {
            for (final d in q.docs) d.id: ?CoachShift.fromMap(d.data()),
          });

  Future<void> setShift(String gymId, String coachUid, CoachShift shift,
          {required String setBy}) =>
      _shift(gymId, coachUid).set({
        ...shift.toMap(),
        'coachUid': coachUid,
        'updatedBy': setBy,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> clearShift(String gymId, String coachUid) =>
      _shift(gymId, coachUid).delete();

  // ── Records ───────────────────────────────────────────────────────────────

  Stream<CoachAttendanceRecord?> watchRecord(
          String gymId, String coachUid, String dateKey) =>
      _records(gymId)
          .doc(recordId(coachUid, dateKey))
          .snapshots()
          .map((d) => d.exists ? CoachAttendanceRecord.fromDoc(d) : null);

  /// Every coach's record on [dateKey] (owner only).
  Stream<List<CoachAttendanceRecord>> watchDay(String gymId, String dateKey) =>
      _records(gymId)
          .where('dateKey', isEqualTo: dateKey)
          .snapshots()
          .map((q) => [for (final d in q.docs) CoachAttendanceRecord.fromDoc(d)]);

  /// One coach's records from [fromKey] to [toKey] inclusive, newest first
  /// (owner only).
  Stream<List<CoachAttendanceRecord>> watchCoachRange(
          String gymId, String coachUid, String fromKey, String toKey) =>
      _records(gymId)
          .where(FieldPath.documentId,
              isGreaterThanOrEqualTo: recordId(coachUid, fromKey))
          .where(FieldPath.documentId,
              isLessThanOrEqualTo: recordId(coachUid, toKey))
          .snapshots()
          .map((q) => [for (final d in q.docs) CoachAttendanceRecord.fromDoc(d)]
            ..sort((a, b) => b.dateKey.compareTo(a.dateKey)));

  Future<void> checkIn({
    required String gymId,
    required String coachUid,
    required String coachName,
    required String dateKey,
    required int distance,
    CoachShift? shift,
  }) =>
      _records(gymId).doc(recordId(coachUid, dateKey)).set({
        'coachUid': coachUid,
        'coachName': coachName,
        'dateKey': dateKey,
        'checkInAt': FieldValue.serverTimestamp(),
        'checkInDistance': distance,
        'shiftStart': shift?.startText,
        'shiftEnd': shift?.endText,
        // Lets the server word the owner's notification in local time.
        'tzOffset': DateTime.now().timeZoneOffset.inMinutes,
      });

  Future<void> checkOut({
    required String gymId,
    required String coachUid,
    required String dateKey,
    required int? distance,
    required bool inside,
  }) =>
      _records(gymId).doc(recordId(coachUid, dateKey)).update({
        'checkOutAt': FieldValue.serverTimestamp(),
        'checkOutDistance': distance,
        'checkOutInside': inside,
      });
}

// ── Providers ───────────────────────────────────────────────────────────────

typedef GymCoach = ({String gymId, String coachUid});
typedef GymDay = ({String gymId, String dateKey});

final coachShiftProvider = StreamProvider.autoDispose.family<CoachShift?, GymCoach>(
  (ref, k) => ref.watch(coachAttendanceRepositoryProvider).watchShift(k.gymId, k.coachUid),
);

final coachShiftsProvider = StreamProvider.autoDispose.family<Map<String, CoachShift>, String>(
  (ref, gymId) => ref.watch(coachAttendanceRepositoryProvider).watchShifts(gymId),
);

/// The coach's own record for today.
final myCoachAttendanceTodayProvider =
    StreamProvider.autoDispose.family<CoachAttendanceRecord?, GymCoach>(
  (ref, k) => ref
      .watch(coachAttendanceRepositoryProvider)
      .watchRecord(k.gymId, k.coachUid, coachAttendanceDayKey(DateTime.now())),
);

final coachAttendanceDayProvider =
    StreamProvider.autoDispose.family<List<CoachAttendanceRecord>, GymDay>(
  (ref, k) => ref.watch(coachAttendanceRepositoryProvider).watchDay(k.gymId, k.dateKey),
);

// ── Check in / out ──────────────────────────────────────────────────────────

/// What a check-in or check-out came to, in the coach's language.
class CoachAttendanceResult {
  const CoachAttendanceResult(this.ok, this.message);
  final bool ok;
  final String message;
}

class CoachAttendanceService {
  CoachAttendanceService(this._repo);
  final CoachAttendanceRepository _repo;

  /// Checks in only when the phone is inside the gym's circle.
  Future<CoachAttendanceResult> checkIn({
    required String gymId,
    required String coachUid,
    required String coachName,
    CoachShift? shift,
  }) async {
    final c = await SpotterService.checkInsideGym(gymId);
    if (!c.inside) {
      if (c.result == LocResult.outside && c.distance != null) {
        final m = c.distance!.round();
        return CoachAttendanceResult(
          false,
          L.t('You are about $m m from the gym — check in when you get there.',
              'إنت بعيد عن النادي تقريباً $m متر — سجّل حضورك لما توصل.'),
        );
      }
      return CoachAttendanceResult(false, c.message);
    }
    final now = DateTime.now();
    await _repo.checkIn(
      gymId: gymId,
      coachUid: coachUid,
      coachName: coachName,
      dateKey: coachAttendanceDayKey(now),
      distance: (c.distance ?? 0).round(),
      shift: shift != null && shift.worksOn(now) ? shift : null,
    );
    return CoachAttendanceResult(
      true,
      L.t('Checked in at ${formatDateTimeClock(now)} ✅',
          'تم تسجيل حضورك الساعة ${formatDateTimeClock(now)} ✅'),
    );
  }

  /// Checks out wherever the coach is; leaving from outside the gym is
  /// recorded as such so the owner can see it.
  Future<CoachAttendanceResult> checkOut({
    required String gymId,
    required String coachUid,
    required String dateKey,
  }) async {
    final c = await SpotterService.checkInsideGym(gymId);
    final located = c.result == LocResult.inside || c.result == LocResult.outside;
    await _repo.checkOut(
      gymId: gymId,
      coachUid: coachUid,
      dateKey: dateKey,
      distance: located ? c.distance?.round() : null,
      inside: c.inside,
    );
    final now = DateTime.now();
    return CoachAttendanceResult(
      true,
      L.t('Checked out at ${formatDateTimeClock(now)} 👋',
          'تم تسجيل انصرافك الساعة ${formatDateTimeClock(now)} 👋'),
    );
  }
}

final coachAttendanceServiceProvider = Provider<CoachAttendanceService>(
  (ref) => CoachAttendanceService(ref.watch(coachAttendanceRepositoryProvider)),
);
