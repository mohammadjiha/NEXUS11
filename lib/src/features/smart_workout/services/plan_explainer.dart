import '../../../../core/localization/app_localizations.dart';
import '../models/routine_model.dart';

/// «ليش هيك؟» — why the plan looks the way it does, in a few short lines,
/// from the same facts the engine built it from.
///
/// It replaces a sentence the plan screen used to show every player in
/// English whatever their goal — "Your split is optimized for fat loss…".
/// Every line here is about THIS plan: nothing is said that the plan does not
/// actually do, because each line is derived from the plan or from the inputs
/// the engine read. Pure Dart (L.t only) — see
/// test/unit/utils/plan_explainer_test.dart.
class PlanFacts {
  const PlanFacts({
    required this.days,
    required this.split,
    required this.goal,
    required this.level,
    this.weeklyHits = const {},
    this.sessionMinutes = 0,
    this.exercisesPerDay = 0,
    this.reps = '',
    this.restSeconds = 0,
    this.place = 'gym',
    this.homeEquipment = const [],
    this.injuries = const [],
    this.painMovements = const [],
    this.focusMuscles = const [],
    this.lowRecovery = false,
    this.excludedCount = 0,
    this.introWeek = false,
  });

  final int days;

  /// The split id (fb, ul, ppl, ppl_ul, bro_split, advanced, custom…).
  final String split;

  /// TrainingProfile.normalizedGoal.
  final String goal;
  final String level;

  /// Main muscle → sessions a week (WorkoutPlanEngine.weeklyHitsForSplit).
  final Map<String, int> weeklyHits;
  final int sessionMinutes;

  /// The plan's own average.
  final int exercisesPerDay;

  /// The plan's most common rep range and rest.
  final String reps;
  final int restSeconds;
  final String place;
  final List<String> homeEquipment;

  /// Labels, already in the reader's language.
  final List<String> injuries;
  final List<String> painMovements;
  final List<String> focusMuscles;
  final bool lowRecovery;
  final int excludedCount;
  final bool introWeek;
}

const _muscleAr = {
  'Chest': 'الصدر', 'Back': 'الظهر', 'Shoulders': 'الأكتاف', 'Legs': 'الأرجل',
  'Biceps': 'البايسبس', 'Triceps': 'الترايسبس',
};

const _splitAr = {
  'fb': 'كامل الجسم بكل حصة',
  'ul': 'علوي / سفلي',
  'ppl': 'دفع / سحب / أرجل',
  'ppl_ul': 'دفع / سحب / أرجل + علوي / سفلي',
  'ul_ppl': 'علوي / سفلي + دفع / سحب / أرجل',
  'bro_split': 'عضلة لكل يوم',
  'advanced': 'تقسيم متقدم',
  'custom': 'تقسيمتك انت',
};

const _splitEn = {
  'fb': 'full body every session',
  'ul': 'upper / lower',
  'ppl': 'push / pull / legs',
  'ppl_ul': 'push / pull / legs + upper / lower',
  'ul_ppl': 'upper / lower + push / pull / legs',
  'bro_split': 'one muscle a day',
  'advanced': 'an advanced split',
  'custom': 'your own split',
};

const _kitAr = {
  'dumbbells': 'دمبل', 'bands': 'حبال مطاطية', 'kettlebell': 'كيتل بل',
  'barbell': 'بار', 'bench': 'بنش', 'pullup_bar': 'عقلة',
};

String _times(int n) => switch (n) {
      1 => L.t('once', 'مرة'),
      2 => L.t('twice', 'مرتين'),
      _ => L.t('$n times', '$n مرات'),
    };

String _join(List<String> parts) => parts.length <= 1
    ? parts.join()
    : '${parts.sublist(0, parts.length - 1).join(L.isAr ? '، ' : ', ')}'
        '${L.t(' and ', ' و')}${parts.last}';

