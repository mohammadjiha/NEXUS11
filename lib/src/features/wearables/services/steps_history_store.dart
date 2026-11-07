import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A local day-by-day record of the player's step counts.
///
/// WHY THIS EXISTS
/// ───────────────
/// Nothing in the app stored yesterday's steps. Both sources only answer for
/// TODAY: the pedometer reports a since-boot counter, and health_service asks
/// for the midnight-to-now interval. So a steps chart had nothing to plot.
///
/// Apple Health CAN be asked about past days and is the better source when
/// it has the data — see HealthService.getStepsPerDay. This store is what
/// covers the player who has no watch and no Health Connect writer, where the
/// phone sensor is the only source and it can only speak about today.
///
/// It therefore starts empty and fills in one day at a time, going forward.
/// It cannot be backfilled, because the days before it existed were never
/// recorded anywhere. The chart says so rather than drawing zeroes.
class StepsHistoryStore {
  StepsHistoryStore._();
  static final StepsHistoryStore instance = StepsHistoryStore._();

  static const _kKey = 'steps_daily_history';

  /// Roughly thirteen months. Long enough for any window the UI offers, short
  /// enough that the JSON blob stays a few kilobytes.
  static const _kMaxDays = 400;

  /// 'YYYY-MM-DD' — sorts lexicographically, which is why it is a String key
  /// and not an epoch number.
  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  // No in-memory cache, and a reload() before every read: the background
  // step service writes this from its own isolate, and a cached copy here
  // would both hide its days from the chart and overwrite them on the next
  // write. The blob is a few kilobytes; reading it fresh is cheap.
  Future<Map<String, int>> read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      try {
        await prefs.reload();
      } catch (e) {
        logIgnoredError(e, 'steps_history_store.read');
      }
      final raw = prefs.getString(_kKey);
      if (raw == null) return <String, int>{};

      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (k, v) => MapEntry(k, (v as num).toInt()),
      );
    } catch (e) {
      // A corrupt blob is not worth crashing a chart over.
      debugPrint('StepsHistoryStore: could not read history: $e');
      return <String, int>{};
    }
  }

  /// Records [steps] for [day], keeping the LARGER of the old and new values.
  ///
  /// Highest-wins, not last-wins. Both sources are running totals that only
  /// grow through the day, so a smaller number arriving later means the source
  /// changed or lost data — not that the player un-walked. Last-wins would let
  /// one bad read at 11pm erase a real day.
  Future<void> record(DateTime day, int steps) => recordKey(dayKey(day), steps);

  /// [record] for a day already given as its 'YYYY-MM-DD' key.
  Future<void> recordKey(String key, int steps) async {
    if (steps <= 0) return;

    final history = Map<String, int>.from(await read());
    final existing = history[key] ?? 0;
    if (steps <= existing) return;

    history[key] = steps;

    // Prune oldest-first once past the cap.
    if (history.length > _kMaxDays) {
      final keys = history.keys.toList()..sort();
      for (final k in keys.take(history.length - _kMaxDays)) {
        history.remove(k);
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kKey, jsonEncode(history));
    } catch (e) {
      debugPrint('StepsHistoryStore: could not save history: $e');
    }
  }
}
