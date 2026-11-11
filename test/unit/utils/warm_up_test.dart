import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/services/warm_up.dart';

void main() {
  List<(double, int)> ramp(double kg, String eq, {double step = 2.5}) => [
    for (final w in warmUpRamp(workKg: kg, equipment: eq, step: step))
      (w.kg, w.reps),
  ];

  test('80 kg squat → 40, 60, 70 then the work sets (T17)', () {
    expect(ramp(80, 'Barbell'), [(40.0, 5), (60.0, 3), (70.0, 2)]);
  });

  test('a light barbell lift: shorter ramp, never under the bar', () {
    expect(ramp(40, 'Barbell'), [(20.0, 5), (30.0, 3)]);
    expect(ramp(22.5, 'Barbell'), isEmpty);
  });

  test('machines and dumbbells: one lighter set', () {
    expect(ramp(50, 'Machine', step: 5), [(25.0, 8)]);
    expect(ramp(6, 'Dumbbell', step: 2), isEmpty);
  });

  test('bodyweight: none', () {
    expect(ramp(0, 'Body Only'), isEmpty);
  });
}
