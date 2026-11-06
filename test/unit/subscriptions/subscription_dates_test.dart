// When a subscription ends and when a freeze ends: the same rules the admin,
// coach, import and payment screens write with and the router locks by.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/utils/subscription_dates.dart';

void main() {
  group('end of subscription', () {
    test('an end date is stored as the last second of that day', () {
      final end = subscriptionEndOfDay(DateTime(2026, 3, 10, 9, 30));
      expect(end, DateTime(2026, 3, 10, 23, 59, 59));
      expect(subscriptionEndTimestamp(DateTime(2026, 3, 10)).toDate(),
          DateTime(2026, 3, 10, 23, 59, 59));
    });

    test('the member trains through their whole last day', () {
      final end = DateTime(2026, 3, 10, 23, 59, 59);
      expect(isSubscriptionOver(end, DateTime(2026, 3, 10, 22)), isFalse);
      expect(isSubscriptionOver(end, DateTime(2026, 3, 11, 0, 0, 1)), isTrue);
    });

    test('an end saved at midnight the old way still counts as the whole day', () {
      final oldEnd = DateTime(2026, 3, 10);
      expect(effectiveSubscriptionEnd(oldEnd), DateTime(2026, 3, 10, 23, 59, 59));
      expect(isSubscriptionOver(oldEnd, DateTime(2026, 3, 10, 18)), isFalse);
      expect(isSubscriptionOver(oldEnd, DateTime(2026, 3, 11, 1)), isTrue);
    });

    test('no end date never locks anyone', () {
      expect(isSubscriptionOver(null, DateTime(2099)), isFalse);
    });
  });

  group('reading stored dates', () {
    test('Timestamp, DateTime, ISO string and epoch ms all read', () {
      final d = DateTime(2026, 5, 1, 12);
      expect(parseSubscriptionDate(Timestamp.fromDate(d)), d);
      expect(parseSubscriptionDate(d), d);
      expect(parseSubscriptionDate('2026-05-01T12:00:00.000'), d);
      expect(parseSubscriptionDate(d.millisecondsSinceEpoch), d);
    });

    test('anything else reads as no date', () {
      expect(parseSubscriptionDate(null), isNull);
      expect(parseSubscriptionDate('not a date'), isNull);
      expect(parseSubscriptionDate(3.5), isNull);
    });
  });

  group('freezes', () {
    final start = DateTime(2026, 4, 1, 10);

    test('a freeze ends freezeDays after it began', () {
      expect(freezeEndsAt(start, 7), DateTime(2026, 4, 8, 10));
    });

    test('a freeze with no length lasts until lifted', () {
      expect(freezeEndsAt(start, 0), isNull);
      expect(freezeEndsAt(null, 7), isNull);
      expect(isFreezeActive(isFrozen: true, now: DateTime(2030)), isTrue);
    });

    test('it lifts by itself once its days are up', () {
      expect(isFreezeActive(isFrozen: true, frozenAt: start, freezeDays: 7,
          now: DateTime(2026, 4, 5)), isTrue);
      expect(isFreezeActive(isFrozen: true, frozenAt: start, freezeDays: 7,
          now: DateTime(2026, 4, 9)), isFalse);
      expect(isFreezeActive(isFrozen: false, frozenAt: start, freezeDays: 7,
          now: DateTime(2026, 4, 5)), isFalse);
    });

    test('lifting early gives back the days not used', () {
      // Same day: every day comes back.
      expect(unusedFreezeDays(start, 7, DateTime(2026, 4, 1, 23)), 7);
      expect(unusedFreezeDays(start, 7, DateTime(2026, 4, 4, 8)), 4);
      // Past the end: none come back, never negative.
      expect(unusedFreezeDays(start, 7, DateTime(2026, 5, 1)), 0);
      expect(unusedFreezeDays(null, 7, DateTime(2026, 4, 4)), 0);
    });
  });
}
