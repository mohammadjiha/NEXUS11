import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../nutrition/services/alarm_service.dart';

/// A one-off reminder per workout in "Left this week": the day and time the
/// player intends to do it, and a local notification (with sound) at that
/// moment — delivered by the OS, so it rings with the app closed.
///
/// Kept on the device, keyed by routine id. It is the player's own plan for
/// their own week; nothing else reads it, so it does not need Firestore.
class WorkoutSlotRemindersNotifier extends Notifier<Map<String, DateTime>> {
  static const _key = 'workout_slot_reminders_v1';

  @override
  Map<String, DateTime> build() {
    _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return;
      final decoded = (jsonDecode(raw) as Map).map(
        (k, v) => MapEntry(k as String, DateTime.parse(v as String)),
      );
      // A reminder is kept until the END of its day, not its minute: a
      // missed one stays visible ("missed") for the rest of that day, and
      // only the next day does the row go back to "set a time".
      final today = _dateOnly(DateTime.now());
      decoded.removeWhere((_, at) => _dateOnly(at).isBefore(today));
      state = decoded;
      await _save();
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.workout_slot_reminders_provider');
      // A corrupt entry must not break the workout tab.
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(state.map((k, v) => MapEntry(k, v.toIso8601String()))),
    );
  }

  /// A stable notification id per routine, in its own range so it can never
  /// collide with the meal, weekday-workout or coach-session alarms.
  static int alarmIdFor(String routineId) {
    var h = 0;
    for (final c in routineId.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return 7100000 + h % 90000;
  }

  /// Schedules (or moves) the reminder for [routineId] to [at].
  Future<void> set(
    String routineId,
    DateTime at, {
    required String title,
    required String body,
  }) async {
    final id = alarmIdFor(routineId);
    // Cancel first, so moving a reminder never leaves the old one armed.
    await AlarmService().cancelAlarm(id);
    await AlarmService().scheduleOneTimeAlarm(
      id: id,
      title: title,
      body: body,
      dateTime: at,
    );
    state = {...state, routineId: at};
    await _save();
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// The routine that already has a reminder on [day], other than [except].
  String? routineOnDay(DateTime day, {String? except}) {
    for (final e in state.entries) {
      if (e.key != except && _sameDay(e.value, day)) return e.key;
    }
    return null;
  }

  /// Which reminders are no longer worth ringing, given the week as it is.
  ///
  ///  * a workout that has left "Left this week" (it was done) — its
  ///    reminder is for a session that already happened;
  ///  * any reminder on a day that already has a session logged — the app
  ///    allows one workout a day, so nothing else can be trained that day.
  Set<String> staleIds({
    required Set<String> remainingIds,
    required List<DateTime> trainedDays,
  }) {
    return {
      for (final e in state.entries)
        if (!remainingIds.contains(e.key) ||
            trainedDays.any((d) => _sameDay(d, e.value)))
          e.key,
    };
  }

  /// Cancels and forgets every reminder in [ids].
  Future<void> clearAll(Set<String> ids) async {
    if (ids.isEmpty) return;
    for (final id in ids) {
      await AlarmService().cancelAlarm(alarmIdFor(id));
    }
    state = {...state}..removeWhere((k, _) => ids.contains(k));
    await _save();
  }

  /// Removes the reminder for [routineId], if any.
  Future<void> clear(String routineId) async {
    await AlarmService().cancelAlarm(alarmIdFor(routineId));
    if (!state.containsKey(routineId)) return;
    state = {...state}..remove(routineId);
    await _save();
  }
}

final workoutSlotRemindersProvider =
    NotifierProvider<WorkoutSlotRemindersNotifier, Map<String, DateTime>>(
      WorkoutSlotRemindersNotifier.new,
    );
