import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/steps_history_store.dart';
import 'step_state.dart';

/// Reads and writes the step counter's state — from the app OR from the
/// background service, which runs in a separate isolate with its own copy of
/// SharedPreferences' cache.
///
/// That is why every read starts with reload(): without it, each isolate
/// would keep serving the values it cached at start-up and never see what
/// the other one wrote. (The same thing flutter_foreground_task does for its
/// own saveData/getData.)
class StepStore {
  const StepStore._();

  static const _kState = 'nexus_steps_state_v1';
  static const _kConfig = 'nexus_steps_config_v1';

  static Future<SharedPreferences> _fresh() async {
    final p = await SharedPreferences.getInstance();
    try {
      await p.reload();
    } catch (e) {
      logIgnoredError(e, 'step_store.fresh');
    }
    return p;
  }

  static Future<StepState> loadState([DateTime? now]) async {
    final p = await _fresh();
    return StepState.decode(p.getString(_kState), now ?? DateTime.now());
  }

  /// Saves [s] merged over whatever is stored, so a write from one isolate
  /// never throws away a higher count or an already-sent alert from the
  /// other. Returns what was actually written.
  static Future<StepState> saveState(StepState s) async {
    final p = await _fresh();
    final stored = StepState.decode(p.getString(_kState), DateTime.now());
    final merged = StepState.merge(s, stored);
    await p.setString(_kState, merged.encode());
    return merged;
  }

  /// Replaces the stored state outright — only for the single writer that
  /// owns the reference point (the Android service after an anchor or a
  /// reboot), where merging would keep a stale one.
  static Future<void> replaceState(StepState s) async {
    final p = await _fresh();
    await p.setString(_kState, s.encode());
  }

  static Future<StepConfig> loadConfig() async {
    final p = await _fresh();
    return StepConfig.decode(p.getString(_kConfig));
  }

  /// Synchronous read for the app's own (already loaded) preferences.
  static StepConfig configFrom(SharedPreferences p) =>
      StepConfig.decode(p.getString(_kConfig));

  static Future<void> saveConfig(StepConfig c) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kConfig, c.encode());
  }

  /// A finished (or running) day's total, for the history chart.
  static Future<void> recordDay(String dayKey, int steps) =>
      StepsHistoryStore.instance.recordKey(dayKey, steps);
}
