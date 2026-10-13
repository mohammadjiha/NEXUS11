import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../auth/data/auth_repository.dart';
import '../../profile/data/body_data.dart';
import '../../profile/providers/body_metrics_provider.dart';
import 'coach_plan_provider.dart';
import 'exercise_prefs_provider.dart';
import 'health_screen_provider.dart';
import 'split_setup_provider.dart';

/// The plan questionnaire — «ملفي التدريبي» — as ONE thing.
///
/// What the plan is computed from used to be asked in two places that did
/// not know about each other: the body data (a sheet that popped up on the
/// home screen every time the app opened while something was missing) and
/// the training profile (a card on the workout tab). This file says, from
/// the data already saved, how complete the questionnaire is — and every
/// place that shows it (the setup wizard, the one-time invitation, the home
/// card, the profile section, the plan screen) reads it from here.
///
/// Nothing new is stored. The answers stay where they were; "last updated"
/// is bodyConfirmedAt (what the coach already sees as «أكّد قبل X يوم»), or
/// the health-check time for someone who answered before that existed.
///
/// When it asks again — not on every open:
///   • something the plan needs is missing (a new question counts: an old
///     player is asked only for what they have not answered);
///   • a sore area was reported (weekly check-in or the pain button) after
///     the last update while the health check still says "no injury";
///   • [kBodyReconfirmDays] since the last update — a card, never a popup.
/// The weekly check-in stays its own short thing (weekly_review_provider).
enum QItem { height, weight, gender, birth, goal, years, sleep, days, health }

/// The body facts, filled in from the profile (BodyDataSheet).
const kQBodyItems = {QItem.height, QItem.weight, QItem.gender, QItem.birth};

/// Asked before any plan — the setup wizard does not go on without them.
const kQBasicItems = {...kQBodyItems, QItem.goal};

String qItemLabel(QItem i) => switch (i) {
      QItem.height => L.t('Height', 'الطول'),
      QItem.weight => L.t('Weight', 'الوزن'),
      QItem.gender => L.t('Gender', 'الجنس'),
      QItem.birth => L.t('Birth date', 'تاريخ الميلاد'),
      QItem.goal => L.t('Goal', 'الهدف'),
      QItem.years => L.t('Training time', 'مدة التمرين'),
      QItem.sleep => L.t('Sleep', 'النوم'),
      QItem.days => L.t('Free days', 'أيامك الفاضية'),
      QItem.health => L.t('Health check', 'الفحص الصحي'),
    };

enum QReview {
  none,

  /// [kBodyReconfirmDays] since the last update.
  due,

  /// A sore area reported after the last update.
  pain,
}

class PlanQuestionnaire {
  const PlanQuestionnaire({
    required this.loaded,
    required this.hasPlan,
    required this.coachPlan,
    required this.missing,
    required this.updatedAt,
    required this.review,
    this.painArea = '',
  });

  /// Everything it is computed from has arrived.
  final bool loaded;

  /// The player has a plan — their own (setup finished) or their coach's.
  /// Without one the setup wizard asks the whole questionnaire before the
  /// first plan, so nothing else needs to ask.
  final bool hasPlan;

  /// On the coach's plan: only the body data is asked — the training
  /// questions (sleep, free days, health check) feed the automatic plan.
  final bool coachPlan;

  /// What is still unanswered, in the order it is asked.
  final List<QItem> missing;

  /// When the player last went through it.
  final DateTime? updatedAt;

  final QReview review;

  /// The sore area, in words, when [review] is [QReview.pain].
  final String painArea;

  bool get complete => missing.isEmpty;
  bool get basicsMissing => missing.any(kQBasicItems.contains);
  bool get bodyMissing => missing.any(kQBodyItems.contains);

  /// Something to ask or to look at again.
  bool get needsAttention => !complete || review != QReview.none;

  String get missingText =>
      missing.map(qItemLabel).join(L.isAr ? '، ' : ', ');

  static const loading = PlanQuestionnaire(
    loaded: false,
    hasPlan: false,
    coachPlan: false,
    missing: [],
    updatedAt: null,
    review: QReview.none,
  );
}

