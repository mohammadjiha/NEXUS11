import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/features/buddy/models/buddy_pair.dart';

BuddyPair pair({
  String status = 'active',
  String week = '2026-10-17',
  Map<String, int> progress = const {'a': 2, 'b': 1},
  Map<String, String> lastDone = const {},
  String endedBy = '',
  DateTime? updatedAt,
  Map<String, (String, int)> cheers = const {},
}) => BuddyPair(
  id: 'a_b',
  members: const ['a', 'b'],
  names: const {'a': 'Salim', 'b': 'Ahmad'},
  status: status,
  invitedBy: 'a',
  target: 3,
  week: week,
  progress: progress,
  lastDone: lastDone,
  hideProgress: const {},
  muted: const {},
  endedBy: endedBy,
  updatedAt: updatedAt,
  cheersToday: cheers,
);

void main() {
  setUp(() => L.code = 'ar');
  final mon = DateTime(2026, 10, 19); // week of Sat 17 Oct

  test('the week starts on Saturday, like the server', () {
    expect(buddyWeekKey(DateTime(2026, 10, 17)), '2026-10-17'); // Sat
    expect(buddyWeekKey(mon), '2026-10-17');
    expect(buddyWeekKey(DateTime(2026, 10, 23)), '2026-10-17'); // Fri
    expect(buddyWeekKey(DateTime(2026, 10, 24)), '2026-10-24');
  });

  test('a new week counts from zero for both', () {
    final p = pair();
    expect(p.progressOf('a', mon), 2);
    expect(p.progressOf('a', DateTime(2026, 10, 25)), 0);
  });

  test('done today, and the sessions together this week', () {
    final p = pair(
      progress: const {'a': 3, 'b': 0},
      lastDone: {'a': buddyDayKey(mon)},
    );
    expect(p.doneToday('a', mon), isTrue);
    expect(p.doneToday('b', mon), isFalse);
    final t = BuddyPair.fromMap('a_b', {
      'members': ['a', 'b'],
      'together': {'week': '2026-10-17', 'n': 2},
    });
    expect(t.togetherThisWeek(mon), 2);
    expect(t.togetherThisWeek(DateTime(2026, 10, 25)), 0);
  });

  test('six quick messages a day', () {
    final p = pair(cheers: {'a': (buddyDayKey(mon), 5)});
    expect(p.cheersLeft('a', mon), 1);
    expect(p.cheersLeft('a', mon.add(const Duration(days: 1))), 6);
    expect(p.cheersLeft('b', mon), 6);
  });

  test('the chat between them is the pair itself', () {
    expect(pair().chatId, 'a_b');
    expect(pair().otherOf('a'), 'b');
  });

  test('which pair the screen shows', () {
    final active = pair();
    final pending = pair(status: 'pending');
    final endedByOther = pair(status: 'ended', endedBy: 'b', updatedAt: mon);
    expect(currentPair([pending, active], 'a', mon), same(active));
    expect(currentPair([pending], 'a', mon), same(pending));
    // The other side ended it lately: shown once, to say so.
    expect(currentPair([endedByOther], 'a', mon), same(endedByOther));
    // I ended it, or long ago: nothing.
    expect(
      currentPair(
        [pair(status: 'ended', endedBy: 'a', updatedAt: mon)],
        'a',
        mon,
      ),
      isNull,
    );
    expect(
      currentPair(
        [pair(status: 'ended', endedBy: 'b', updatedAt: DateTime(2026, 9, 2))],
        'a',
        mon,
      ),
      isNull,
    );
    expect(currentPair([pair(status: 'declined')], 'a', mon), isNull);
  });

  test('every message has words in both languages', () {
    for (final k in [...kBuddyCheers.keys, ...kBuddyQuick.keys]) {
      expect(buddyCheerText(k), isNotEmpty);
    }
    expect(buddyCheerText('nope'), isEmpty);
  });

  BuddyPair withPlan(
    BuddyPlan? plan, {
    String kind = 'ongoing',
    Map<String, BuddySession> sessions = const {},
  }) => BuddyPair.fromMap('a_b', {
    'members': ['a', 'b'],
    'status': 'active',
    'kind': kind,
    'target': 2,
    if (plan != null)
      'plan': {
        'days': plan.days,
        'date': plan.date,
        'time': plan.time,
        'by': 'a',
        'agreed': plan.agreed,
      },
    'sessions': {
      for (final e in sessions.entries)
        e.key: {
          'rsvp': e.value.rsvp,
          'out': e.value.out,
          'counted': e.value.counted,
        },
    },
  });

  test('days of the week, Saturday first', () {
    expect(buddyDayName(DateTime(2026, 10, 24)), 'sat');
    expect(buddyDayName(mon), 'mon');
    expect(buddyDayName(DateTime(2026, 10, 23)), 'fri');
  });

  test(
    'a session: together only when both say so; an apology is never missed',
    () {
      const m = ['a', 'b'];
      expect(const BuddySession(out: {'a': 'together'}).status(m), 'open');
      expect(
        const BuddySession(out: {'a': 'together', 'b': 'together'}).status(m),
        'together',
      );
      expect(const BuddySession(rsvp: {'b': 'excuse'}).status(m), 'excused');
      expect(
        const BuddySession(out: {'a': 'postponed'}).status(m),
        'postponed',
      );
    },
  );

  test('the next session follows the agreed days, not a proposal', () {
    const plan = BuddyPlan(days: ['sat', 'tue'], time: '18:00', agreed: true);
    final p = withPlan(plan);
    // Mon 19 Oct, morning → Tue 20.
    expect(
      buddyDayKey(p.nextSession(DateTime(2026, 10, 19, 9))!),
      '2026-10-20',
    );
    // Tue 20 at 19:00 → still today (until 3h after the start).
    expect(
      buddyDayKey(p.nextSession(DateTime(2026, 10, 20, 19))!),
      '2026-10-20',
    );
    // Tue 20 at 22:00 → Sat 24.
    expect(
      buddyDayKey(p.nextSession(DateTime(2026, 10, 20, 22))!),
      '2026-10-24',
    );
    expect(
      withPlan(const BuddyPlan(days: ['sat'], time: '18:00')).nextSession(mon),
      isNull,
    );
  });

  test('after a session, each one is asked how it went — once', () {
    const plan = BuddyPlan(days: ['tue'], time: '18:00', agreed: true);
    final before = DateTime(2026, 10, 20, 17);
    final after = DateTime(2026, 10, 20, 20);
    expect(withPlan(plan).toConfirm('a', before), isNull);
    expect(buddyDayKey(withPlan(plan).toConfirm('a', after)!), '2026-10-20');
    final answered = withPlan(
      plan,
      sessions: {
        '2026-10-20': const BuddySession(out: {'a': 'together'}),
      },
    );
    expect(answered.toConfirm('a', after), isNull);
    expect(answered.toConfirm('b', after), isNotNull);
    final excused = withPlan(
      plan,
      sessions: {
        '2026-10-20': const BuddySession(rsvp: {'b': 'excuse'}),
      },
    );
    expect(excused.toConfirm('a', after), isNull);
  });

  test('the suggestion: the part of the day they share most, spread out', () {
    final s = suggestPlan(
      ['sat_e', 'mon_e', 'tue_e', 'thu_e', 'sun_m'],
      once: false,
      target: 2,
      now: mon,
    )!;
    expect(s.time, '18:00');
    expect(s.days, ['sat', 'tue']);
    expect(suggestPlan([], once: false, target: 2, now: mon), isNull);
    // A one-off: the first shared day from now on.
    final o = suggestPlan(
      ['sat_e', 'mon_m'],
      once: true,
      target: 1,
      now: DateTime(2026, 10, 19, 12),
    )!;
    expect(o.date, '2026-10-24'); // Monday's morning has passed
    expect(o.time, '18:00');
  });

  test(
    'a standing buddy and a one-off side by side, the standing one first',
    () {
      final ongoing = pair();
      final once = BuddyPair.fromMap('a_c', {
        'members': ['a', 'c'],
        'status': 'active',
        'kind': 'once',
      });
      expect(openPairs([once, ongoing], 'a', mon), [ongoing, once]);
    },
  );

  test('the history shows only when both agreed', () {
    BuddyPair h(Map<String, bool> share) => BuddyPair.fromMap('a_b', {
      'members': ['a', 'b'],
      'status': 'active',
      'shareHistory': share,
    });
    expect(h({'a': true}).historyShared, isFalse);
    expect(h({'a': true, 'b': true}).historyShared, isTrue);
  });
}
