import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/attendance/presence_tracker.dart';
import 'package:nexus/src/features/coach_attendance/coach_attendance_data.dart';

AttendanceDay _day(
  String key, {
  bool present = true,
  int presence = 0,
  int credited = 0,
  int late = 0,
  String status = 'present',
}) => AttendanceDay(
  id: 'c_$key',
  userId: 'c',
  name: 'Sami',
  dateKey: key,
  status: status,
  shifts: const [],
  periods: present
      ? const [
          AttendancePeriod(
            sessionId: 's',
            start: 0,
            end: 1,
            open: false,
            estimated: false,
            breaks: [],
          ),
        ]
      : const [],
  presenceMin: presence,
  inShiftMin: 0,
  outsideShiftMin: 0,
  breakMin: 0,
  unverifiedMin: 0,
  lateMin: late,
  earlyLeaveMin: 0,
  overtimeCandidateMin: 0,
  overtimeCountedMin: 0,
  approvedOvertimeMin: 0,
  creditedMin: credited,
  corrected: false,
);

void main() {
  test(
    'schedule detects overlap over the weekly boundary but permits touching shifts',
    () {
      ShiftPeriod p(int a, int b) => ShiftPeriod(
        TimeOfDay(hour: a, minute: 0),
        TimeOfDay(hour: b, minute: 0),
      );
      expect(
        WeeklySchedule({
          7: [p(22, 2)],
          1: [p(1, 4)],
        }).hasOverlap,
        true,
      );
      expect(
        WeeklySchedule({
          7: [p(22, 2)],
          1: [p(2, 4)],
        }).hasOverlap,
        false,
      );
      expect(
        WeeklySchedule({
          1: [p(8, 12), p(11, 13)],
        }).hasOverlap,
        true,
      );
    },
  );
  group('WeeklySchedule', () {
    test('reads the weekly schedule with several periods a day', () {
      final s = WeeklySchedule.fromDoc({
        'schedule': {
          '1': [
            {'start': '08:00', 'end': '12:00'},
            {'start': '16:00', 'end': '20:00'},
          ],
          '5': <Object>[],
          '9': [
            {'start': '08:00', 'end': '12:00'},
          ],
        },
      });
      expect(s.on(DateTime.monday), hasLength(2));
      expect(s.on(DateTime.friday), isEmpty);
      expect(s.on(DateTime.tuesday), isEmpty);
      expect(s.minutesOn(DateTime.monday), 8 * 60);
      expect(s.isEmpty, isFalse);
    });

    test('reads the older single shift with its days', () {
      final s = WeeklySchedule.fromDoc({
        'start': '09:00',
        'end': '17:00',
        'days': [6, 7],
      });
      expect(s.on(DateTime.saturday).single.start.hour, 9);
      expect(s.on(DateTime.monday), isEmpty);
    });

    test('an overnight period counts the hours past midnight', () {
      final s = WeeklySchedule.fromDoc({
        'schedule': {
          '3': [
            {'start': '22:00', 'end': '02:00'},
          ],
        },
      });
      expect(s.on(DateTime.wednesday).single.overnight, isTrue);
      expect(s.minutesOn(DateTime.wednesday), 4 * 60);
    });

    test('round-trips through toMap', () {
      const s = WeeklySchedule({
        2: [
          ShiftPeriod(
            TimeOfDay(hour: 7, minute: 30),
            TimeOfDay(hour: 15, minute: 0),
          ),
        ],
      });
      final back = WeeklySchedule.fromDoc(s.toMap());
      expect(back.on(2).single.toMap(), {'start': '07:30', 'end': '15:00'});
    });

    test('a missing or broken doc is an empty schedule', () {
      expect(WeeklySchedule.fromDoc(null).isEmpty, isTrue);
      expect(WeeklySchedule.fromDoc({'start': 'x'}).isEmpty, isTrue);
    });
  });

  group('AttendanceSettings', () {
    test('defaults match the server', () {
      final s = AttendanceSettings.fromGym(null);
      expect(s.coachEntryConfirmMin, 10);
      expect(s.coachExitGraceMin, 60);
      expect(s.playerConfirmMin, 30);
      expect(s.breakPaid, isFalse);
      expect(s.overtimeCountAll, isFalse);
    });

    test('reads and writes the club values', () {
      final s = AttendanceSettings.fromGym({
        'attendanceSettings': {
          'coachEntryConfirmMin': 5,
          'coachExitGraceMin': 45,
          'breakPolicy': 'paid',
          'overtimePolicy': 'count_all',
        },
      });
      expect(s.coachEntryConfirmMin, 5);
      expect(s.coachExitGraceMin, 45);
      expect(s.breakPaid, isTrue);
      expect(s.toMap()['overtimePolicy'], 'count_all');
      expect(s.toMap()['breakPolicy'], 'paid');
    });
  });

  group('PeriodTotals', () {
    // 2026-11-07 is a Saturday.
    final schedule = WeeklySchedule.fromDoc({
      'schedule': {
        '6': [
          {'start': '09:00', 'end': '17:00'},
        ],
        '7': [
          {'start': '09:00', 'end': '17:00'},
        ],
        '1': [
          {'start': '09:00', 'end': '17:00'},
        ],
      },
    });

    test('counts presence, lateness and absences from the hours', () {
      final t = PeriodTotals(
        [
          _day('2026-11-07', presence: 480, credited: 470, late: 12),
          _day('2026-11-09', presence: 60, credited: 60),
        ],
        schedule: schedule,
        from: DateTime(2026, 11, 7),
        to: DateTime(2026, 11, 13),
        now: DateTime(2026, 11, 12),
      );
      expect(t.scheduledDays, 3);
      expect(t.presentDays, 2);
      expect(t.absentDays, 1); // Sunday the 8th
      expect(t.lateDays, 1);
      expect(t.presenceMin, 540);
      expect(t.creditedMin, 530);
    });

    test('a day not over yet is not an absence', () {
      final t = PeriodTotals(
        const [],
        schedule: schedule,
        from: DateTime(2026, 11, 7),
        to: DateTime(2026, 11, 7),
        now: DateTime(2026, 11, 7, 10),
      );
      expect(t.absentDays, 0);
    });
  });

  group('shiftNear', () {
    final doc = {
      'schedule': {
        '4': [
          {'start': '09:00', 'end': '17:00'},
        ],
        '5': [
          {'start': '22:00', 'end': '02:00'},
        ],
      },
    };

    test('an hour before the shift starts', () {
      // 2026-11-12 is a Thursday.
      expect(shiftNear(doc, DateTime(2026, 11, 12, 8, 10)), isTrue);
      expect(shiftNear(doc, DateTime(2026, 11, 12, 7, 30)), isFalse);
    });

    test('during and just after the shift', () {
      expect(shiftNear(doc, DateTime(2026, 11, 12, 12)), isTrue);
      expect(shiftNear(doc, DateTime(2026, 11, 12, 17, 45)), isTrue);
      expect(shiftNear(doc, DateTime(2026, 11, 12, 19)), isFalse);
    });

    test("yesterday's overnight shift running past midnight", () {
      // Saturday 01:00 is inside Friday's 22:00–02:00.
      expect(shiftNear(doc, DateTime(2026, 11, 14, 1)), isTrue);
      expect(shiftNear(doc, DateTime(2026, 11, 14, 4)), isFalse);
    });

    test('no hours set', () {
      expect(shiftNear(null, DateTime(2026, 11, 12, 12)), isFalse);
    });
  });

  test('formatMinutes', () {
    expect(formatMinutes(45), anyOf('45 min', '45 د'));
    expect(formatMinutes(120), anyOf('2h', '2س'));
  });
}
