// test/unit/providers/player_dashboard_providers_test.dart
//
// Unit tests for the providers declared in player_dashboard_screen.dart:
//   • bottomNavIndexProvider
//   • nutritionTodayProvider
//   • todaysRoutineProvider
//
// ⚠️ Tests inside the group "BUGS — assert intended behaviour" assert what the
// code SHOULD do. Failures there document real bugs (see the report).

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/core/providers/shared_preferences_provider.dart';
import 'package:nexus/src/features/player/presentation/screens/player_dashboard_screen.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/providers/routines_provider.dart';
import 'package:nexus/src/features/smart_workout/providers/split_setup_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ─── Fakes ──────────────────────────────────────────────────────────────────

class _FakeSplitStatus extends SplitSetupStatusNotifier {
  _FakeSplitStatus(this._value);
  final bool _value;
  @override
  Future<bool> build() async => _value;
}

class _FakeSplitData extends SplitSetupDataNotifier {
  _FakeSplitData(this._data);
  final SplitSetupData _data;
  @override
  Future<SplitSetupData> build() async => _data;
}

class _FakeRoutines extends RoutinesNotifier {
  _FakeRoutines(this._routines);
  final List<RoutineModel> _routines;
  @override
  Future<List<RoutineModel>> build() async => _routines;
}

RoutineModel _routine(String id, {String name = 'Push A'}) => RoutineModel(
      id: id,
      category: 'Chest',
      routineName: name,
      description: '',
      exercises: [],
    );

WorkoutDay _day({String? routineId, bool isRest = false}) => WorkoutDay(
      dayName: 'Day',
      date: '',
      title: isRest ? 'Rest' : 'Workout',
      categories: const [],
      assignedRoutineId: routineId,
      isRest: isRest,
    );