/// "The app chooses for you" resolved to the split it actually builds —
/// the same choice as WorkoutPlanEngine._categoryMapping.
String resolvedSplit(String split, int days) {
  if (split != 'ai_decide' && split != 'ai') return split;
  if (days <= 3) return 'fb';
  if (days == 4) return 'ul';
  if (days == 5) return 'ul_ppl';
  return 'ppl';
}

/// The lines, most important first.
List<String> planReasons(PlanFacts f) {
  final out = <String>[];

  // The split, and what it means for each muscle.
  final splitName = (L.isAr ? _splitAr : _splitEn)[f.split];
  final hits = {
    for (final e in f.weeklyHits.entries)
      if (e.value > 0) e.key: e.value,
  };
  if (splitName != null && f.days > 0) {
    var line = L.t(
      'You chose ${f.days} days, so the week is $splitName',
      'اخترت ${f.days} أيام، فقسمنا الأسبوع $splitName',
    );
    if (hits.isNotEmpty) {
      final counts = hits.values.toSet();
      if (counts.length == 1) {
        line += L.t(
          ': every main muscle trains ${_times(counts.first)} a week.',
          ': كل عضلة رئيسية بتتمرّن ${_times(counts.first)} بالأسبوع.',
        );
      } else {
        // Say it by count: "legs twice, chest and back once".
        final byCount = <int, List<String>>{};
        hits.forEach((m, n) =>
            byCount.putIfAbsent(n, () => []).add(L.isAr ? (_muscleAr[m] ?? m) : m));
        final keys = byCount.keys.toList()..sort((a, b) => b.compareTo(a));
        line += ': ${_join([
          for (final k in keys) '${_join(byCount[k]!)} ${_times(k)}',
        ])} ${L.t('a week.', 'بالأسبوع.')}';
      }
    } else {
      line += '.';
    }
    out.add(line);
  }

  // Session length → exercises a day.
  if (f.exercisesPerDay > 0) {
    out.add(f.sessionMinutes > 0
        ? L.t(
            'A ${f.sessionMinutes}-minute session fits about ${f.exercisesPerDay} exercises a day — the big lifts first.',
            'وقت الحصة ${f.sessionMinutes} دقيقة، فحطّينا حوالي ${f.exercisesPerDay} تمارين باليوم — الكبيرة أول.',
          )
        : L.t(
            'No session length set: about ${f.exercisesPerDay} exercises a day, the usual for your level.',
            'ما حدّدت وقت للحصة: حوالي ${f.exercisesPerDay} تمارين باليوم، المعتاد لمستواك.',
          ));
  }

  // Goal → reps and rest, from the plan itself.
  final goalName = switch (f.goal) {
    'fat_loss' => L.t('losing fat', 'تنزيل دهون'),
    'muscle_gain' => L.t('building muscle', 'بناء عضل'),
    'strength' => L.t('strength', 'القوة'),
    'power' => L.t('power', 'القدرة الانفجارية'),
    'maintain' => L.t('keeping your shape', 'المحافظة على شكلك'),
    'recomp' => L.t('fitness', 'اللياقة'),
    _ => '',
  };
  if (goalName.isNotEmpty && f.reps.isNotEmpty) {
    out.add(L.t(
      'Your goal is $goalName: ${f.reps} reps${f.restSeconds > 0 ? ' with ${f.restSeconds} s rest' : ''}.',
      'هدفك $goalName: تكرارات \u2066${f.reps}\u2069${f.restSeconds > 0 ? ' وراحة ${f.restSeconds} ثانية' : ''}.',
    ));
  }

  // Level.
  final levelLine = switch (f.level) {
    'beginner' => L.t(
        'Beginner: exercises that are easy to learn, and weights that go up steadily.',
        'مستواك مبتدئ: تمارين سهلة التعلّم، والأوزان بتزيد تدريجياً.'),
    'intermediate' => L.t(
        'Intermediate: more volume, and the main lifts change between blocks.',
        'مستواك متوسط: حجم تمرين أكبر، والتمارين الأساسية بتتبدّل بين الدورات.'),
    'advanced' => L.t(
        'Advanced: heavier blocks take turns with muscle blocks.',
        'مستواك متقدم: دورات قوة بتتناوب مع دورات تضخيم.'),
    _ => '',
  };
  if (levelLine.isNotEmpty) out.add(levelLine);

  // Where they train.
  if (f.place == 'home') {
    final kit = [
      for (final k in f.homeEquipment) L.isAr ? (_kitAr[k] ?? k) : k,
    ];
    out.add(kit.isEmpty
        ? L.t('You train at home with no equipment: bodyweight exercises only.',
            'بتتمرّن بالبيت بدون أدوات: تمارين بوزن جسمك بس.')
        : L.t('You train at home with ${_join(kit)}: every exercise works with these.',
            'بتتمرّن بالبيت ومعك ${_join(kit)}: كل التمارين بتنعمل فيها.'));
  }

  // Health.
  if (f.injuries.isNotEmpty) {
    out.add(L.t(
      'Because of ${_join(f.injuries)}: the movements that load it are out, the muscles around it train lighter, and those sessions open with a gentle rehab exercise.',
      'بسبب ${_join(f.injuries)}: شلنا الحركات اللي بتضغط عليها، وخفّفنا العضلات اللي حواليها، وهالحصص بتبلّش بتمرين تأهيل خفيف.',
    ));
  }
  if (f.painMovements.isNotEmpty) {
    out.add(L.t(
      'You said ${_join(f.painMovements)} hurts: no exercise in the plan uses it.',
      'قلت إنه ${_join(f.painMovements)} بتوجعك: ولا تمرين بالخطة فيه هالحركة.',
    ));
  }

  if (f.focusMuscles.isNotEmpty) {
    out.add(L.t(
      '${_join(f.focusMuscles)}: an extra exercise and set, as you asked.',
      '${_join(f.focusMuscles)}: تمرين وجولة زيادة، لأنك بدك تركّز عليها.',
    ));
  }
  if (f.lowRecovery) {
    out.add(L.t(
      'Short sleep or a hard week: one exercise fewer a day until you recover.',
      'نومك قليل أو أسبوعك كان صعب: تمرين أقل باليوم لحد ما ترتاح.',
    ));
  }
  if (f.excludedCount > 0) {
    out.add(L.t(
      '${f.excludedCount} exercises you took out stay out.',
      '${f.excludedCount} تمارين شلتها انت ما رح تطلعلك.',
    ));
  }
  if (f.introWeek) {
    out.add(L.t(
      'Week one is a getting-to-know week: easy weights, and you log how many reps you had left. After it, your weights come from what you actually did.',
      'أول أسبوع «أسبوع تعرّف»: أوزان مريحة وبتسجّل كم تكرار كان ضايلك. بعده بنحسب أوزانك من أدائك الحقيقي.',
    ));
  }
  return out;
}

