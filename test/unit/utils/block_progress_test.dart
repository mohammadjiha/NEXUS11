import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/smart_workout/providers/split_setup_provider.dart';
import 'package:nexus/src/features/smart_workout/services/block_progress.dart';

/// The block moves on by what was trained (block_progress.dart): a week
/// with fewer than half its sessions repeats instead of moving on, never
/// with sessions to make up, at most twice per block; the lighter week is
/// never repeated; and the calendar week is kept apart from the training
/// week.
void main() {
  // A block starting on a Monday; 4 sessions planned a week.
  final start = DateTime(2026, 11, 2);
  DateTime at(int week, int day, [int hour = 18]) =>
      start.add(Duration(days: week * 7 + day, hours: hour));

  BlockStep step({
    required DateTime now,
    required List<DateTime> sessions,
    int perWeek = 4,
    int extensions = 0,
    DateTime? checked,
    DateTime? anchor,
  }) =>
      blockStepOf(
        anchor: anchor ?? start,
        now: now,
        perWeek: perWeek,
        sessions: sessions,
        extensions: extensions,
        checkedWeek: checked,
      );

  test('half the sessions count a week: 2 of 4, 2 of 3, 1 of 2', () {
    expect(sessionsToCount(4), 2);
    expect(sessionsToCount(3), 2);
    expect(sessionsToCount(2), 1);
    expect(sessionsToCount(5), 3);
  });

  test('4 planned, 2 done: the block carries on to the next week', () {
    final s = step(now: at(1, 1), sessions: [at(0, 0), at(0, 2)]);
    expect(s.action, BlockAction.none);
    expect(s.trainingWeek, 2);
    expect(s.calendarWeek, 2);
    expect(s.lastWeekDone, 2);
  });

  test('4 planned, 1 done: the block is extended, the same week again, '
      'nothing to make up', () {
    final s = step(now: at(1, 1), sessions: [at(0, 0)]);
    expect(s.action, BlockAction.extend);
    expect(s.trainingWeek, 1, reason: 'training week 1 repeats');
    expect(s.calendarWeek, 2, reason: 'the calendar has moved on');
    expect(s.reason(ar: true), contains('ما في حصص تعويض'));
    expect(s.reason(ar: false), contains('1 of 4'));
  });

  test('a fully missed week, then back: extended once, and the same week is '
      'never looked at twice', () {
    final sessions = [at(0, 0), at(0, 2), at(0, 4), at(2, 1)];
    final first = step(now: at(2, 1), sessions: sessions);
    expect(first.action, BlockAction.extend);
    expect(first.lastWeekDone, 0);
    // After the extension the block starts a week later; looking again the
    // same day finds the same calendar week already looked at.
    final again = step(
      now: at(2, 1),
      sessions: sessions,
      anchor: start.add(const Duration(days: 7)),
      extensions: 1,
      checked: first.weekStart,
    );
    expect(again.action, BlockAction.none);
    expect(again.trainingWeek, 2);
    expect(again.calendarWeek, 3);
  });

  test('extended twice already: carries on by the calendar, and says so', () {
    final s = step(now: at(3, 1), sessions: const [], extensions: 2);
    expect(s.action, BlockAction.none);
    expect(s.atCap, isTrue);
    expect(s.reason(ar: true), contains('حسب التقويم'));
  });

  test('the end of week 5 with sessions missing: the lighter week is not '
      'repeated, the next block starts', () {
    // Weeks 1-4 trained, the lighter week (5) skipped entirely.
    final sessions = [
      for (var w = 0; w < 4; w++) ...[at(w, 0), at(w, 2), at(w, 4)],
    ];
    final s = step(now: at(5, 1), sessions: sessions);
    expect(s.action, BlockAction.none);
    expect(s.block, 1);
    expect(s.trainingWeek, 1);
  });

  test('week 4 short when the lighter week comes: week 4 again, the lighter '
      'week waits', () {
    final sessions = [
      for (var w = 0; w < 3; w++) ...[at(w, 0), at(w, 2), at(w, 4)],
      at(3, 0),
    ];
    final s = step(now: at(4, 0, 9), sessions: sessions);
    expect(s.action, BlockAction.extend);
    expect(s.trainingWeek, 4);
  });

  test('the first week of a block has nothing before it to judge', () {
    expect(step(now: at(0, 3), sessions: const []).action, BlockAction.none);
  });

  test('the setup applies it: the block start moves a week, the reason goes '
      'to the plan log, and a second look the same day changes nothing',
      () async {
    final c = ProviderContainer(overrides: [
      authStateProvider.overrideWith((_) => const Stream.empty()),
      splitSetupDataProvider.overrideWith(() => _Setup(SplitSetupData(
            planStartDate: start,
            blockStart: start,
            experienceLevel: 'beginner',
            daysPerWeek: 4,
          ))),
    ]);
    addTearDown(c.dispose);
    await c.read(splitSetupDataProvider.future);
    final n = c.read(splitSetupDataProvider.notifier);
    final sessions = [at(0, 0)];
    n.settleBlock(sessions, now: at(1, 1));
    var d = c.read(splitSetupDataProvider).value!;
    expect(d.blockAnchor, start.add(const Duration(days: 7)));
    expect(d.blockExtensions, 1);
    expect(d.planChanges, hasLength(1));
    expect('${d.planChanges.single['notes']}', contains('1'));
    n.settleBlock(sessions, now: at(1, 3));
    d = c.read(splitSetupDataProvider).value!;
    expect(d.blockExtensions, 1);
    expect(d.planChanges, hasLength(1));
  });

  test('extensions, the block and the week looked at survive a save', () {
    final d = SplitSetupData(
      planStartDate: start,
      blockExtendedBlock: 1,
      blockExtensions: 2,
      blockCheckedWeek: DateTime(2026, 11, 16),
    );
    final back = SplitSetupData.fromJson(d.toJson());
    expect(back.blockExtendedBlock, 1);
    expect(back.blockExtensions, 2);
    expect(back.blockCheckedWeek, DateTime(2026, 11, 16));
    // Older documents: no extension.
    final old = SplitSetupData.fromJson({'daysPerWeek': 4});
    expect(old.blockExtensions, 0);
    expect(old.blockExtendedBlock, -1);
  });
}

class _Setup extends SplitSetupDataNotifier {
  _Setup(this.data);
  final SplitSetupData data;
  @override
  Future<SplitSetupData> build() async => data;
}
