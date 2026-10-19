// test/unit/utils/arabic_date_format_test.dart
//
// intl only ships en_US date symbols: DateFormat with any other locale throws
// LocaleDataException until they are loaded. main() loads them up front with
// AppIntl.ensureLocaleData(). These tests pin both halves of that.
//
// Order matters: intl's symbol table is global, so the "before" test must run
// first in this file.

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'package:nexus/src/core/utils/intl_formatter.dart';

final _dt = DateTime(2026, 6, 13, 16, 30);

void main() {
  test('Arabic DateFormat throws before ensureLocaleData', () {
    expect(
      () => DateFormat.yMMMd('ar').format(_dt),
      throwsA(
        predicate((e) => e.runtimeType.toString() == 'LocaleDataException'),
      ),
    );
  });

  test(
    'every Arabic pattern the app uses works after ensureLocaleData',
    () async {
      await AppIntl.ensureLocaleData();

      // resource_detail_screen — Arabic-Indic digits, as MaterialApp shows them.
      expect(DateFormat.yMMMd('ar').format(_dt), '١٣ يونيو ٢٠٢٦');
      // workout_log_screen, smart_workout_home_screen, workout_history_provider
      expect(DateFormat('EEE, MMM d', 'ar').format(_dt), isNotEmpty);
      expect(DateFormat('EEE', 'ar').format(_dt), 'السبت');
      expect(DateFormat('EEE d', 'ar').format(_dt), isNotEmpty);
      // AppIntl
      expect(DateFormat.yMMMMd('ar').format(_dt), isNotEmpty);
      expect(DateFormat.jm('ar').format(_dt), isNotEmpty);
    },
  );
}
