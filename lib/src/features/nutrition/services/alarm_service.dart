import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/services/reminder_defaults.dart';

class AlarmService {
  static final AlarmService _instance = AlarmService._internal();
  factory AlarmService() => _instance;
  AlarmService._internal();

  final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();

  /// Whether reminders the app schedules *on the player's behalf* are allowed.
  ///
  /// Only gates automatic scheduling (`isAutomatic: true`). A reminder the
  /// player set deliberately — picking a meal time, tapping a bell, entering a
  /// workout hour — always schedules, because silently dropping an alarm
  /// someone just asked for would be worse than any amount of notification
  /// noise.
  Future<bool> get autoRemindersEnabled async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(ReminderDefaults.kEnabledKey) ??
        ReminderDefaults.kEnabledDefault;
  }

  /// SharedPreferences key holding the ids of every alarm this service
  /// scheduled automatically, so switching the feature off can cancel exactly
  /// those and leave the player's own reminders running.
  static const String _kAutoIdsKey = 'auto_reminder_ids';

  /// Remembers that [id] belongs to an automatic reminder.
  Future<void> _rememberAutoId(int id) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_kAutoIdsKey)?.toSet() ?? <String>{};
    if (ids.add('$id')) {
      await prefs.setStringList(_kAutoIdsKey, ids.toList());
    }
  }

  /// Flips the master switch.
  ///
  /// Turning it off cancels the automatic reminders immediately — waiting for
  /// the next reschedule would mean the player keeps being pinged by a feature
  /// they just switched off. It deliberately does NOT call cancelAll(): that
  /// would also wipe the daily reminder and the meal times the player set by
  /// hand, which this switch has no business touching.
  Future<void> setAutoRemindersEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(ReminderDefaults.kEnabledKey, enabled);
    if (enabled) return;

    for (final raw in prefs.getStringList(_kAutoIdsKey) ?? const <String>[]) {
      final id = int.tryParse(raw);
      if (id != null) await cancelAlarm(id);
    }
    await prefs.remove(_kAutoIdsKey);
  }

  Future<void> init() async {
    tz.initializeTimeZones();

    // BUG FIX: without this, `tz.local` silently stays on UTC, so every
    // alarm scheduled from a TimeOfDay (device-local wall clock) actually
    // fires at that hour/minute in UTC — off by the device's real UTC
    // offset (e.g. 3 hours early/late in Jordan). That's the root cause of
    // meal/supplement alarms appearing to "not ring" at the time the user
    // picked.
    try {
      final String currentTimeZone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(currentTimeZone));
    } catch (e) {
      debugPrint('AlarmService: failed to resolve device timezone, alarms '
          'will fall back to UTC ($e)');
    }

    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@drawable/ic_stat_nexus');
    
    // For iOS
    const DarwinInitializationSettings initializationSettingsIOS = DarwinInitializationSettings(
      
    );

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );

    await _notificationsPlugin.initialize(settings: initializationSettings);
  }

  Future<void> requestPermissions() async {
    await _notificationsPlugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  Future<void> scheduleMealAlarm({
    required int id,
    required String title,
    required String body,
    required TimeOfDay time,
    bool isAutomatic = false,
  }) async {
    if (isAutomatic) {
      if (!await autoRemindersEnabled) return;
      await _rememberAutoId(id);
    }
    await requestPermissions();

    final now = DateTime.now();
    DateTime scheduledDate = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    
    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }

    const AndroidNotificationDetails androidPlatformChannelSpecifics = AndroidNotificationDetails(
      'meal_alarms_channel_v2', // Changed channel ID so the new settings take effect
      'Meal Alarms',
      channelDescription: 'Daily reminders for your meals',
      importance: Importance.max,
      priority: Priority.high,
    );

    const DarwinNotificationDetails iOSPlatformChannelSpecifics = DarwinNotificationDetails(
      presentSound: true,
      presentAlert: true,
      presentBadge: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    const NotificationDetails platformChannelSpecifics = NotificationDetails(
      android: androidPlatformChannelSpecifics,
      iOS: iOSPlatformChannelSpecifics,
    );

    await _notificationsPlugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(scheduledDate, tz.local),
      notificationDetails: platformChannelSpecifics,
      // NOTE: "exact" alarms require a special Android 12+ permission
      // (SCHEDULE_EXACT_ALARM) to be declared in AndroidManifest.xml *and*
      // (on Android 13+) granted by the user via system settings — without
      // it, `exactAllowWhileIdle` silently fails to fire. `inexact` needs no
      // extra permission and fires within a few minutes of the target time,
      // which is plenty precise for a meal/workout reminder.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time, // Repeats daily
    );
  }

  /// Schedules a notification that repeats daily at [time]. Functionally
  /// identical to [scheduleMealAlarm] (kept as a differently-named alias so
  /// call sites outside nutrition — e.g. the player's general daily reminder
  /// in Profile Settings — don't read oddly as "meal" alarms).
  Future<void> scheduleDailyAlarm({
    required int id,
    required String title,
    required String body,
    required TimeOfDay time,
    bool isAutomatic = false,
  }) =>
      scheduleMealAlarm(
        id: id,
        title: title,
        body: body,
        time: time,
        isAutomatic: isAutomatic,
      );

  /// Schedules a notification that repeats weekly on [weekday]
  /// (1 = Monday … 7 = Sunday, matching [DateTime.weekday]) at [time].
  ///
  /// Used for workout-session reminders (split setup days, coach-assigned
  /// session times) where — unlike meals — the reminder should only ring on
  /// specific days of the week, not every day.
  Future<void> scheduleWeeklyAlarm({
    required int id,
    required String title,
    required String body,
    required int weekday,
    required TimeOfDay time,
    bool isAutomatic = false,
  }) async {
    if (isAutomatic) {
      if (!await autoRemindersEnabled) return;
      await _rememberAutoId(id);
    }
    await requestPermissions();

    var scheduled = tz.TZDateTime(
      tz.local,
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
      time.hour,
      time.minute,
    );
    final now = tz.TZDateTime.now(tz.local);
    while (scheduled.weekday != weekday || !scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }

    const androidDetails = AndroidNotificationDetails(
      'workout_alarms_channel',
      'Workout Reminders',
      channelDescription: 'Reminders for your scheduled training days',
      importance: Importance.max,
      priority: Priority.high,
    );

    const iosDetails = DarwinNotificationDetails(
      presentSound: true,
      presentAlert: true,
      presentBadge: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notificationsPlugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: scheduled,
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime, // weekly
    );
  }

  /// Schedules a single, non-repeating notification at the exact [dateTime].
  /// Used for one-off events like a coach-assigned session time (as opposed
  /// to the recurring daily/weekly alarms above). If [dateTime] is already in
  /// the past, nothing is scheduled.
  Future<void> scheduleOneTimeAlarm({
    required int id,
    required String title,
    required String body,
    required DateTime dateTime,
  }) async {
    await requestPermissions();

    final scheduled = tz.TZDateTime.from(dateTime, tz.local);
    if (!scheduled.isAfter(tz.TZDateTime.now(tz.local))) return;

    const androidDetails = AndroidNotificationDetails(
      'session_alarms_channel',
      'Session Reminders',
      channelDescription: 'One-off reminders for coach-assigned sessions',
      importance: Importance.max,
      priority: Priority.high,
    );

    const iosDetails = DarwinNotificationDetails(
      presentSound: true,
      presentAlert: true,
      presentBadge: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notificationsPlugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: scheduled,
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      // No matchDateTimeComponents — fires exactly once, doesn't repeat.
    );
  }

  Future<void> cancelAlarm(int id) async {
    await _notificationsPlugin.cancel(id: id);
  }

  Future<void> cancelAll() async {
    await _notificationsPlugin.cancelAll();
  }
}
