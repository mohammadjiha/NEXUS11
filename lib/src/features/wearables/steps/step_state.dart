import 'dart:convert';
import 'package:nexus/src/core/utils/report_error.dart';

/// The default daily step goal. The player can change it (see [StepConfig]).
///
/// 10,000 is a convention, not a clinical threshold — it comes from a 1960s
/// Japanese pedometer's brand name. It stays the default because it is the
/// number players already expect.
const int kDefaultStepGoal = 10000;

/// Allowed range for a player-chosen goal.
const int kMinStepGoal = 2000;
const int kMaxStepGoal = 30000;

/// 'YYYY-MM-DD' in local time. Sorts lexically = chronologically.
String stepDayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Everything the step counter needs to remember between readings — and
/// between ISOLATES: the background service and the app both read and write
/// this, so it is one JSON blob under one key (one write = one consistent
/// state, never half of one).
class StepState {
  /// The day [today] belongs to.
  final String day;

  /// Steps taken on [day].
  final int today;

  /// Android only. The value of the phone's since-boot step counter that
  /// stands for "0 steps today". Can be negative after a Health anchor or a
  /// reboot — it is a reference point, not a reading. null = not known yet;
  /// the next reading fixes it so that the count carries on from [today].
  final int? base;

  /// Android only. The last since-boot counter value seen, and when.
  final int? lastRaw;
  final int? lastRawAt;

  /// When something that was LISTENING to the sensor last confirmed that
  /// [lastRaw] is current. A listener sees every step, so if this is recent
  /// at midnight, [lastRaw] is exactly where today starts.
  final int? trackedAt;

  /// When [today] last went up — for the "sitting too long" nudge.
  final int? lastStepAt;

  // Alerts already sent, as the day they were sent on (so a new day resets
  // them without anyone having to clear anything).
  final String? halfDay;
  final String? goalDay;
  final String? eveningDay;
  final String? idleDay;
  final int idleCount;
  final int? idleLastAt;

  const StepState({
    required this.day,
    this.today = 0,
    this.base,
    this.lastRaw,
    this.lastRawAt,
    this.trackedAt,
    this.lastStepAt,
    this.halfDay,
    this.goalDay,
    this.eveningDay,
    this.idleDay,
    this.idleCount = 0,
    this.idleLastAt,
  });

  factory StepState.empty(DateTime now) => StepState(day: stepDayKey(now));

  StepState copyWith({
    String? day,
    int? today,
    int? Function()? base,
    int? lastRaw,
    int? lastRawAt,
    int? trackedAt,
    int? lastStepAt,
    String? halfDay,
    String? goalDay,
    String? eveningDay,
    String? idleDay,
    int? idleCount,
    int? idleLastAt,
  }) {
    return StepState(
      day: day ?? this.day,
      today: today ?? this.today,
      base: base != null ? base() : this.base,
      lastRaw: lastRaw ?? this.lastRaw,
      lastRawAt: lastRawAt ?? this.lastRawAt,
      trackedAt: trackedAt ?? this.trackedAt,
      lastStepAt: lastStepAt ?? this.lastStepAt,
      halfDay: halfDay ?? this.halfDay,
      goalDay: goalDay ?? this.goalDay,
      eveningDay: eveningDay ?? this.eveningDay,
      idleDay: idleDay ?? this.idleDay,
      idleCount: idleCount ?? this.idleCount,
      idleLastAt: idleLastAt ?? this.idleLastAt,
    );
  }

  Map<String, Object?> toJson() => {
    'day': day,
    'today': today,
    'base': base,
    'lastRaw': lastRaw,
    'lastRawAt': lastRawAt,
    'trackedAt': trackedAt,
    'lastStepAt': lastStepAt,
    'halfDay': halfDay,
    'goalDay': goalDay,
    'eveningDay': eveningDay,
    'idleDay': idleDay,
    'idleCount': idleCount,
    'idleLastAt': idleLastAt,
  };

  static int? _int(Object? v) => v is num ? v.toInt() : null;

