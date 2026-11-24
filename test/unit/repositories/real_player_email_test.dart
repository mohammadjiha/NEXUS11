// Imported players sign in with their own email, so the importer only
// accepts a real address and never the placeholder kinds the app used to
// make up.

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/admin/data/admin_repository.dart';

void main() {
  group('isRealPlayerEmail', () {
    test('accepts ordinary addresses', () {
      expect(isRealPlayerEmail('ahmad@gmail.com'), isTrue);
      expect(isRealPlayerEmail('  Sara.Ali+gym@Outlook.com '), isTrue);
      expect(isRealPlayerEmail('o.k@mail.example.jo'), isTrue);
    });

    test('turns away empty and malformed values', () {
      expect(isRealPlayerEmail(null), isFalse);
      expect(isRealPlayerEmail(''), isFalse);
      expect(isRealPlayerEmail('   '), isFalse);
      expect(isRealPlayerEmail('0791234567'), isFalse);
      expect(isRealPlayerEmail('ahmad@'), isFalse);
      expect(isRealPlayerEmail('ahmad@gmail'), isFalse);
      expect(isRealPlayerEmail('ahmad gmail.com'), isFalse);
      expect(isRealPlayerEmail('أحمد@gmail.com'), isFalse);
    });

    test('turns away the old made-up placeholder emails', () {
      expect(isRealPlayerEmail('ahmad@gym.nexus.app'), isFalse);
      expect(isRealPlayerEmail('ahmad@gym-123.com'), isFalse);
      expect(isRealPlayerEmail('u1700000000123@nexus.com'), isFalse);
      expect(isRealPlayerEmail('p0791234567@club.com'), isFalse);
    });
  });
}
