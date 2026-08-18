import 'package:flutter/material.dart';

/// Default reminder times, and the single on/off switch that governs every
/// automatically-scheduled reminder in the app.
///
/// WHY THIS EXISTS
/// ---------------
/// Meal and workout reminders used to be scheduled *only* as a side effect of
/// the player manually touching a setting — picking a time in the meal-plan
/// screen, tapping the bell beside an AI-plan meal, or entering a reminder hour
/// in split setup. A player who accepted a plan and never opened those controls
/// got the plan's suggested times shown on screen but never received a single
/// notification, because nothing had called AlarmService for them.
///
/// The rule now is: **if a plan has a time, that time gets a reminder.** These
/// defaults only fill the gap for plans that ship no time at all (the bundled
/// 90-plan diet library is the main one — its meals carry names but no clock).
class ReminderDefaults {
  ReminderDefaults._();

  /// SharedPreferences key for the master switch shown in Profile Settings.
  static const String kEnabledKey = 'auto_reminders_enabled';

  /// Reminders are ON unless the player turns them off. This is the whole point
  /// of the change — the previous behaviour was effectively "off by default,
  /// with no visible way to discover it".
  static const bool kEnabledDefault = true;

  /// Fallback clock time for a meal that carries no time of its own.
  ///
  /// Matched by name first, because the bundled plans use a stable vocabulary
  /// ('Breakfast', 'Meal 2' … 'Pre-bed Snack') and a name-based match keeps a
  /// given meal at the same hour no matter how many meals the plan has.
  /// [index] is the ordering fallback for plans that invent their own names.
  static TimeOfDay mealTime(String mealName, {int index = 0}) {
    final key = mealName.trim().toLowerCase();

    // Explicitly-named meals.
    if (key.contains('breakfast')) return const TimeOfDay(hour: 8, minute: 0);
    if (key.contains('pre-bed') || key.contains('pre bed')) {
      return const TimeOfDay(hour: 22, minute: 0);
    }
    if (key.contains('dinner')) return const TimeOfDay(hour: 20, minute: 0);
    if (key.contains('lunch')) return const TimeOfDay(hour: 14, minute: 0);

    // Numbered meals ('Meal 2', 'Meal 3', …) and anything unrecognised fall
    // back to an even spread through the eating window.
    final match = RegExp(r'(\d+)').firstMatch(key);
    final position = match != null
        ? int.parse(match.group(1)!) - 1
        : index;

    const spread = <TimeOfDay>[
      TimeOfDay(hour: 8, minute: 0),
      TimeOfDay(hour: 11, minute: 0),
      TimeOfDay(hour: 14, minute: 0),
      TimeOfDay(hour: 17, minute: 0),
      TimeOfDay(hour: 19, minute: 0),
      TimeOfDay(hour: 21, minute: 0),
    ];
    return spread[position.clamp(0, spread.length - 1)];
  }

  /// Fallback training-session time when the player picked training days but
  /// never chose an hour. Early evening is when most gym sessions happen.
  static const TimeOfDay workoutTime = TimeOfDay(hour: 18, minute: 0);

  /// Parses the free-text time strings that AI- and coach-authored plans use
  /// ('8:00 AM', '13:30', '7:45 pm'). Returns null when there's nothing
  /// clock-like in [raw], so callers know to fall back to [mealTime].
  static TimeOfDay? parseTime(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;

    final text = raw.toUpperCase();
    final match = RegExp(r'(\d{1,2})\s*:\s*(\d{2})').firstMatch(text);
    if (match == null) return null;

    var hour = int.tryParse(match.group(1)!) ?? 0;
    final minute = int.tryParse(match.group(2)!) ?? 0;
    if (minute > 59) return null;

    final isPm = text.contains('PM');
    final isAm = text.contains('AM');
    if (isPm && hour != 12) hour += 12;
    if (isAm && hour == 12) hour = 0;
    if (hour > 23) return null;

    return TimeOfDay(hour: hour, minute: minute);
  }
}