Future<ProviderContainer> _routineContainer({
  required bool hasPlan,
  required DateTime planStart,
  required List<WorkoutDay> plan,
  Map<String, RoutineModel> generated = const {},
  List<RoutineModel> msRoutines = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      splitSetupStatusProvider.overrideWith(() => _FakeSplitStatus(hasPlan)),
      splitSetupDataProvider.overrideWith(
        () => _FakeSplitData(SplitSetupData(planStartDate: planStart)),
      ),
      generatedPlanProvider.overrideWith((_) => plan),
      generatedRoutinesProvider.overrideWith((_) => generated),
      msRoutinesProvider.overrideWith(() => _FakeRoutines(msRoutines)),
    ],
  );
  // Resolve the async providers before the sync todaysRoutineProvider reads them.
  await container.read(splitSetupStatusProvider.future);
  await container.read(splitSetupDataProvider.future);
  await container.read(msRoutinesProvider.future);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ─── bottomNavIndexProvider ───────────────────────────────────────────────
  group('bottomNavIndexProvider', () {
    test('starts at 0 and updates via setIndex', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(bottomNavIndexProvider), 0);
      container.read(bottomNavIndexProvider.notifier).setIndex(3);
      expect(container.read(bottomNavIndexProvider), 3);
    });

    test('accepts out-of-range index without validation (documented)', () {
      // _getTab falls back to "tab_not_found" for unknown indices, but the
      // notifier itself performs no bounds check.
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(bottomNavIndexProvider.notifier).setIndex(99);
      expect(container.read(bottomNavIndexProvider), 99);
    });
  });

  // ─── nutritionTodayProvider ───────────────────────────────────────────────
  group('nutritionTodayProvider', () {
    Future<ProviderContainer> makeContainer(Map<String, Object> prefsSeed) async {
      SharedPreferences.setMockInitialValues(prefsSeed);
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      return container;
    }

    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

    test('returns zeros when no history is stored', () async {
      final c = await makeContainer({});
      expect(c.read(nutritionTodayProvider), {'cKcal': 0, 'tKcal': 0});
    });

    test('returns today\'s consumed & target kcal', () async {
      final c = await makeContainer({
        'nutrition_history': jsonEncode([
          {'date': today, 'consumedKcal': 1850, 'targetKcal': 2400},
        ]),
      });
      expect(c.read(nutritionTodayProvider), {'cKcal': 1850, 'tKcal': 2400});
    });

    test('falls back to totalKcal when consumedKcal is missing', () async {
      final c = await makeContainer({
        'nutrition_history': jsonEncode([
          {'date': today, 'totalKcal': 1200, 'targetKcal': 2000},
        ]),
      });
      expect(c.read(nutritionTodayProvider), {'cKcal': 1200, 'tKcal': 2000});
    });

    test('ignores entries from other days', () async {
      final c = await makeContainer({
        'nutrition_history': jsonEncode([
          {'date': '2020-01-01', 'consumedKcal': 999, 'targetKcal': 999},
        ]),
      });
      expect(c.read(nutritionTodayProvider), {'cKcal': 0, 'tKcal': 0});
    });

    test('corrupted JSON does not throw (silently returns zeros)', () async {
      final c = await makeContainer({'nutrition_history': '{not json]['});
      expect(c.read(nutritionTodayProvider), {'cKcal': 0, 'tKcal': 0});
    });
  });

  // ─── todaysRoutineProvider ────────────────────────────────────────────────
  group('todaysRoutineProvider', () {
    test('returns null when no plan is set up', () async {
      final c = await _routineContainer(
        hasPlan: false,
        planStart: DateTime.now(),
        plan: [_day(routineId: 'r1')],
        generated: {'r1': _routine('r1')},
      );
      addTearDown(c.dispose);
      expect(c.read(todaysRoutineProvider), isNull);
    });

    test('returns null on a rest day', () async {
      final c = await _routineContainer(
        hasPlan: true,
        planStart: DateTime.now(),
        plan: [_day(isRest: true)],
      );
      addTearDown(c.dispose);
      expect(c.read(todaysRoutineProvider), isNull);
    });

    test('returns the generated routine assigned to today', () async {
      final r = _routine('r1');
      final c = await _routineContainer(
        hasPlan: true,
        planStart: DateTime.now(),
        plan: [_day(routineId: 'r1')],
        generated: {'r1': r},
      );
      addTearDown(c.dispose);
      expect(c.read(todaysRoutineProvider), same(r));
    });

    test('falls back to msRoutines when not in generated map', () async {
      final r = _routine('ms1');
      final c = await _routineContainer(
        hasPlan: true,
        planStart: DateTime.now(),
        plan: [_day(routineId: 'ms1')],
        msRoutines: [_routine('other'), r],
      );
      addTearDown(c.dispose);
      expect(c.read(todaysRoutineProvider)?.id, 'ms1');
    });
  });

  // ─── BUGS — these assert INTENDED behaviour and currently FAIL ────────────
  group('BUGS — assert intended behaviour', () {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

    test('BUG-1: double kcal values should not be silently dropped', () async {
      // nutrition_history written with fractional kcal (e.g. 1850.5) makes the
      // `as int` cast throw; the empty catch swallows it and the dashboard
      // shows 0 kcal instead of the real value.
      SharedPreferences.setMockInitialValues({
        'nutrition_history': jsonEncode([
          {'date': today, 'consumedKcal': 1850.5, 'targetKcal': 2400.0},
        ]),
      });
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(c.dispose);
      expect(c.read(nutritionTodayProvider)['cKcal'], 1851,
          reason: 'Fractional kcal should be rounded (1850.5 → 1851), '
              'not dropped to 0');
    });

    test('BUG-2: plan shorter than 7 days must not crash (RangeError)', () async {
      // todayIndex = daysSinceStart % 7 can exceed plan.length-1 when the
      // generated plan has < 7 entries → generatedPlan[todayIndex] throws.
      final c = await _routineContainer(
        hasPlan: true,
        planStart: DateTime.now().subtract(const Duration(days: 5)),
        plan: [_day(routineId: 'r1'), _day(isRest: true), _day(routineId: 'r2')],
        generated: {'r1': _routine('r1'), 'r2': _routine('r2')},
      );
      addTearDown(c.dispose);
      expect(() => c.read(todaysRoutineProvider), returnsNormally,
          reason: 'Short plans must not crash the dashboard');
    });

    test('BUG-3: plan starting in the future should return null today', () async {
      final c = await _routineContainer(
        hasPlan: true,
        planStart: DateTime.now().add(const Duration(days: 3)),
        plan: [_day(routineId: 'r1'), _day(isRest: true)],
        generated: {'r1': _routine('r1')},
      );
      addTearDown(c.dispose);
      expect(c.read(todaysRoutineProvider), isNull,
          reason: 'Plan has not started yet — no workout should show today');
    });

    test('BUG-4: unknown routineId must not silently show the wrong routine',
        () async {
      // routines.firstWhere(...) falls back to routines.first — the player is
      // shown a routine that was never assigned to today.
      final c = await _routineContainer(
        hasPlan: true,
        planStart: DateTime.now(),
        plan: [_day(routineId: 'does_not_exist')],
        msRoutines: [_routine('legs_day', name: 'Legs')],
      );
      addTearDown(c.dispose);
      expect(c.read(todaysRoutineProvider), isNull,
          reason: 'A missing routine should show "no workout", '
              'not an arbitrary unrelated routine');
    });
  });
}
