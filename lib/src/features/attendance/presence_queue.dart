import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// A bounded, per-account/per-gym outbox. Never reassign legacy anonymous data.
class PresenceQueue {
  PresenceQueue(this.prefs);
  final SharedPreferences prefs;
  static Future<void> _tail = Future<void>.value();
  static String key(String uid, String gymId) =>
      'presence_v2_${base64Url.encode(utf8.encode(jsonEncode([uid, gymId])))}';

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> add(String uid, String gymId, Map<String, Object?> sample) =>
      _serial(() async {
        await prefs.remove('presence_queue_v1');
        await prefs.remove('presence_last_unavailable');
        final k = key(uid, gymId);
        final list = [...?prefs.getStringList(k), jsonEncode(sample)];
        await prefs.setStringList(
          k,
          list.length > 400 ? list.sublist(list.length - 400) : list,
        );
      });

  Future<List<Map<String, dynamic>>> batch(String uid, String gymId) =>
      _serial(() async {
        final cutoff = DateTime.now()
            .subtract(const Duration(hours: 72))
            .millisecondsSinceEpoch;
        final result = <Map<String, dynamic>>[];
        for (final raw in prefs.getStringList(key(uid, gymId)) ?? <String>[]) {
          try {
            final s = Map<String, dynamic>.from(jsonDecode(raw) as Map);
            if (s['t'] is num && (s['t'] as num) >= cutoff) result.add(s);
          } catch (_) {
            /* Corrupt local data is not evidence of attendance. */
          }
        }
        // Physically remove expired/corrupt fixes when this outbox is read.
        await prefs.setStringList(
          key(uid, gymId),
          result.map(jsonEncode).toList(),
        );
        return result.take(200).toList();
      });

  Future<void> acknowledge(String uid, String gymId, Set<String> ids) =>
      _serial(() async {
        final k = key(uid, gymId);
        final remaining = (prefs.getStringList(k) ?? <String>[]).where((raw) {
          try {
            return !ids.contains('${(jsonDecode(raw) as Map)['id']}');
          } catch (_) {
            return false;
          }
        }).toList();
        await prefs.setStringList(k, remaining);
      });
}