/// About how long [r] takes: each set 40 s of work plus its rest, a minute
/// to move between exercises, five to warm up — the same arithmetic the
/// engine sizes a session with (WorkoutPlanEngine.exercisesForMinutes).
int routineMinutes(RoutineModel r) {
  var s = 5 * 60.0;
  for (final e in r.exercises) {
    s += e.sets * (40 + e.restTime) + 60;
  }
  return (s / 60).round();
}

/// The most common value in [values], or null.
T? mostCommon<T>(Iterable<T> values) {
  final counts = <T, int>{};
  for (final v in values) {
    counts[v] = (counts[v] ?? 0) + 1;
  }
  T? best;
  var n = 0;
  counts.forEach((k, c) {
    if (c > n) {
      best = k;
      n = c;
    }
  });
  return best;
}

// ── What a profile edit changes in the plan ──────────────────────────────────

/// The inputs a profile edit can change that the plan is built from.
class PlanInputs {
  const PlanInputs({
    this.place = 'gym',
    this.kit = const {},
    this.goal = '',
    this.goalLabel = '',
    this.years = -1,
    this.sleepShort = false,
    this.freeDays = const {},
    this.injuries = const {},
    this.injuryLabels = const {},
    this.painMovements = const {},
    this.holds = false,
  });

  final String place;
  final Set<String> kit;