  factory StepState.fromJson(Map<String, Object?> j, DateTime now) {
    return StepState(
      day: j['day'] is String ? j['day']! as String : stepDayKey(now),
      today: _int(j['today']) ?? 0,
      base: _int(j['base']),
      lastRaw: _int(j['lastRaw']),
      lastRawAt: _int(j['lastRawAt']),
      trackedAt: _int(j['trackedAt']),
      lastStepAt: _int(j['lastStepAt']),
      halfDay: j['halfDay'] as String?,
      goalDay: j['goalDay'] as String?,
      eveningDay: j['eveningDay'] as String?,
      idleDay: j['idleDay'] as String?,
      idleCount: _int(j['idleCount']) ?? 0,
      idleLastAt: _int(j['idleLastAt']),
    );
  }

  String encode() => jsonEncode(toJson());

  static StepState decode(String? raw, DateTime now) {
    if (raw == null || raw.isEmpty) return StepState.empty(now);
    try {
      final m = jsonDecode(raw);
      if (m is Map<String, Object?>) return StepState.fromJson(m, now);
    } catch (e) {
      logIgnoredError(e, 'step_state.decode');
    }
    return StepState.empty(now);
  }

  /// Combines what this isolate holds ([mine]) with what is stored
  /// ([stored]), so two writers never erase each other's progress.
  ///
  /// The later day wins outright. On the same day: the higher count, the
  /// newer timestamps, and any alert either side already sent.
  static StepState merge(StepState mine, StepState stored) {
    final c = mine.day.compareTo(stored.day);
    if (c > 0) return mine;
    if (c < 0) return stored;

    int? maxN(int? a, int? b) =>
        a == null ? b : (b == null ? a : (a > b ? a : b));
    final mineRawNewer = (mine.lastRawAt ?? -1) >= (stored.lastRawAt ?? -1);

    return StepState(
      day: mine.day,
      today: mine.today > stored.today ? mine.today : stored.today,
      base: mine.base ?? stored.base,
      lastRaw: mineRawNewer ? mine.lastRaw : stored.lastRaw,
      lastRawAt: mineRawNewer ? mine.lastRawAt : stored.lastRawAt,
      trackedAt: maxN(mine.trackedAt, stored.trackedAt),
      lastStepAt: maxN(mine.lastStepAt, stored.lastStepAt),
      halfDay: mine.halfDay ?? stored.halfDay,
      goalDay: mine.goalDay ?? stored.goalDay,
      eveningDay: mine.eveningDay ?? stored.eveningDay,
      idleDay: mine.idleDay ?? stored.idleDay,
      idleCount: mine.idleCount > stored.idleCount
          ? mine.idleCount
          : stored.idleCount,
      idleLastAt: maxN(mine.idleLastAt, stored.idleLastAt),
    );
  }
}

/// The player's step settings. Written only by the app (never by the
/// background service), read by both.
class StepConfig {
  final int goal;

  /// Keep counting with the app closed (Android: the ongoing notification).
  final bool background;

  /// Half-way / goal / evening / sitting-too-long notifications.
  final bool alerts;

  /// 'ar' or 'en' — the service has no BuildContext to ask.
  final String lang;

  const StepConfig({
    this.goal = kDefaultStepGoal,
    this.background = true,
    this.alerts = true,
    this.lang = 'ar',
  });

  StepConfig copyWith({int? goal, bool? background, bool? alerts, String? lang}) =>
      StepConfig(
        goal: goal ?? this.goal,
        background: background ?? this.background,
        alerts: alerts ?? this.alerts,
        lang: lang ?? this.lang,
      );

  String encode() => jsonEncode({
    'goal': goal,
    'background': background,
    'alerts': alerts,
    'lang': lang,
  });

  static StepConfig decode(String? raw) {
    if (raw == null || raw.isEmpty) return const StepConfig();
    try {
      final m = jsonDecode(raw);
      if (m is Map) {
        final g = m['goal'];
        return StepConfig(
          goal: g is num
              ? g.toInt().clamp(kMinStepGoal, kMaxStepGoal)
              : kDefaultStepGoal,
          background: m['background'] != false,
          alerts: m['alerts'] != false,
          lang: m['lang'] == 'en' ? 'en' : 'ar',
        );
      }
    } catch (e) {
      logIgnoredError(e, 'step_state.decode');
    }
    return const StepConfig();
  }
}
