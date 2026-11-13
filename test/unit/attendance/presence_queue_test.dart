import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nexus/src/features/attendance/presence_queue.dart';

void main() {
  test('expired GPS fixes are removed from local storage', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final q = PresenceQueue(prefs);
    await q.add('a', 'g', {'id': 'old', 't': 1});
    expect(await q.batch('a', 'g'), isEmpty);
    expect(prefs.getStringList(PresenceQueue.key('a', 'g')), isEmpty);
  });
  test(
    'outboxes isolate accounts and clubs, acknowledgement preserves new fixes',
    () async {
      SharedPreferences.setMockInitialValues({
        'presence_queue_v1': ['legacy'],
      });
      final prefs = await SharedPreferences.getInstance();
      final q = PresenceQueue(prefs);
      final t = DateTime.now().millisecondsSinceEpoch;
      await q.add('a', 'g1', {'id': '1', 't': t});
      await q.add('b', 'g1', {'id': '2', 't': t});
      await q.add('a', 'g2', {'id': '3', 't': t});
      expect((await q.batch('a', 'g1')).single['id'], '1');
      await q.add('a', 'g1', {'id': '4', 't': t});
      await q.acknowledge('a', 'g1', {'1'});
      expect((await q.batch('a', 'g1')).single['id'], '4');
      expect((await q.batch('b', 'g1')).single['id'], '2');
      expect((await q.batch('a', 'g2')).single['id'], '3');
      expect(prefs.containsKey('presence_queue_v1'), false);
    },
  );
}
