import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/services/progression_engine.dart';

/// The same cases the server's tests read (functions/adaptive_coaching
/// .test.js): the app and the server decide alike, or the difference is
/// written down in the case (the server may be stricter, never looser).
void main() {
  final cases =
      (jsonDecode(File('test/fixtures/progression_parity.json')
                  .readAsStringSync())
              as Map<String, dynamic>)['cases']
          as List<dynamic>;
  final base = DateTime(2026, 11, 2);

  for (final raw in cases) {
    final c = raw as Map<String, dynamic>;
    test('parity: ${c['name']}', () {
      final sessions = [
        for (final s in c['sessions'] as List<dynamic>)
          (
            at: base.subtract(
              Duration(days: (s as Map<String, dynamic>)['daysAgo'] as int),
            ),
            log: <dynamic>[
              {
                'name': 'Exercise',
                'targetReps': '8-12',
                'targetRir': 2,
                'targetSets': (s['sets'] as List).length,
                'painCheck': ?s['painCheck'],
                'sets': [
                  for (final set in s['sets'] as List<dynamic>)
                    {
                      'kg': (set as List)[0],
                      'reps': set[1],
                      'rir': set[2],
                      if (set.length > 3) set[3] as String: true,
                    },
                ],
              },
            ],
          ),
      ];
      final d = ProgressionEngine.decide(
        history: appearancesOf('Exercise', sessions),
        reps: '8-12',
        targetRir: 2,
        equipment: c['equipment'] as String,
        level: 'intermediate',
        isolation: c['isolation'] as bool,
        now: base.add(const Duration(days: 2)),
      );
      final got = switch (d.action) {
        ProgressionAction.increaseWeight => 'up',
        ProgressionAction.decreaseWeight => 'down',
        _ => 'hold',
      };
      expect(got, c['client'], reason: d.reasons.join(', '));
      if (c['weight'] case final num w when got != 'hold') {
        expect(d.weightKg, w.toDouble());
      }
      // The server never goes further than the app.
      if (c['server'] == 'weight_up') expect(got, 'up');
      if (c['server'] == 'weight_down') expect(got, 'down');
    });
  }
}