  /// Canonical goal, and its label in the reader's language.
  final String goal;
  final String goalLabel;
  final int years;
  final bool sleepShort;
  final Set<String> freeDays;

  /// Known injury ids → their labels.
  final Set<String> injuries;
  final Map<String, String> injuryLabels;
  final Set<String> painMovements;

  /// The automatic plan waits for the coach (HealthScreen.holds).
  final bool holds;
}

bool _sameSet<T>(Set<T> a, Set<T> b) =>
    a.length == b.length && a.containsAll(b);

/// What changed between [before] and [after], as lines for the player —
/// empty when nothing the plan reads changed.
List<String> planChangeNotes(PlanInputs before, PlanInputs after) {
  final out = <String>[];
  if (before.place != after.place) {
    out.add(after.place == 'home'
        ? L.t('Training at home now: your exercises change to what your equipment allows.',
            'صرت تتمرّن بالبيت: تمارينك رح تتبدّل حسب أدواتك.')
        : L.t('Back at the gym: the full exercise library is back.',
            'رجعت للنادي: رجعت كل التمارين.'));
  } else if (after.place == 'home' && !_sameSet(before.kit, after.kit)) {
    out.add(L.t('Your equipment changed: the exercises follow it.',
        'أدواتك تغيّرت: التمارين رح تتبدّل حسبها.'));
  }
  if (before.goal != after.goal && after.goal.isNotEmpty) {
    out.add(L.t('Your goal is now ${after.goalLabel}: reps and rest change to suit it.',
        'هدفك صار ${after.goalLabel}: التكرارات والراحة رح تتعدّل حسبه.'));
  }
  if (before.years != after.years && after.years >= 0) {
    out.add(L.t('Your training time changed: the level of exercises and sets follows it.',
        'مدة تمرينك تغيّرت: مستوى التمارين وعدد الجولات رح يمشوا حسبها.'));
  }
  if (before.sleepShort != after.sleepShort) {
    out.add(after.sleepShort
        ? L.t('Short sleep: one exercise fewer a day until you sleep more.',
            'نومك قليل: تمرين أقل باليوم لحد ما يتحسّن نومك.')
        : L.t('Enough sleep: the full number of exercises is back.',
            'نومك صار كافي: رجع العدد الكامل للتمارين.'));
  }
  if (!_sameSet(before.freeDays, after.freeDays) && after.freeDays.isNotEmpty) {
    out.add(L.t('Your free days changed: your reminders and week follow them.',
        'أيامك الفاضية تغيّرت: التذكيرات وأسبوعك رح يمشوا عليها.'));
  }
  final added = after.injuries.difference(before.injuries);
  final healed = before.injuries.difference(after.injuries);
  if (added.isNotEmpty) {
    out.add(L.t(
      'New: ${_join([for (final i in added) after.injuryLabels[i] ?? i])} — the movements that load it leave your plan.',
      'جديد: ${_join([for (final i in added) after.injuryLabels[i] ?? i])} — الحركات اللي بتضغط عليها رح تطلع من خطتك.',
    ));
  }
  if (healed.isNotEmpty) {
    out.add(L.t(
      'Healed: ${_join([for (final i in healed) before.injuryLabels[i] ?? i])} — its movements come back gradually once a specialist has checked it (a lighter start, no increase for two weeks).',
      'طابت: ${_join([for (final i in healed) before.injuryLabels[i] ?? i])} — حركاتها بترجع بالتدريج بعد فحص مختص (بداية أخف، وبلا زيادة لأسبوعين).',
    ));
  }
  if (!_sameSet(before.painMovements, after.painMovements)) {
    out.add(L.t('The movements that hurt changed: the plan avoids the new ones.',
        'الحركات اللي بتوجعك تغيّرت: الخطة رح تتجنّب الجديدة.'));
  }
  if (after.holds && !before.holds) {
    out.add(L.t('Your automatic plan waits for your coach to review your answers.',
        'خطتك التلقائية رح تستنى مدربك يراجع أجوبتك.'));
  }
  return out;
}
