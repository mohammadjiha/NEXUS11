import 'package:cloud_firestore/cloud_firestore.dart';

// ─────────────────────────────────────────────────────────────────────────────
// One set of rules for when a subscription ends and when a freeze ends, used
// by every screen that writes them (admin, super admin, coach, import,
// online payment) and every place that checks them (router, model).
//
// The end date is a DAY: the member trains through all of it. It is stored
// as 23:59:59 local on that day — before this, a date picked in a date
// picker was saved at 00:00 and the player was locked out at the START of
// their last day. Ends saved that way still count as the whole day.
//
// A freeze runs [freezeDays] from [frozenAt]. When that time is up the
// player is back in, whether or not anyone pressed "unfreeze".
// ─────────────────────────────────────────────────────────────────────────────

/// [d] as the last second of its day (local time).
DateTime subscriptionEndOfDay(DateTime d) {
  final l = d.toLocal();
  return DateTime(l.year, l.month, l.day, 23, 59, 59);
}

/// The stored value for an end date.
Timestamp subscriptionEndTimestamp(DateTime d) =>
    Timestamp.fromDate(subscriptionEndOfDay(d));

/// Any stored date (Timestamp, ISO string, DateTime, epoch ms) as a DateTime.
DateTime? parseSubscriptionDate(dynamic v) {
  if (v == null) return null;
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is String) return DateTime.tryParse(v);
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  return null;
}

/// When the subscription really ends. An end saved at exactly midnight (the
/// old way) counts as the whole of that day.
DateTime effectiveSubscriptionEnd(DateTime end) {
  final l = end.toLocal();
  final midnight =
      l.hour == 0 && l.minute == 0 && l.second == 0 && l.millisecond == 0;
  return midnight ? subscriptionEndOfDay(l) : l;
}

/// Whether a subscription ending [end] is over at [now]. No end date = not
/// over (accounts without a subscription are not locked by this).
bool isSubscriptionOver(DateTime? end, [DateTime? now]) =>
    end != null && (now ?? DateTime.now()).isAfter(effectiveSubscriptionEnd(end));

/// When a freeze that began [frozenAt] for [freezeDays] lifts by itself;
/// null when it has no length on record (it then lasts until unfrozen).
DateTime? freezeEndsAt(DateTime? frozenAt, int freezeDays) =>
    frozenAt == null || freezeDays <= 0
        ? null
        : frozenAt.add(Duration(days: freezeDays));

/// Whether a freeze is still on at [now].
bool isFreezeActive({
  required bool isFrozen,
  DateTime? frozenAt,
  int freezeDays = 0,
  DateTime? now,
}) {
  if (!isFrozen) return false;
  final until = freezeEndsAt(frozenAt, freezeDays);
  return until == null || (now ?? DateTime.now()).isBefore(until);
}

/// Freeze days NOT used when a freeze is lifted early — what comes off the
/// end date again (the freeze added all of them up front). Counted in whole
/// calendar days: unfreezing the same day gives every day back.
int unusedFreezeDays(DateTime? frozenAt, int freezeDays, [DateTime? now]) {
  if (frozenAt == null || freezeDays <= 0) return 0;
  final n = (now ?? DateTime.now()).toLocal();
  final f = frozenAt.toLocal();
  final used = DateTime(n.year, n.month, n.day)
      .difference(DateTime(f.year, f.month, f.day))
      .inDays
      .clamp(0, freezeDays);
  return freezeDays - used;
}
