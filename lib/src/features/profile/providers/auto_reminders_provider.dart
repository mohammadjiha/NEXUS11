import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/shared_preferences_provider.dart';
import '../../../core/services/reminder_defaults.dart';
import '../../nutrition/services/alarm_service.dart';

/// Master switch for reminders the app schedules *on the player's behalf*:
/// meal times that came from a plan rather than from the time picker, and
/// training-day reminders where the player chose days but never an hour.
///
/// Defaults to ON. Reminders the player set deliberately are not governed by
/// this — see [AlarmService.autoRemindersEnabled].
class AutoRemindersNotifier extends Notifier<bool> {
  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getBool(ReminderDefaults.kEnabledKey) ??
        ReminderDefaults.kEnabledDefault;
  }

  Future<void> setEnabled(bool enabled) async {
    // Optimistic: the switch flips on this frame, the (fast, local) write and
    // any alarm cancellation happen right after.
    state = enabled;
    await AlarmService().setAutoRemindersEnabled(enabled);
  }

  Future<void> toggle() => setEnabled(!state);
}

final autoRemindersEnabledProvider =
    NotifierProvider<AutoRemindersNotifier, bool>(AutoRemindersNotifier.new);
