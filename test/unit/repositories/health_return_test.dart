import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/data/training_repository.dart';
import 'package:nexus/src/features/smart_workout/providers/health_screen_provider.dart';
import 'package:nexus/src/features/smart_workout/services/return_guide.dart';

/// What «طابت» and the coach's «تعليمات المختص» write, read back as the
/// app reads them.
void main() {
  late FakeFirebaseFirestore db;
  late HealthScreenRepository repo;

  Future<HealthScreen> read() async => HealthScreen.fromUserDoc(
      (await db.collection('users').doc('p1').get()).data());

  setUp(() async {
    db = FakeFirebaseFirestore();
    repo = HealthScreenRepository(TrainingRepository(db));
    await db.collection('users').doc('p1').set({'role': 'player'});
    await repo.saveAnswers('p1', {'injury': true}, injuryAreas: ['knee_pain']);
  });

  test('healed, nobody checked it: saved as unassessed and the coach asked',
      () async {
    await repo.markHealed('p1', await read(), assessed: 'unsure');
    final hs = await read();
    expect(hs.returningInjuries(), ['knee_pain']);
    expect(hs.healedAssessed, 'unsure');
    final doc = (await db.collection('users').doc('p1').get()).data()!;
    expect((doc['healthScreen'] as Map)['reviewWanted'], isTrue);
    expect(injuryReturnFor(hs, const []).blocksLoad, isTrue);
  });

  test('healed and cleared by a specialist, with their words', () async {
    await repo.markHealed('p1', await read(),
        assessed: 'yes', note: '  light squats only  ');
    final hs = await read();
    expect(hs.healedAssessed, 'yes');
    expect(hs.healedNote, 'light squats only');
    final r = injuryReturnFor(hs, const []);
    expect(r.status, ReturnStatus.estimate);
    expect(r.note, 'light squats only');
  });

  test('the coach\'s entry of the specialist\'s instructions decides, and '
      'leaves the clearance alone', () async {
    await repo.markHealed('p1', await read(), assessed: 'unsure');
    await repo.setReturnGuide(
      'p1',
      const ReturnGuide(startPct: 50, maxPct: 60, note: 'physio: 50 % first'),
      byName: 'Coach Sami',
    );
    final hs = await read();
    expect(hs.clearedAt, isNull);
    expect(hs.returnGuide?.byName, 'Coach Sami');
    final r = injuryReturnFor(hs, const []);
    expect(r.status, ReturnStatus.guided);
    expect(r.startPercent, 50);
  });

  test('another answer save keeps the assessment while the return lasts',
      () async {
    await repo.markHealed('p1', await read(), assessed: 'yes');
    final before = await read();
    await repo.saveAnswers('p1', {'injury': false, 'meds': false},
        previous: before);
    final hs = await read();
    expect(hs.returningInjuries(), ['knee_pain']);
    expect(hs.healedAssessed, 'yes');
  });
}
