import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/services/push_device_registry.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PushDeviceRegistry.startSession(null);
  });
  test('logout removes only this installation and preserves another phone', () async {
    final db = FakeFirebaseFirestore();
    final user = db.collection('users').doc('p1');
    await user.set({'uid': 'p1'});
    PushDeviceRegistry.startSession('p1');
    expect(await PushDeviceRegistry.save('p1', 'local', firestore: db), isTrue);
    await user.collection('pushDevices').doc('other').set({'token': 'other'});
    await user.update({'fcmToken': 'other'});
    await PushDeviceRegistry.removeCurrent('p1', firestore: db);
    expect((await user.collection('pushDevices').get()).docs.length, 1);
    expect((await user.get()).data()?['fcmToken'], 'other');
    expect(await PushDeviceRegistry.save('p1', 'late-refresh', firestore: db), isFalse);
  });
  test('rotation replaces this installation; logout clears its legacy mirror', () async {
    final db = FakeFirebaseFirestore();
    final user = db.collection('users').doc('p1');
    await user.set({'uid': 'p1'});
    PushDeviceRegistry.startSession('p1');
    await PushDeviceRegistry.save('p1', 'old', firestore: db);
    await PushDeviceRegistry.save('p1', 'new', firestore: db);
    final docs = (await user.collection('pushDevices').get()).docs;
    expect(docs.length, 1);
    expect(docs.single.data()['token'], 'new');
    await PushDeviceRegistry.removeCurrent('p1', firestore: db);
    expect((await user.get()).data()!.containsKey('fcmToken'), isFalse);
  });
  test('logout keeps the legacy reachability indicator for a remaining device', () async {
    final db = FakeFirebaseFirestore();
    final user = db.collection('users').doc('p1');
    await user.set({'uid': 'p1'});
    await user.collection('pushDevices').doc('other').set({'token': 'other'});
    PushDeviceRegistry.startSession('p1');
    await PushDeviceRegistry.save('p1', 'local', firestore: db);
    await PushDeviceRegistry.removeCurrent('p1', firestore: db);
    expect((await user.get()).data()?['fcmToken'], 'other');
  });
  test('recovery account without a profile does not create registration', () async {
    final db = FakeFirebaseFirestore();
    PushDeviceRegistry.startSession('missing');
    expect(await PushDeviceRegistry.save('missing', 'token', firestore: db), isFalse);
    expect((await db.collection('users').get()).docs, isEmpty);
  });
}
