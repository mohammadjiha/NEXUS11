// What the super admin is told after sending: how far the message got.

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_ui.dart';

void main() {
  setUp(() => L.code = 'en');

  group('a message to a club', () {
    test('says how many got it in the app and how many on their phone', () {
      final text = gymMessageOutcomeText({'sent': 12, 'reachable': 9});
      expect(text, contains('12'));
      expect(text, contains('9'));
      // The three who cannot be reached are named, not hidden in the total.
      expect(text, contains('3'));
      expect(text, contains('notifications off'));
    });

    test('says nothing about the rest when every phone can be reached', () {
      final text = gymMessageOutcomeText({'sent': 4, 'reachable': 4});
      expect(text, isNot(contains('notifications off')));
    });

    test('says so when the club has nobody to send to', () {
      expect(gymMessageOutcomeText({'sent': 0}), contains('Nobody'));
      expect(gymMessageOutcomeText({}), contains('Nobody'));
    });

    test('is written in Arabic for an Arabic reader', () {
      L.code = 'ar';
      addTearDown(() => L.code = 'en');
      expect(gymMessageOutcomeText({'sent': 2, 'reachable': 1}), contains('الجوال'));
    });
  });

  group('a notification to one person', () {
    test('each outcome the server reports has its own explanation', () {
      final texts = {
        for (final s in ['sent', 'no_token', 'token_dead', 'apns_key', 'failed', 'no_user', null])
          s: pushOutcomeText(s),
      };
      expect(texts.values.toSet(), hasLength(texts.length));
      expect(texts['sent'], contains('✅'));
      expect(texts['apns_key'], contains('APNs'));
    });
  });
}
