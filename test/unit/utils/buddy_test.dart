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
}) =>
    BuddyPair(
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

  test('done today, and the goal reached', () {
    final p = pair(progress: const {'a': 3, 'b': 0}, lastDone: {'a': buddyDayKey(mon)});
    expect(p.doneToday('a', mon), isTrue);
    expect(p.doneToday('b', mon), isFalse);
    expect(p.reached('a', mon), isTrue);
    expect(p.reached('b', mon), isFalse);
  });

  test('three cheers a day', () {
    final p = pair(cheers: {'a': (buddyDayKey(mon), 2)});
    expect(p.cheersLeft('a', mon), 1);
    expect(p.cheersLeft('a', mon.add(const Duration(days: 1))), 3);
    expect(p.cheersLeft('b', mon), 3);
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
    expect(currentPair([pair(status: 'ended', endedBy: 'a', updatedAt: mon)], 'a', mon),
        isNull);
    expect(
        currentPair([pair(status: 'ended', endedBy: 'b', updatedAt: DateTime(2026, 9, 2))],
            'a', mon),
        isNull);
    expect(currentPair([pair(status: 'declined')], 'a', mon), isNull);
  });

  test('every cheer has words in both languages', () {
    for (final k in kBuddyCheers.keys) {
      expect(buddyCheerText(k), isNotEmpty);
    }
    expect(buddyCheerText('nope'), isEmpty);
  });
}
