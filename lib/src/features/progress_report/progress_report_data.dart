import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Progress Passport — one player's month, built from what is already stored:
///  • users/{uid}/workoutHistory           sessions, sets done, volume, lifts
///  • users/{uid}/exerciseHistory/personal_records   PRs and their dates
///  • users/{uid}/metrics/{yyyy-MM-dd}     dated weigh-ins
///  • users/{uid}/progressNotes/{yyyy-MM}  the coach's note for the month
///
/// Only what exists is reported: a section with no data says so instead of
/// showing zeros, and the date of the last body measurement is always shown.

String monthKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}';

DateTime monthStart(String key) =>
    DateTime(int.parse(key.substring(0, 4)), int.parse(key.substring(5, 7)));

String _dayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class LiftLine {
  const LiftLine(this.name, this.best, this.prevBest);
  final String name;
  final double best;

  /// Best in the previous month, when the exercise was done then too.
  final double? prevBest;

  double? get gain => prevBest == null ? null : best - prevBest!;
}

class PrLine {
  const PrLine(this.name, this.weight, this.date);
  final String name;
  final double weight;
  final DateTime date;
}

class BodyPoint {
  const BodyPoint(this.date, this.weight, this.bodyFat, this.muscleMass);
  final DateTime date;
  final double weight;
  final double bodyFat;
  final double muscleMass;
}

class CoachNote {
  const CoachNote(this.text, this.coachName, this.updatedAt);
  final String text;
  final String coachName;
  final DateTime? updatedAt;
}

class ProgressReport {
  const ProgressReport({
    required this.month,
    required this.isCurrentMonth,
    required this.sessions,
    required this.prevSessions,
    required this.activeWeeks,
    required this.weeks,
    required this.setsDone,
    required this.setsPlanned,
    required this.minutes,
    required this.volumeKg,
    required this.prevVolumeKg,
    required this.lifts,
    required this.prs,
    required this.bodyStart,
    required this.bodyEnd,
    required this.lastMeasured,
    required this.note,
  });

  final String month;
  final bool isCurrentMonth;
  final int sessions;
  final int prevSessions;

  /// Weeks (7-day blocks from the 1st) with at least one session, out of the
  /// weeks the month has had so far.
  final int activeWeeks;
  final int weeks;

  final int setsDone;
  final int setsPlanned;
  final int minutes;
  final double volumeKg;
  final double prevVolumeKg;

  /// Best weight per exercise this month, heaviest first.
  final List<LiftLine> lifts;

  /// Personal records whose date falls in this month.
  final List<PrLine> prs;

  /// The weigh-in the month is measured from (the last one before it, or the
  /// first inside it) and the last one inside it. Null when there is none.
  final BodyPoint? bodyStart;
  final BodyPoint? bodyEnd;

  /// The player's most recent weigh-in of all, whatever the month.
  final DateTime? lastMeasured;

  final CoachNote? note;

  double? get setCompletion => setsPlanned == 0 ? null : setsDone / setsPlanned;
  bool get hasTraining => sessions > 0;
  bool get hasBody => bodyEnd != null;
}

double _num(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim().replaceAll(',', '.')) ?? 0;
  return 0;
}