/// «آخر تحديث: قبل 12 يوم» — for the player.
String questionnaireUpdatedText(DateTime? at) {
  if (at == null) return L.t('Not saved yet', 'لسا ما انحفظ');
  final d = DateTime.now().difference(at).inDays;
  if (d <= 0) return L.t('Updated today', 'آخر تحديث: اليوم');
  if (d == 1) return L.t('Updated yesterday', 'آخر تحديث: مبارح');
  return L.t('Updated $d days ago', 'آخر تحديث: قبل $d يوم');
}

DateTime? _latest(Iterable<DateTime?> ts) {
  DateTime? best;
  for (final t in ts) {
    if (t != null && (best == null || t.isAfter(best))) best = t;
  }
  return best;
}

final planQuestionnaireProvider = Provider<PlanQuestionnaire>((ref) {
  final bodyA = ref.watch(bodyMetricsProvider);
  final setupA = ref.watch(splitSetupDataProvider);
  final statusA = ref.watch(splitSetupStatusProvider);
  final prefsA = ref.watch(planSourceProvider);
  final healthA = ref.watch(healthScreenProvider);
  final userA = ref.watch(currentUserModelProvider);
  final painA = ref.watch(exercisePrefsProvider);

  // Waiting only while a first value is on its way; a read that failed
  // counts as empty rather than holding every screen on a spinner.
  bool waiting(AsyncValue<Object?> a) => a.isLoading && !a.hasValue;
  if ([bodyA, setupA, statusA, prefsA, healthA, userA].any(waiting)) {
    return PlanQuestionnaire.loading;
  }

  final body = bodyA.asData?.value ?? const BodyMetrics();
  final setup = setupA.asData?.value ?? SplitSetupData();
  final setupDone = statusA.asData?.value ?? false;
  final coach = prefsA.asData?.value.isCoach ?? false;
  final health = healthA.asData?.value ?? HealthScreen.empty;
  final user = userA.asData?.value;

  // A value on either copy counts (the sign-in reconcile copies it across),
  // the same way the staff lists read it.
  final height = body.height > 0 ? body.height : (user?.height ?? 0);
  final weight = body.weight > 0 ? body.weight : (user?.weight ?? 0);
  final gender = canonicalGender(body.gender).isNotEmpty
      ? body.gender
      : (user?.gender ?? '');
  final goal = canonicalBodyGoal(body.goal).isNotEmpty
      ? body.goal
      : (user?.goal ?? '');
  final hasBirth = body.dateOfBirth.trim().isNotEmpty ||
      body.age > 0 ||
      user?.dateOfBirth != null;

  final missing = <QItem>[
    if (height <= 0) QItem.height,
    if (weight <= 0) QItem.weight,
    if (canonicalGender(gender).isEmpty) QItem.gender,
    if (!hasBirth) QItem.birth,
    if (canonicalBodyGoal(goal).isEmpty) QItem.goal,
    if (!coach) ...[
      if (setup.yearsTraining < 0) QItem.years,
      if (setup.sleepBucket < 0) QItem.sleep,
      if (setup.availableDays.isEmpty) QItem.days,
      if (!HealthScreen.questions.every(health.answers.containsKey))
        QItem.health,
    ],
  ];

  final updatedAt = _latest([
    body.confirmedAt,
    user?.bodyConfirmedAt,
    // Answered before "last updated" was kept: the health check is the
    // closest thing to it.
    health.at,
  ]);

  var review = QReview.none;
  var painArea = '';
  if (missing.isEmpty) {
    final now = DateTime.now();
    final prefs = painA.asData?.value ?? ExercisePrefs.empty;
    // A sore area being rested, reported after the last update, while the
    // health check still says "no current injury": ask to look at it again.
    if (!coach && health.answers['injury'] != true) {
      for (final e in prefs.avoidUntil.entries) {
        if (!e.value.isAfter(now)) continue;
        final reported =
            e.value.subtract(const Duration(days: kAvoidRegionDays));
        if (updatedAt != null && !reported.isAfter(updatedAt)) continue;
        final r = painRegionById(e.key);
        if (r == null) continue;
        review = QReview.pain;
        painArea = L.isAr ? r.ar : r.en;
        break;
      }
    }
    if (review == QReview.none &&
        updatedAt != null &&
        now.difference(updatedAt).inDays >= kBodyReconfirmDays) {
      review = QReview.due;
    }
  }

  return PlanQuestionnaire(
    loaded: true,
    hasPlan: coach || setupDone,
    coachPlan: coach,
    missing: missing,
    updatedAt: updatedAt,
    review: review,
    painArea: painArea,
  );
});
