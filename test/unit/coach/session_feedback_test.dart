import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/providers/workout_history_provider.dart';

Map<String, dynamic> _doc([Map<String, dynamic>? extra]) => {
  'date': 'Nov 12',
  'dayName': 'WED',
  'routineName': 'Push',
  'durationMinutes': 40,
  'completedSets': 9,
  'totalSets': 12,
  'category': 'push',
  'timestampIso': '2026-11-12T10:00:00.000',
  ...?extra,
};

void main() {
  group('CompletedSession feedback (what the coach reads)', () {
    test('reads the rating and the exercises that hurt', () {
      final s = CompletedSession.fromJson(
        _doc({
          'feedback': {
            'rating': 3,
            'painExercises': ['Bench Press', 'Dips'],
            'skipped': false,
          },
        }),
      );
      expect(s.feedbackRating, 3);
      expect(s.painExercises, ['Bench Press', 'Dips']);
      expect(sessionFeelLabel(s.feedbackRating), isNotNull);
    });

    test('no answer, or a malformed one, reads as nothing', () {
      expect(CompletedSession.fromJson(_doc()).feedbackRating, isNull);
      expect(CompletedSession.fromJson(_doc()).painExercises, isEmpty);
      final bad = CompletedSession.fromJson(
        _doc({
          'feedback': {'rating': 9, 'painExercises': 'x'},
        }),
      );
      expect(bad.feedbackRating, isNull);
      expect(bad.painExercises, isEmpty);
      expect(sessionFeelLabel(null), isNull);
    });

    test('a re-save never carries (and so never wipes) the feedback', () {
      final s = CompletedSession.fromJson(
        _doc({
          'feedback': {'rating': 2},
        }),
      );
      expect(s.toJson().containsKey('feedback'), isFalse);
    });
  });
}
