import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/shared_preferences_provider.dart';
import '../../../core/services/reminder_defaults.dart';
import '../../auth/data/auth_repository.dart';
import '../../nutrition/services/alarm_service.dart';
import '../../user/data/user_repository.dart';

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
    await _mirrorToFirestore(enabled);
  }

  /// Copies the switch onto the player's user document.
  ///
  /// WHY BOTH PLACES
  /// ───────────────
  /// SharedPreferences is the right home for this: the alarms it governs are
  /// scheduled ON THE DEVICE, and reading a local key is instant and works
  /// offline. That does not change.
  ///
  /// But the daily nudges are sent by a Cloud Function, and a Cloud Function
  /// cannot see SharedPreferences. Without a copy on the user document, a
  /// player who switched reminders off would keep receiving pushes from the
  /// server — the switch would look broken, and on iOS that is the kind of
  /// thing App Review rejects.
  ///
  /// Local stays the source of truth for local alarms; this mirror exists so
  /// the server can honour the same decision.
  Future<void> _mirrorToFirestore(bool enabled) async {
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid == null) return;
    try {
      await ref.read(userRepositoryProvider).mergeUser(uid, {
        'nudgesEnabled': enabled,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // The local switch already applied. Worst case the server keeps sending
      // until the next successful toggle — logged, not silent.
      debugPrint('AutoReminders: could not mirror nudgesEnabled: $e');
    }
  }

  Future<void> toggle() => setEnabled(!state);
}

final autoRemindersEnabledProvider =
    NotifierProvider<AutoRemindersNotifier, bool>(AutoRemindersNotifier.new);
