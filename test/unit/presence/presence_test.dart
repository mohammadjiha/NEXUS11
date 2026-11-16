import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/presence/presence.dart';

void main() {
  group('Presence.isOnline', () {
    final now = DateTime(2026, 11, 16, 12);
    Timestamp ago(Duration d) => Timestamp.fromDate(now.subtract(d));

    test('no document is offline', () {
      expect(Presence.isOnline(null, now), isFalse);
    });

    test('online with a fresh heartbeat is online', () {
      expect(
        Presence.isOnline({
          'online': true,
          'lastSeen': ago(const Duration(seconds: 30)),
        }, now),
        isTrue,
      );
    });

    test('online but stale (app died without saying so) is offline', () {
      expect(
        Presence.isOnline({
          'online': true,
          'lastSeen': ago(const Duration(minutes: 5)),
        }, now),
        isFalse,
      );
    });

    test('app in the background is offline', () {
      expect(
        Presence.isOnline({
          'online': false,
          'lastSeen': ago(const Duration(seconds: 5)),
        }, now),
        isFalse,
      );
    });

    test('a write still pending its server timestamp counts as online', () {
      expect(Presence.isOnline({'online': true, 'lastSeen': null}, now), isTrue);
    });
  });
}
