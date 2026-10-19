import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/library_submissions/domain/library_rules.dart';

void main() {
  group('youtubeIdOf', () {
    test('accepts the forms people paste', () {
      for (final url in [
        'https://youtu.be/dGqI0Z5ul4k',
        'https://www.youtube.com/watch?v=dGqI0Z5ul4k&t=30',
        'https://m.youtube.com/shorts/dGqI0Z5ul4k',
        'https://www.youtube.com/embed/dGqI0Z5ul4k?rel=0',
      ]) {
        expect(youtubeIdOf(url), 'dGqI0Z5ul4k', reason: url);
      }
    });

    test('refuses everything else', () {
      for (final url in [
        '',
        'dGqI0Z5ul4k',
        'https://vimeo.com/1234',
        'https://youtube.com.evil.io/watch?v=dGqI0Z5ul4k',
        'https://user:pw@youtube.com/watch?v=dGqI0Z5ul4k',
        'javascript:alert(1)',
        'https://www.youtube.com/watch?v=short',
      ]) {
        expect(youtubeIdOf(url), isNull, reason: url);
      }
    });
  });

  test('textProblem refuses links, phones and markup but not rep schemes', () {
    for (final bad in [
      'www.site.com',
      'see t.me/x',
      '0791234567',
      '+962 79 123 4567',
      '٠٧٩١٢٣٤٥٦٧',
      '<b>x</b>',
      'هههههههههه',
    ]) {
      expect(textProblem(bad, 'x'), isNotNull, reason: bad);
    }
    for (final ok in ['3 x 10-12', 'warm up 100 120 140', 'صدر دجاج مشوي']) {
      expect(textProblem(ok, 'x'), isNull, reason: ok);
    }
  });

  test('caloriesCheck agrees with the server band', () {
    expect(
      caloriesCheck(calories: 165, protein: 31, carbs: 0, fat: 3.6).ok,
      isTrue,
    );
    expect(
      caloriesCheck(calories: 900, protein: 31, carbs: 0, fat: 3.6).ok,
      isFalse,
    );
  });

  test('libNameKey folds Arabic spelling variants', () {
    expect(libNameKey('أُومليت  بالجبنة!'), libNameKey('اومليت بالجبنه'));
    expect(libNameKey('Bench Press'), libNameKey('bench-press'));
  });

  test('every target muscle has a group', () {
    for (final o in kTargetMuscles) {
      expect(kTargetMuscleGroup[o.key], isNotNull, reason: o.key);
    }
  });
}
