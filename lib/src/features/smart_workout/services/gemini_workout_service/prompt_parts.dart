part of '../gemini_workout_service.dart';

// The athlete block and split names the prompts share.

String _splitLabel(String splitType) {
  switch (splitType) {
    case 'ul':
      return 'an Upper/Lower split';
    case 'ppl':
      return 'a Push / Pull / Legs split';
    case 'ppl_ul':
      return 'Push, Pull and Legs days, then one Upper-body and one '
          'Lower-body day (every muscle twice a week)';
    case 'ul_ppl':
      return 'Upper and Lower days, then Push, Pull and Legs (every muscle '
          'twice a week)';
    case 'advanced':
      return 'Push / Pull / Legs twice, plus one Arms day';
    case 'bro_split':
      return 'a Bro split (one muscle group per day)';
    case 'full_body':
    case 'fb':
      return 'Full-Body sessions';
    case 'ai_decide':
      return 'the day order given below';
    default:
      return 'the split that best fits this athlete';
  }
}

const _years = [
  'under 6 months', '6-12 months', '1-3 years', 'over 3 years',
];

const _sleep = ['under 6 h', '6-7 h', '7-8 h', 'over 8 h'];

/// The ATHLETE block: everything the player told «جهّز خطتك», shared by the
/// plan prompt (NEXUS's own model was trained on it, keep it word for word)
/// and the split prompt.
void _writeAthlete(
  StringBuffer b, {
  required String level,
  required TrainingProfile profile,
  required List<String> focusMuscles,
  required int sessionMinutes,
  required int yearsTraining,
  required int sleepBucket,
  required List<String> injuries,
}) {
  b.writeln('ATHLETE:');
  final sex = profile.gender.toLowerCase();
  if (sex.startsWith('m') || sex.startsWith('f')) {
    b.writeln('- Sex: ${sex.startsWith('f') ? 'female' : 'male'}');
  }
  if (profile.age > 0) b.writeln('- Age: ${profile.age}');
  b.writeln('- Experience level: $level');
  if (yearsTraining >= 0 && yearsTraining < _years.length) {
    b.writeln('- Training regularly for: ${_years[yearsTraining]}');
  }
  if (profile.weight > 0) b.writeln('- Weight: ${profile.weight} kg');
  if (profile.bmi > 0) b.writeln('- BMI: ${profile.bmi}');
  if (profile.bodyFat > 0) {
    b.writeln('- Body fat: ${profile.bodyFat}%');
  }
  if (profile.muscleMass > 0) {
    b.writeln('- Muscle mass: ${profile.muscleMass} kg');
  }
  if (profile.normalizedGoal.isNotEmpty) {
    b.writeln('- Goal: ${profile.normalizedGoal}');
  }
  if (sleepBucket >= 0 && sleepBucket < _sleep.length) {
    b.writeln('- Usual sleep: ${_sleep[sleepBucket]}');
  }
  if (profile.lowRecovery) {
    b.writeln('- Recovery is limited right now (short sleep, a hard week '
        'or fasting).');
  }
  if (profile.place == 'home') {
    final kit = profile.homeEquipment.toList()..sort();
    b.writeln('- Trains at home with: '
        '${[...kit, 'bodyweight'].join(', ')}');
  } else {
    b.writeln('- Trains at the gym');
  }
  if (sessionMinutes > 0) {
    b.writeln('- Session length: $sessionMinutes min');
  }
  if (injuries.isNotEmpty) {
    b.writeln('- Injury: ${injuries.join(', ')}');
  }
  if (profile.cautionMuscles.isNotEmpty) {
    b.writeln('- Go easy on (near the injury): '
        '${(profile.cautionMuscles.toList()..sort()).join(', ')}');
  }
  if (focusMuscles.isNotEmpty) {
    b.writeln('- Wants to bring up: ${focusMuscles.join(', ')}');
  }
}
