import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/shared_preferences_provider.dart';
import '../../nutrition/services/alarm_service.dart';

const _kReminderHourKey = 'daily_reminder_hour';
const _kReminderMinuteKey = 'daily_reminder_minute';

/// Stable alarm id for the player's general daily reminder (set from Profile
/// Settings). Distinct from meal ids, split-setup workout ids (9001-9007),
/// and the coach-session one-off alarm (9101).
const int kDailyReminderAlarmId = 9201;

/// A single, device-local daily reminder time the player can set from Profile
/// Settings — separate from meal/workout-specific reminders. Persisted in
/// SharedPreferences (per-device, doesn't need to sync across devices).
class DailyReminderNotifier extends Notifier<TimeOfDay?> {
  @override
  TimeOfDay? build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final hour = prefs.getInt(_kReminderHourKey);
    final minute = prefs.getInt(_kReminderMinuteKey);
    if (hour == null || minute == null) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  /// Sets (or clears, when [time] is null) the daily reminder and
  /// (re)schedules the ringing alarm + notification accordingly.
  Future<void> setReminder(
    TimeOfDay? time, {
    String title = "Don't lose momentum!",
    String body = 'Time to check in — log a workout, a meal, or just show up.',
  }) async {
    final prefs = ref.read(sharedPreferencesProvider);

    if (time == null) {
      await prefs.remove(_kReminderHourKey);
      await prefs.remove(_kReminderMinuteKey);
      await AlarmService().cancelAlarm(kDailyReminderAlarmId);
      state = null;
      return;
    }

    await prefs.setInt(_kReminderHourKey, time.hour);
    await prefs.setInt(_kReminderMinuteKey, time.minute);
    await AlarmService().scheduleDailyAlarm(
      id: kDailyReminderAlarmId,
      title: title,
      body: body,
      time: time,
    );
    state = time;
  }
}

final dailyReminderProvider =
    NotifierProvider<DailyReminderNotifier, TimeOfDay?>(
  DailyReminderNotifier.new,
);
