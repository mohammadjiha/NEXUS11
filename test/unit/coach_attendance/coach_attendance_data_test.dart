import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/coach_attendance/coach_attendance_data.dart';

CoachAttendanceRecord _rec({
  DateTime? inAt,
  DateTime? outAt,
  String? start,
  String? end,
}) => CoachAttendanceRecord(
  id: 'c_2026-11-12',
  coachUid: 'c',
  coachName: 'Sami',
  dateKey: '2026-11-12',
  checkInAt: inAt,
  checkOutAt: outAt,
  shiftStart: start,
  shiftEnd: end,
);

void main() {
  group('CoachShift', () {
    test('reads and writes HH:mm and days', () {
      final s = CoachShift.fromMap({
        'start': '09:00',
        'end': '17:30',
        'days': [6, 7, 9],
      })!;
      expect(s.start, const TimeOfDay(hour: 9, minute: 0));
      expect(s.end, const TimeOfDay(hour: 17, minute: 30));
      expect(s.days, [6, 7]);
      expect(s.toMap(), {
        'start': '09:00',
        'end': '17:30',
        'days': [6, 7],
      });
      expect(CoachShift.fromMap({'start': '25:00', 'end': '17:00'}), isNull);
      expect(CoachShift.fromMap(null), isNull);
    });

    test('empty days means every day', () {
      final s = CoachShift.fromMap({'start': '09:00', 'end': '17:00'})!;
      expect(s.worksOn(DateTime(2026, 11, 13)), isTrue);
      final sat = CoachShift.fromMap({
        'start': '09:00',
        'end': '17:00',
        'days': [6],
      })!;
      expect(sat.worksOn(DateTime(2026, 11, 14)), isTrue); // Saturday
      expect(sat.worksOn(DateTime(2026, 11, 13)), isFalse); // Friday
    });

    test('a shift ending before it starts runs past midnight', () {
      final s = CoachShift.fromMap({'start': '18:00', 'end': '02:00'})!;
      final (start, end) = s.on(DateTime(2026, 11, 12));
      expect(start, DateTime(2026, 11, 12, 18));
      expect(end, DateTime(2026, 11, 13, 2));
    });
  });

  group('CoachAttendanceRecord', () {
    test('late only past the grace minutes', () {
      expect(
        _rec(
          inAt: DateTime(2026, 11, 12, 9, 10),
          start: '09:00',
          end: '17:00',
        ).lateMinutes(),
        0,
      );
      expect(
        _rec(
          inAt: DateTime(2026, 11, 12, 9, 25),
          start: '09:00',
          end: '17:00',
        ).lateMinutes(),
        25,
      );
      expect(_rec(inAt: DateTime(2026, 11, 12, 9, 25)).lateMinutes(), 0);
    });

    test('early leave and time worked', () {
      final r = _rec(
        inAt: DateTime(2026, 11, 12, 9),
        outAt: DateTime(2026, 11, 12, 16, 20),
        start: '09:00',
        end: '17:00',
      );
      expect(r.earlyLeaveMinutes(), 40);
      expect(r.worked(), const Duration(hours: 7, minutes: 20));
      expect(r.checkedOut, isTrue);
    });
  });

  test('day keys are zero-padded', () {
    expect(coachAttendanceDayKey(DateTime(2026, 3, 5)), '2026-03-05');
  });
}