/// (uid, 'yyyy-MM')
final progressReportProvider = FutureProvider.autoDispose
    .family<ProgressReport, (String, String)>((ref, arg) async {
      final (uid, month) = arg;
      final db = FirebaseFirestore.instance;
      final user = db.collection('users').doc(uid);

      final start = monthStart(month);
      final next = DateTime(start.year, start.month + 1);
      final prev = DateTime(start.year, start.month - 1);
      final now = DateTime.now();
      final isCurrent = monthKey(now) == month;
      final end = isCurrent ? now : next.subtract(const Duration(days: 1));

      final results = await Future.wait([
        user
            .collection('workoutHistory')
            .where('timestampIso', isGreaterThanOrEqualTo: '${monthKey(prev)}-01')
            .where('timestampIso', isLessThan: '${monthKey(next)}-01')
            .get(),
        user.collection('exerciseHistory').doc('personal_records').get(),
        user.collection('metrics').limit(400).get(),
        user.collection('progressNotes').doc(month).get(),
      ]);
      final history = results[0] as QuerySnapshot<Map<String, dynamic>>;
      final prDoc = results[1] as DocumentSnapshot<Map<String, dynamic>>;
      final metrics = results[2] as QuerySnapshot<Map<String, dynamic>>;
      final noteDoc = results[3] as DocumentSnapshot<Map<String, dynamic>>;

      // ── Training ──────────────────────────────────────────────────────────
      var sessions = 0, prevSessions = 0, setsDone = 0, setsPlanned = 0;
      var minutes = 0;
      var volume = 0.0, prevVolume = 0.0;
      final best = <String, double>{};
      final prevBest = <String, double>{};
      final weeksHit = <int>{};

      for (final d in history.docs) {
        final m = d.data();
        final t = DateTime.tryParse(m['timestampIso'] as String? ?? '');
        if (t == null) continue;
        final inMonth = !t.isBefore(start) && t.isBefore(next);
        final log = m['exercisesLog'];

        var sessionVolume = 0.0;
        if (log is List) {
          for (final ex in log.whereType<Map>()) {
            final name = (ex['name'] as String? ?? '').trim();
            final sets = ex['sets'];
            if (name.isEmpty || sets is! List) continue;
            for (final s in sets.whereType<Map>()) {
              if (s['skipped'] == true) continue;
              final kg = _num(s['kg']);
              final reps = _num(s['reps']);
              if (kg > 0 && reps > 0) sessionVolume += kg * reps;
              if (kg > 0) {
                final target = inMonth ? best : prevBest;
                if (kg > (target[name] ?? 0)) target[name] = kg;
              }
            }
          }
        }

        if (inMonth) {
          sessions++;
          setsDone += (m['completedSets'] as num?)?.toInt() ?? 0;
          setsPlanned += (m['totalSets'] as num?)?.toInt() ?? 0;
          minutes += (m['durationMinutes'] as num?)?.toInt() ?? 0;
          volume += sessionVolume;
          weeksHit.add((t.day - 1) ~/ 7);
        } else {
          prevSessions++;
          prevVolume += sessionVolume;
        }
      }
      final weeks = ((end.day - 1) ~/ 7) + 1;

      final lifts = best.entries
          .map((e) => LiftLine(e.key, e.value, prevBest[e.key]))
          .toList()
        ..sort((a, b) => b.best.compareTo(a.best));

      // ── Personal records set this month ───────────────────────────────────
      final prs = <PrLine>[];
      final records = prDoc.data()?['records'];
      if (records is Map) {
        records.forEach((name, v) {
          if (v is! Map) return;
          final date = DateTime.tryParse(v['dateIso'] as String? ?? '');
          final w = _num(v['weight']);
          if (date == null || w <= 0) return;
          if (!date.isBefore(start) && date.isBefore(next)) {
            prs.add(PrLine(name as String, w, date));
          }
        });
      }
      prs.sort((a, b) => b.weight.compareTo(a.weight));

      // ── Body ──────────────────────────────────────────────────────────────
      final points = <BodyPoint>[];
      for (final d in metrics.docs) {
        final date = DateTime.tryParse(d.id);
        if (date == null) continue; // body_composition and other named docs
        final m = d.data();
        final w = _num(m['weight']);
        if (w <= 0) continue;
        points.add(BodyPoint(date, w, _num(m['bodyFat']), _num(m['muscleMass'])));
      }
      points.sort((a, b) => a.date.compareTo(b.date));
      final lastMeasured = points.isEmpty ? null : points.last.date;
      final before = points.where((p) => p.date.isBefore(start)).toList();
      final inside = points
          .where((p) => !p.date.isBefore(start) && p.date.isBefore(next))
          .toList();
      final bodyEnd = inside.isEmpty ? null : inside.last;
      final bodyStart = before.isNotEmpty
          ? before.last
          : (inside.length >= 2 ? inside.first : null);

      // ── Coach note ────────────────────────────────────────────────────────
      CoachNote? note;
      final nm = noteDoc.data();
      final text = (nm?['note'] as String? ?? '').trim();
      if (text.isNotEmpty) {
        note = CoachNote(
          text,
          (nm?['coachName'] as String? ?? '').trim(),
          (nm?['updatedAt'] as Timestamp?)?.toDate(),
        );
      }

      return ProgressReport(
        month: month,
        isCurrentMonth: isCurrent,
        sessions: sessions,
        prevSessions: prevSessions,
        activeWeeks: weeksHit.length,
        weeks: weeks,
        setsDone: setsDone,
        setsPlanned: setsPlanned,
        minutes: minutes,
        volumeKg: volume,
        prevVolumeKg: prevVolume,
        lifts: lifts,
        prs: prs,
        bodyStart: bodyStart,
        bodyEnd: bodyEnd,
        lastMeasured: lastMeasured,
        note: note,
      );
    });

/// Saves (or replaces) the coach's note for a month.
Future<void> saveProgressNote({
  required String playerId,
  required String month,
  required String note,
  required String coachId,
  required String coachName,
}) {
  return FirebaseFirestore.instance
      .collection('users')
      .doc(playerId)
      .collection('progressNotes')
      .doc(month)
      .set({
        'note': note.trim(),
        'coachId': coachId,
        'coachName': coachName,
        'month': month,
        'updatedAt': FieldValue.serverTimestamp(),
      });
}

/// Used by the PDF and the screen for "last measured N days ago".
int daysSince(DateTime d) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day)
      .difference(DateTime(d.year, d.month, d.day))
      .inDays;
}

String dayKeyOf(DateTime d) => _dayKey(d);
