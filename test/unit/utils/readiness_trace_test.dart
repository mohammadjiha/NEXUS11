import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/services/readiness.dart';

/// «جاهز اليوم؟» to the decision: every answer is kept with the session,
/// with what was offered and why, what the player chose and whether that
/// was the offer. Ordinary tiredness is an offer, never a cancelled session.
void main() {
  test('an ordinary day (a short night, normal energy, a little stiff): '
      'nothing offered, no reasons shown', () {
    const r = Readiness(sleep: 1, energy: 1, soreness: 1);
    expect(r.verdict, ReadinessVerdict.go);
    expect(r.offered, 'none');
    expect(r.reasons, isEmpty);
    final t = readinessTrace(r, 'asPlanned');
    expect(t.containsKey('accepted'), isFalse);
    expect((t['answers'] as Map)['sleep'], 1);
  });

  test('tired (bad sleep, drained): a lighter session is OFFERED, with its '
      'reasons; turning it down is recorded as declined', () {
    const r = Readiness(sleep: 2, energy: 2, soreness: 0);
    expect(r.verdict, ReadinessVerdict.lighter);
    expect(r.offered, 'lighter');
    expect([for (final x in r.reasons) x.en], ['slept badly', 'drained']);
    final declined = readinessTrace(r, 'asPlanned');
    expect(declined['accepted'], isFalse);
    expect(declined['changes'], isEmpty);
    final took = readinessTrace(r, 'lighter', lighter: true);
    expect(took['accepted'], isTrue);
    expect(took['changes'], ['lighter']);
  });

  test('very tired: rest is offered beside lighter, never imposed', () {
    const r = Readiness(sleep: 2, energy: 2, soreness: 2);
    expect(r.verdict, ReadinessVerdict.rest);
    expect(r.offered, 'lighterOrRest');
    expect(readinessTrace(r, 'asPlanned')['accepted'], isFalse);
    expect(readinessTrace(r, 'rest')['accepted'], isTrue);
  });

  test('pain: the exercises taken out are recorded by name', () {
    const r = Readiness(
        sleep: 0, energy: 1, soreness: 0, pain: true, painRegion: 'knee');
    final t = readinessTrace(r, 'asPlanned', removed: ['Barbell Back Squat']);
    expect(t['changes'], ['removed:Barbell Back Squat']);
    expect(t['reasons'], ['pain']);
  });

  test('ill below the neck: rest is the only offer, and the reason says why',
      () {
    const r = Readiness(sleep: 0, energy: 1, soreness: 0, illness: 2);
    expect(r.offered, 'rest');
    expect(r.reasons.first.ar, 'مرض تحت الرقبة');
    expect(readinessTrace(r, 'rest')['accepted'], isTrue);
  });

  test('a head cold: lighter offered, the cold named first', () {
    const r = Readiness(sleep: 1, energy: 1, soreness: 1, illness: 1);
    expect(r.verdict, ReadinessVerdict.lighter);
    expect(r.reasons.first.en, 'a head cold');
  });
}
