import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/trial/domain/trial_info.dart';
import 'package:nexus/src/features/user/models/user_model.dart';

void main() {
  final now = DateTime(2026, 10, 20, 12);

  TrialInfo active({required Duration left, List<String>? features}) =>
      TrialInfo(
        status: TrialStatus.active,
        days: 14,
        features: features ?? TrialFeature.defaults,
        startedAt: now.subtract(const Duration(days: 3)),
        endsAt: now.add(left),
      );

  group('TrialInfo', () {
    test('reads the server map, and nothing without a status', () {
      final t = TrialInfo.fromMap({
        'status': 'active',
        'requestId': 'r1',
        'days': 7,
        'features': ['nutrition', 'proFoodScan'],
        'startMode': 'on_approval',
        'startedAt': Timestamp.fromDate(now),
        'endsAt': Timestamp.fromDate(now.add(const Duration(days: 7))),
      })!;
      expect(t.status, TrialStatus.active);
      expect(t.days, 7);
      expect(t.features, ['nutrition', 'proFoodScan']);
      expect(t.endsAt, now.add(const Duration(days: 7)));
      expect(TrialInfo.fromMap({'days': 7}), isNull);
      expect(TrialInfo.fromMap(null), isNull);
      expect(TrialInfo.fromMap('active'), isNull);
    });

    test('only granted features open, and only while it runs', () {
      final t = active(left: const Duration(days: 2));
      expect(t.allows(TrialFeature.nutrition), isTrue);
      expect(t.allows(TrialFeature.proFormCheck), isFalse);
      const expired = TrialInfo(
          status: TrialStatus.expired, features: [TrialFeature.nutrition]);
      expect(expired.allows(TrialFeature.nutrition), isFalse);
      const member = TrialInfo(
          status: TrialStatus.member, features: [TrialFeature.nutrition]);
      expect(member.allows(TrialFeature.nutrition), isFalse);
    });

    test('ended by the job or by the clock', () {
      expect(active(left: const Duration(hours: 1)).endedAt(now), isFalse);
      expect(active(left: Duration.zero).endedAt(now), isTrue);
      expect(const TrialInfo(status: TrialStatus.expired).endedAt(now), isTrue);
      expect(const TrialInfo(status: TrialStatus.approved).endedAt(now), isFalse);
    });

    test('days left rounds up', () {
      expect(active(left: const Duration(days: 2, hours: 1)).daysLeft(now), 3);
      expect(active(left: const Duration(hours: 1)).daysLeft(now), 1);
      expect(active(left: -const Duration(hours: 1)).daysLeft(now), 0);
      expect(const TrialInfo(status: TrialStatus.approved).daysLeft(now), isNull);
    });

    test('compares by value', () {
      expect(active(left: const Duration(days: 1)),
          active(left: const Duration(days: 1)));
      expect(active(left: const Duration(days: 1)) ==
          active(left: const Duration(days: 2)), isFalse);
    });

    test('every status has an Arabic label', () {
      for (final s in TrialStatus.all) {
        expect(TrialStatus.label(s), isNot(s));
      }
    });
  });

  group('UserModel trial fields', () {
    test('a trial account', () {
      final u = UserModel.fromMap({
        'uid': 'u1',
        'role': 'player',
        'accountType': 'trial',
        'trial': {'status': 'approved', 'days': 14, 'features': ['nutrition']},
      });
      expect(u.isTrialAccount, isTrue);
      expect(u.trial!.awaitingStart, isTrue);
      expect(u.toMap().containsKey('trial'), isFalse);
      expect(u.toMap().containsKey('accountType'), isFalse);
    });

    test('a club member is not a trial account', () {
      final u = UserModel.fromMap({'uid': 'u2', 'role': 'player', 'gymId': 'g'});
      expect(u.isTrialAccount, isFalse);
      final m = UserModel.fromMap({
        'uid': 'u3',
        'role': 'player',
        'accountType': 'member',
        'trial': {'status': 'member'},
      });
      expect(m.isTrialAccount, isFalse);
    });
  });
}
