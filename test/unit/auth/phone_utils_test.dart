// Phone numbers to E.164 and to the accountRecovery key. Whoever writes a
// recovery record and whoever reads it must get the same key, or password
// recovery by phone silently finds no account.

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/utils/phone_utils.dart';

void main() {
  group('normalizePhone', () {
    test('a local Jordanian number gets +962', () {
      expect(normalizePhone('0796592789'), '+962796592789');
      expect(normalizePhone('796592789'), '+962796592789');
      expect(normalizePhone('962796592789'), '+962796592789');
    });

    test('a leading 00 becomes +, before anything else', () {
      expect(normalizePhone('00962796592789'), '+962796592789');
      expect(normalizePhone('0044 20 7946 0958'), '+442079460958');
    });

    test('a number already in E.164 is kept', () {
      expect(normalizePhone('+962796592789'), '+962796592789');
      expect(normalizePhone(normalizePhone('0796592789')), '+962796592789');
    });

    test('Arabic-Indic and Persian digits become 0-9', () {
      expect(normalizePhone('٠٧٩٦٥٩٢٧٨٩'), '+962796592789');
      expect(normalizePhone('۰۷۹۶۵۹۲۷۸۹'), '+962796592789');
    });

    test('spaces, dashes, brackets and RTL marks copied from a chat go', () {
      expect(normalizePhone(' (079) 659-2789 '), '+962796592789');
      expect(normalizePhone('\u200f0796592789\u200e'), '+962796592789');
      expect(normalizePhone('\u20660796592789\u2069'), '+962796592789');
    });

    test('nothing in, nothing out', () {
      expect(normalizePhone(''), '');
      expect(normalizePhone('  '), '');
    });
  });

  group('recovery key', () {
    test('every way of writing one number gives one key', () {
      const inputs = [
        '0796592789', '+962796592789', '00962796592789',
        '962796592789', '٠٧٩٦٥٩٢٧٨٩', '079 659 2789',
      ];
      expect(inputs.map(phoneKey).toSet(), {'962796592789'});
    });

    test('a number that cannot name one account gets no key', () {
      expect(recoveryKeyOrNull(''), isNull);
      expect(recoveryKeyOrNull('962'), isNull);
      expect(recoveryKeyOrNull('079'), isNull);
      expect(recoveryKeyOrNull('+9627965927891234567'), isNull); // past E.164
      expect(recoveryKeyOrNull('0796592789'), '962796592789');
    });
  });
}
