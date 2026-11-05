import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gym/data/exercises_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../../profile/data/body_data.dart';
import '../../../profile/presentation/widgets/body_data_sheet.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../models/injury_catalog.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/health_screen_provider.dart';
import '../../providers/plan_questionnaire_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../services/plan_explainer.dart';

/// The health-check question [id] in words (HealthScreen.questions).
String healthQuestionText(String id) {
  return switch (id) {
    'heart' => L.t(
        'Has a doctor said you have a heart or blood-pressure condition, or that you should only exercise under supervision?',
        'حكالك دكتور إنه عندك مشكلة بالقلب أو الضغط، أو إنك لازم تتمرن بس تحت إشراف؟',
      ),
    'symptoms' => L.t(
        'Do you get chest pain, dizziness or lose your balance during effort?',
        'بتحس بألم بالصدر أو دوخة أو بتفقد توازنك وقت المجهود؟',
      ),
    'injury' => L.t(
        'Do you have a current injury, or surgery in the last 6 months (joint, back, muscle)?',
        'عندك إصابة حالية أو عملية بآخر 6 شهور (مفصل، ظهر، عضلة)؟',
      ),
    'meds' => L.t(
        'Do you take regular medication for the heart, blood pressure or diabetes?',
        'بتاخد دوا بشكل دائم للقلب أو الضغط أو السكري؟',
      ),
    'other' => L.t(
        'Any other condition your coach should know about (pregnancy, chronic illness)?',
        'في حالة صحية ثانية لازم مدربك يعرفها (حمل، مرض مزمن)؟',
      ),
    _ => id,
  };
}

/// The training profile: how long they've trained, how they sleep, where they
/// train and with what, which days they're free, what they like and don't,
/// and the short health check. Every answer is saved the moment it's given —
/// the same as the rest of the setup — so this works as a wizard step and as
/// a screen on its own.
///
/// What each answer changes is listed on SplitSetupData (the training-profile
/// fields) and HealthScreen.
class TrainingProfileForm extends ConsumerStatefulWidget {
  const TrainingProfileForm({
    super.key,
    this.keepPlanDays = false,
    this.onlyMissing = false,
    this.onChanged,
  });

  /// Outside the setup wizard the plan already has its number of days, so
  /// fewer free days than that can't be picked here (the number is changed
  /// from the plan settings).
  final bool keepPlanDays;

  /// Only the questions still unanswered when the form opened — for a
  /// player who already answered part of it (plan_questionnaire_provider).
  /// Fixed at opening, so a question does not vanish under the finger the
  /// moment it is answered.
  final bool onlyMissing;

  /// Something was saved.
  final VoidCallback? onChanged;

  @override
  ConsumerState<TrainingProfileForm> createState() =>
      _TrainingProfileFormState();
}

class _TrainingProfileFormState extends ConsumerState<TrainingProfileForm> {
  static const _week = ['SAT', 'SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI'];

  // Local copies, so a tap shows at once; every change is saved straight away.
  int? _years;
  int? _sleep;
  String? _place;
  Set<String>? _kit;
  Set<String>? _days;
  List<String>? _liked;
  Map<String, bool>? _health;

  /// Which injury (kInjuryTypes ids / kInjuryOtherArea).
  List<String>? _areas;

  /// «أي حركة بتوجعك؟» (kPainMovements ids).
  List<String>? _moves;
  String? _daysNote;
  String? _goal;

  /// [TrainingProfileForm.onlyMissing]: what was missing when it opened.
  Set<QItem>? _only;

  bool _shows(QItem i) => !widget.onlyMissing || (_only?.contains(i) ?? false);

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  SplitSetupData get _setup =>
      ref.read(splitSetupDataProvider).value ?? SplitSetupData();

  /// The goal is the body data's — the same field the profile, the coach
  /// and the admin edit — so a change here shows everywhere.
  Future<void> _setGoal(String v) async {
    setState(() => _goal = v);
    try {
      await ref.read(bodyMetricsProvider.notifier).updateMetrics(goal: v);
    } catch (e, st) {
      reportSilentError(e, st, 'workout.trainingProfile.saveGoal');
    }
    widget.onChanged?.call();
    if (_setup.trainingGoal.isNotEmpty) _save();
  }

  void _save() {
    widget.onChanged?.call();
    final s = _setup;
    ref.read(splitSetupDataProvider.notifier).saveTrainingProfile(
          yearsTraining: _years ?? s.yearsTraining,
          sleepBucket: _sleep ?? s.sleepBucket,
          trainingPlace: _place ?? s.trainingPlace,
          homeEquipment: (_kit ?? s.homeEquipment.toSet()).toList(),
          availableDays: [
            for (final d in _week)
              if (_savableDays(s).contains(d)) d,
          ],
          preferredExercises: _liked ?? s.preferredExercises,
          // The goal no longer lives here — it is the one goal on the body
          // data (see _setGoal). Cleared so an old separate pick cannot
          // override what the coach and the player both see.
          trainingGoal: '',
        );
  }

  /// Outside the setup wizard the plan already has its number of days: the
  /// days picked here are the plan's days, exactly that many. A pick still
  /// short of the number is not saved (saving fewer would quietly cut the
  /// plan down to fewer sessions); what was saved before stays.
  Set<String> _savableDays(SplitSetupData s) {
    final picked = _days;
    if (picked == null) return s.availableDays.toSet();
    if (widget.keepPlanDays && picked.length != s.daysPerWeek) {
      return s.availableDays.toSet();
    }
    return picked;
  }

  /// What the day chips show outside the wizard: the plan's own days when
  /// the saved free days are a different number (players who ticked every
  /// day before this), nothing when none were saved yet.
  Set<String> _planDaysShown(SplitSetupData s) {
    if (s.availableDays.isEmpty) return <String>{};
    if (s.availableDays.length == s.daysPerWeek) return s.availableDays.toSet();
    final t = s.trainingDays.toSet();
    return t.length == s.daysPerWeek ? t : <String>{};
  }

  Future<void> _saveHealth(
    Map<String, bool> answers,
    List<String> areas,
    List<String> moves,
  ) async {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return;
    try {
      // What was saved before, so an injury that is gone now is recorded
      // as healed (its movements come back gradually).
      await ref.read(healthScreenRepositoryProvider).saveAnswers(
            uid,
            answers,
            injuryAreas: areas,
            painMovements: moves,
            previous: ref.read(healthScreenProvider).asData?.value,
          );
      widget.onChanged?.call();
    } catch (_) {
      // The next answer tries again; nothing else depends on this write.
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final years = _years ?? setup.yearsTraining;
    final sleep = _sleep ?? setup.sleepBucket;
    final place = _place ?? setup.trainingPlace;
    final kit = _kit ?? setup.homeEquipment.toSet();
    final days = _days ??
        (widget.keepPlanDays
            ? _planDaysShown(setup)
            : setup.availableDays.toSet());
    final liked = _liked ?? setup.preferredExercises;
    // The one goal (body_data.dart) — an old separate training goal, if
    // the player had picked one here, until it is folded in.
    final goal = _goal ??
        canonicalBodyGoal(setup.trainingGoal.isNotEmpty
            ? setup.trainingGoal
            : ref.watch(bodyMetricsProvider).asData?.value.goal);
    final health = _health ??
        ref.watch(healthScreenProvider).asData?.value.answers ??
        const <String, bool>{};
    final areas = _areas ??
        ref.watch(healthScreenProvider).asData?.value.injuryAreas ??
        const <String>[];
    final prefs =
        ref.watch(exercisePrefsProvider).asData?.value ?? ExercisePrefs.empty;
    final disliked = [
      for (final e in prefs.excluded.values)
        // «ما بحبه» from a workout is the same wish as un-liking it here.
        if (e.reason == ExcludeReason.manual ||
            e.reason == ExcludeReason.dislike)
          e.name,
    ];

    if (widget.onlyMissing && _only == null) {
      final q = ref.watch(planQuestionnaireProvider);
      if (!q.loaded) {
        return Padding(
          padding: EdgeInsets.symmetric(vertical: 6.h),
          child: const Center(
            child: CircularProgressIndicator(color: Hp.orange),
          ),
        );
      }
      _only = q.missing.toSet();
    }
    final onlyBody = (_only ?? const <QItem>{}).any(kQBodyItems.contains);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.onlyMissing || onlyBody) _bodySection(setup),
        if (widget.onlyMissing && (_only?.isEmpty ?? false))
          _section(
            L.t('Nothing missing', 'ما في شي ناقص'),
            L.t('Everything your plan needs is in.',
                'كل اللي بتحتاجه خطتك موجود.'),
            const SizedBox.shrink(),
          ),
        if (_shows(QItem.goal))
        _section(
          L.t('What do you train for?', 'شو هدفك من التمرين؟'),
          switch (goal) {
            'strength' => L.t(
                'Heavier on the main lifts, fewer reps, longer rests.',
                'أوزان أثقل على التمارين الأساسية، عدّات أقل وراحة أطول.'),
            'power' => L.t(
                'Fewer, faster reps that stop well before you slow down.',
                'عدّات أقل وأسرع، وبتوقف قبل ما تبطّئ بكثير.'),
            '' => L.t('Pick one — your coach sees the same goal.',
                'اختار واحد — مدربك بيشوف نفس الهدف.'),
            _ => L.t('Your plan\'s reps, rests and exercises follow it.',
                'العدّات والراحة والتمارين بخطتك بتمشي عليه.'),
          },
          _chips<String>(
            selected: goal,
            options: {for (final g in kBodyGoals) g: bodyGoalLabel(g)},
            onTap: _setGoal,
          ),
        ),
        if (_shows(QItem.years))
        _section(
          L.t('How long have you been training?', 'من قديش بتتمرن بانتظام؟'),
          L.t('Not the level — just the time.',
              'مش المستوى، بس المدة.'),
          _chips<int>(
            selected: years,
            options: {
              0: L.t('Under 6 months', 'أقل من 6 شهور'),
              1: L.t('6–12 months', '6–12 شهر'),
              2: L.t('1–3 years', '1–3 سنين'),
              3: L.t('3+ years', 'أكثر من 3 سنين'),
            },
            onTap: (v) {
              setState(() => _years = v);
              _save();
            },
          ),
        ),
        if (_shows(QItem.sleep))
        _section(
          L.t('How much do you usually sleep?', 'كم ساعة بتنام عادةً؟'),
          L.t('Short sleep → a slightly lighter plan until it improves.',
              'النوم القليل بيخلّي الخطة أخف شوي لحد ما يتحسّن.'),
          _chips<int>(
            selected: sleep,
            options: {
              0: L.t('Under 6 h', 'أقل من 6'),
              1: L.t('6–7 h', '6–7'),
              2: L.t('7–8 h', '7–8'),
              3: L.t('8 h+', 'أكثر من 8'),
            },
            onTap: (v) {
              setState(() => _sleep = v);
              _save();
            },
          ),
        ),
        // «الجدول الاحتياطي»: what a busy week still has room for.
        if (!widget.onlyMissing && setup.daysPerWeek > 1)
        _section(
          L.t('In a busy week, how many days can you still make?',
              'بأسبوع مشغول، أقل عدد أيام بتقدر تجي؟'),
          L.t(
            'When the week runs out of days, the app folds the key exercises into these — never two sessions a day.',
            'لما ما يضل أيام كفاية بالأسبوع، التطبيق بيجمع أهم التمارين بهالأيام — بدون حصتين بيوم.',
          ),
          _chips<int>(
            selected: setup.busyWeekDays == 0 ? null : setup.busyWeekDays,
            options: {
              for (var n = 1; n < setup.daysPerWeek; n++)
                n: L.t('$n ${n == 1 ? 'day' : 'days'}',
                    n == 1 ? 'يوم' : n == 2 ? 'يومين' : '$n أيام'),
            },
            onTap: (v) =>
                ref.read(splitSetupDataProvider.notifier).setBusyWeekDays(v),
          ),
        ),
        if (!widget.onlyMissing)
        _section(
          L.t('Where do you train?', 'وين بتتمرن؟'),
          L.t('At home we only pick what your kit allows.',
              'بالبيت بنختار بس التمارين اللي أدواتك بتسمح فيها.'),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _chips<String>(
                selected: place,
                options: {
                  'gym': L.t('Gym', 'بالنادي'),
                  'home': L.t('Home', 'بالبيت'),
                },
                onTap: (v) {
                  setState(() => _place = v);
                  _save();
                },
              ),
              if (place == 'home') ...[
                SizedBox(height: 1.4.h),
                Text(
                  L.t('What do you have? (bodyweight is always in)',
                      'شو عندك؟ (وزن الجسم دايماً موجود)'),
                  style: Hp.caption.copyWith(fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 0.8.h),
                _multi(
                  selected: kit,
                  options: {
                    'dumbbells': L.t('Dumbbells', 'دمبلز'),
                    'bands': L.t('Bands', 'أحبال مطاطية'),
                    'kettlebell': L.t('Kettlebell', 'كيتل بل'),
                    'barbell': L.t('Barbell & plates', 'بار وأوزان'),
                    'bench': L.t('Bench', 'بنش'),
                    'pullup_bar': L.t('Pull-up bar', 'عقلة'),
                  },
                  onToggle: (k) {
                    final next = {...kit};
                    if (!next.remove(k)) next.add(k);
                    setState(() => _kit = next);
                    _save();
                  },
                ),
              ],
            ],
          ),
        ),
        if (_shows(QItem.days))
        if (widget.keepPlanDays)
          // A plan already exists: its number of days is fixed here. The
          // player picks WHICH days — exactly that many — and the number
          // itself only changes by setting the plan up again.
          _section(
            L.t('Your training days', 'أيام تمرينك'),
            L.t(
              'Your plan is ${setup.daysPerWeek} days a week — pick which ${setup.daysPerWeek} days suit you.',
              'خطتك ${setup.daysPerWeek} أيام بالأسبوع — اختار أي ${setup.daysPerWeek} أيام بتناسبك.',
            ),
            _multi(
              selected: days,
              options: {for (final d in _week) d: _dayLabel(d)},
              onToggle: (d) {
                final need = setup.daysPerWeek;
                final next = {...days};
                if (!next.remove(d)) {
                  if (next.length >= need) {
                    setState(() => _daysNote = L.t(
                          'Your plan has $need days — remove one before picking another.',
                          'خطتك $need أيام — شيل يوم قبل ما تختار غيره.',
                        ));
                    return;
                  }
                  next.add(d);
                }
                setState(() {
                  _days = next;
                  _daysNote = null;
                });
                // Saved only once the number is right again.
                if (next.length == need) _save();
              },
            ),
            note: _daysNote ??
                (days.length < setup.daysPerWeek
                    ? L.t(
                        'Pick ${setup.daysPerWeek - days.length} more (${days.length} of ${setup.daysPerWeek}).',
                        'اختار ${setup.daysPerWeek - days.length} كمان (${days.length} من ${setup.daysPerWeek}).',
                      )
                    : null),
          )
        else
        _section(
          L.t('Which days are you free?', 'أي أيام بتكون فاضي فيها؟'),
          L.t(
            'Being free every day doesn\'t mean training every day — we spread '
                'your sessions across these and keep rest days between them.',
            'إنك فاضي كل الأيام ما بيعني تتمرن كل يوم. بنوزّع حصصك عليهم '
                'وبنخلّي أيام راحة بيناتهم.',
          ),
          _multi(
            selected: days,
            options: {for (final d in _week) d: _dayLabel(d)},
            onToggle: (d) {
              final next = {...days};
              if (!next.remove(d)) next.add(d);
              final min = widget.keepPlanDays ? setup.daysPerWeek : 0;
              if (next.length < min) {
                setState(() => _daysNote = L.t(
                      'Your plan has ${setup.daysPerWeek} days a week — keep at least that many free days, or change the number from the plan settings.',
                      'خطتك ${setup.daysPerWeek} أيام بالأسبوع، خلّي أيام فاضية بعددها على الأقل، أو غيّر العدد من إعدادات الخطة.',
                    ));
                return;
              }
              setState(() {
                _days = next;
                _daysNote = null;
              });
              _save();
            },
          ),
          note: _daysNote ??
              (days.length == 1
                  ? L.t('Pick at least two days.', 'اختار يومين على الأقل.')
                  : null),
        ),
        if (!widget.onlyMissing)
        _section(
          L.t('Exercises you like', 'تمارين بتحبها'),
          L.t('We put them in when they fit your plan.',
              'بنحطها بخطتك لما تناسبها.'),
          _exerciseList(
            names: liked,
            empty: L.t('None yet', 'ولا شي لسا'),
            onAdd: () async {
              final picked = await _pickExercises(
                context,
                title: L.t('Exercises you like', 'تمارين بتحبها'),
                initial: liked,
              );
              if (picked == null) return;
              setState(() => _liked = picked);
              _save();
            },
            onRemove: (n) {
              setState(() => _liked = [...liked]..remove(n));
              _save();
            },
          ),
        ),
        if (!widget.onlyMissing)
        _section(
          L.t('Exercises you don\'t want', 'تمارين ما بدك ياها'),
          L.t('They never come into your plan.',
              'ما بتنحط بخطتك أبداً.'),
          _exerciseList(
            names: disliked,
            empty: L.t('None', 'ولا شي'),
            onAdd: () async {
              final uid = ref.read(authStateProvider).asData?.value?.uid;
              if (uid == null) return;
              final picked = await _pickExercises(
                context,
                title: L.t('Exercises you don\'t want', 'تمارين ما بدك ياها'),
                initial: disliked,
              );
              if (picked == null) return;
              final repo = ref.read(exercisePrefsRepositoryProvider);
              for (final n in picked.where((n) => !disliked.contains(n))) {
                await repo.exclude(uid, n, reason: ExcludeReason.manual);
              }
              for (final n in disliked.where((n) => !picked.contains(n))) {
                await repo.restore(uid, n);
              }
              widget.onChanged?.call();
            },
            onRemove: (n) {
              final uid = ref.read(authStateProvider).asData?.value?.uid;
              if (uid == null) return;
              ref.read(exercisePrefsRepositoryProvider).restore(uid, n);
              widget.onChanged?.call();
            },
          ),
        ),
        if (_shows(QItem.health))
          _healthSection(
            health,
            areas,
            _moves ??
                ref.watch(healthScreenProvider).asData?.value.painMovements ??
                const [],
          ),
      ],
    );
  }

  // ── Body data ─────────────────────────────────────────────────────────────

  /// Height, weight, gender and age — filled in from the profile, so a
  /// player who gave them at sign-up (or whose coach entered them) is not
  /// asked again; «كمّل» only for what is not there. Edited in the same
  /// sheet the profile uses (both documents, the weight history).
  Widget _bodySection(SplitSetupData setup) {
    final m = ref.watch(bodyMetricsProvider).asData?.value ?? const BodyMetrics();
    final birth = DateTime.tryParse(m.dateOfBirth);
    int? age;
    if (birth != null) {
      final now = DateTime.now();
      age = now.year - birth.year;
      if (now.month < birth.month ||
          (now.month == birth.month && now.day < birth.day)) {
        age--;
      }
    } else if (m.age > 0) {
      age = m.age;
    }
    String n(double v) =>
        v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);
    final gender = canonicalGender(m.gender);
    final facts = <(String, String?)>[
      (L.t('Height', 'الطول'),
          m.height > 0 ? '${n(m.height)} ${L.t('cm', 'سم')}' : null),
      (L.t('Weight', 'الوزن'),
          m.weight > 0 ? '${n(m.weight)} ${L.t('kg', 'كغ')}' : null),
      (L.t('Gender', 'الجنس'),
          gender.isEmpty
              ? null
              : (gender == 'female' ? L.t('Female', 'أنثى') : L.t('Male', 'ذكر'))),
      (L.t('Age', 'العمر'),
          age == null || age <= 0 ? null : '$age ${L.t('yrs', 'سنة')}'),
    ];
    final anyMissing = facts.any((f) => f.$2 == null);

    return _section(
      L.t('Your basics', 'بياناتك الأساسية'),
      anyMissing
          ? L.t('What is already in your profile is filled in — add what is missing.',
              'اللي موجود بملفك انحط لحاله — كمّل الناقص بس.')
          : L.t('From your profile. Change them if something is different.',
              'من ملفك. عدّلها إذا في شي تغيّر.'),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: [
              for (final f in facts)
                Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: f.$2 == null ? Hp.orangeBg : Hp.fill,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${f.$1}: ${f.$2 ?? L.t('missing', 'ناقص')}',
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                      color: f.$2 == null ? Hp.orangeText : Hp.ink,
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: 1.4.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              final saved = await BodyDataSheet.show(
                context,
                levelHint: setup.experienceLevel,
              );
              if (saved) widget.onChanged?.call();
            },
            child: Container(
              padding: EdgeInsets.symmetric(vertical: 1.2.h),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: anyMissing ? Hp.orange : Hp.fill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                anyMissing
                    ? L.t('Add what is missing', 'كمّل الناقص')
                    : L.t('Edit', 'عدّل'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: anyMissing ? Hp.onOrange : Hp.inkSoft,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Health check ──────────────────────────────────────────────────────────

  /// The health check. A "yes" to the injury question asks WHICH injury
  /// (injury_catalog.dart, grouped by body area): a known one lets the
  /// automatic plan go on around it (and the coach is told); «إصابة ثانية»,
  /// or any medical "yes" (heart, chest pain / dizziness, regular medication,
  /// another condition), stops the automatic plan until the coach looks —
  /// see HealthScreen.holds.
  Widget _healthSection(
    Map<String, bool> answers,
    List<String> rawAreas,
    List<String> moves,
  ) {
    // Answers saved by the first version name a pain area ('knee'): shown,
    // and kept, as the injury it stands for.
    final areas = [
      for (final a in rawAreas) injuryById(a)?.id ?? a,
    ];
    final injury = (answers['injury'] ?? false);
    final holds = HealthScreen.holdsFor(
      answers,
      injury ? areas : const [],
      movements: injury ? moves : const [],
    );
    final anyYes = answers.values.any((v) => v);
    final needArea = injury && areas.isEmpty;
    // «إصابة ثانية»: the app knows nothing about it, so the movement that
    // hurts is what it trains around — without one the plan waits for the
    // coach.
    final other = injury && areas.contains(kInjuryOtherArea);
    final needMove = other && moves.isEmpty;
    final look = !holds &&
        ((answers['meds'] ?? false) || (other && moves.isNotEmpty));
    final picked = [
      for (final a in areas) ?injuryById(a),
    ];

    // Saved once every question has an answer — and, for an injury, once
    // its kind is picked — so a half-done screen never reads as "all clear".
    void saveIfComplete(Map<String, bool> a, List<String> ar, List<String> mv) {
      if (!HealthScreen.questions.every(a.containsKey)) return;
      if ((a['injury'] ?? false) && ar.isEmpty) return;
      _saveHealth(a, ar, mv);
    }

    void toggle(String k) {
      final next = [...areas];
      if (!next.remove(k)) next.add(k);
      setState(() => _areas = next);
      saveIfComplete(answers, next, moves);
    }

    void toggleMove(String k) {
      final next = [...moves];
      if (!next.remove(k)) next.add(k);
      setState(() => _moves = next);
      saveIfComplete(answers, areas, next);
    }

    return _section(
      L.t('Before we build your plan', 'قبل ما نبني خطتك'),
      L.t(
        'A quick health check. The app doesn\'t diagnose anything — an injury shapes your plan around it, and a "yes" on the heart, chest pain or another condition keeps your plan a draft until your coach reviews it.',
        'فحص صحي سريع. التطبيق ما بيشخّص شي — الإصابة بتنبني خطتك حواليها، و«نعم» للقلب أو ألم الصدر أو حالة صحية ثانية بتخلّي خطتك مسودة لحد ما يراجعها مدربك.',
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final id in HealthScreen.questions) ...[
            Text(healthQuestionText(id), style: Hp.body.copyWith(height: 1.45)),
            SizedBox(height: 0.8.h),
            _chips<bool>(
              selected: answers[id],
              options: {
                false: L.t('No', 'لا'),
                true: L.t('Yes', 'نعم'),
              },
              onTap: (v) {
                final next = {...answers, id: v};
                final nextAreas =
                    id == 'injury' && !v ? const <String>[] : areas;
                final nextMoves =
                    id == 'injury' && !v ? const <String>[] : moves;
                setState(() {
                  _health = next;
                  _areas = nextAreas;
                  _moves = nextMoves;
                });
                saveIfComplete(next, nextAreas, nextMoves);
              },
            ),
            if (id == 'injury' && injury) ...[
              SizedBox(height: 1.2.h),
              Text(
                L.t('Which injury? (pick all that apply)',
                    'شو الإصابة؟ (اختار كل اللي بينطبق)'),
                style: Hp.caption.copyWith(fontWeight: FontWeight.w800),
              ),
              for (final area in kInjuryAreas) ...[
                SizedBox(height: 1.1.h),
                Text(
                  _isAr ? area.ar : area.en,
                  style: Hp.caption.copyWith(color: Hp.inkSoft),
                ),
                SizedBox(height: 0.6.h),
                _multi(
                  selected: areas.toSet(),
                  options: {
                    for (final t in kInjuryTypes)
                      if (t.area == area.id) t.id: _isAr ? t.ar : t.en,
                  },
                  onToggle: toggle,
                ),
              ],
              SizedBox(height: 1.1.h),
              _multi(
                selected: areas.toSet(),
                options: {
                  kInjuryOtherArea: L.t('Another injury', 'إصابة ثانية'),
                },
                onToggle: toggle,
              ),
              if (needArea) ...[
                SizedBox(height: 0.8.h),
                Text(
                  L.t('Pick the injury, so the plan can work around it.',
                      'اختار الإصابة، عشان الخطة تمشي حواليها.'),
                  style: Hp.caption.copyWith(
                    color: Hp.warn,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              // The follow-up: which movement hurts. Optional for a known
              // injury (it narrows what is kept out further), needed for
              // «إصابة ثانية».
              if (!needArea) ...[
                SizedBox(height: 1.6.h),
                Text(
                  other
                      ? L.t('Which movement hurts? (needed for another injury)',
                          'أي حركة بتوجعك؟ (لازم للإصابة الثانية)')
                      : L.t('Which movement hurts? (optional)',
                          'أي حركة بتوجعك؟ (اختياري)'),
                  style: Hp.caption.copyWith(fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 0.6.h),
                _multi(
                  selected: moves.toSet(),
                  options: {
                    for (final m in kPainMovements) m.id: _isAr ? m.ar : m.en,
                  },
                  onToggle: toggleMove,
                ),
                if (needMove) ...[
                  SizedBox(height: 0.8.h),
                  Text(
                    L.t(
                      'Pick at least one, so the plan can keep going without it. Otherwise it waits for your coach.',
                      'اختار حركة وحدة على الأقل، عشان الخطة تكمّل بدونها. وإلا بتستنى مدربك.',
                    ),
                    style: Hp.caption.copyWith(
                      color: Hp.warn,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ],
            SizedBox(height: 1.6.h),
          ],
          if (anyYes && !needArea)
            Container(
              padding: EdgeInsets.all(3.5.w),
              decoration: BoxDecoration(
                color: holds ? Hp.warnBg : Hp.blueBg,
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppGlyph(
                    holds
                        ? PhosphorIconsDuotone.firstAidKit
                        : PhosphorIconsDuotone.bandaids,
                    color: holds ? Hp.warn : Hp.blueText,
                    size: 18.sp,
                  ),
                  SizedBox(width: 2.5.w),
                  Expanded(
                    child: Text(
                      holds
                          ? L.t(
                              'Your coach reviews this before the automatic plan runs — they get a notification now. Your coach can also build your plan by hand.',
                              'مدربك بيراجع جوابك قبل ما تشتغل الخطة التلقائية — وبيوصله تنبيه هلّق. ومدربك بيقدر يبنيلك خطتك بإيده.',
                            )
                          : look
                              ? L.t(
                                  "Your plan works right away${other ? ', without the movements you picked' : ''}, and your coach is asked to review it now. The app doesn't diagnose — if something hurts or worries you, see a specialist.",
                                  'خطتك بتشتغل هلّق${other ? ' بدون الحركات اللي اخترتها' : ''}، ومدربك بيوصله طلب يراجعها. التطبيق ما بيشخّص — إذا في شي بيوجعك أو مقلقك راجع مختص.',
                                )
                              : L.t(
                              'Your plan works around it: the movements that load it are out, the muscles around it train lighter on steadier machines, and a gentle rehab exercise opens those sessions. When it has healed, they come back gradually. Your coach is told too.${_tips(picked)}',
                              'خطتك بتمشي حوالين الإصابة: التمارين اللي بتضغط عليها طلعت، والعضلات اللي حواليها بتتمرّن أخف وعلى أجهزة أثبت، وبتبلّش هالجلسات بتمرين تأهيل خفيف. ولما تطيب بترجع التمارين بالتدريج. ومدربك بيوصله تنبيه كمان.${_tips(picked)}',
                            ),
                      style: Hp.caption.copyWith(
                        color: holds ? Hp.warn : Hp.blueText,
                        fontWeight: FontWeight.w700,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// The picked injuries' own advice, one line each.
  String _tips(List<InjuryType> picked) => [
        for (final t in picked) '\n• ${_isAr ? t.tipAr : t.tipEn}',
      ].join();

  // ── Pieces ────────────────────────────────────────────────────────────────

  String _dayLabel(String d) {
    const ar = {
      'SAT': 'السبت',
      'SUN': 'الأحد',
      'MON': 'الاثنين',
      'TUE': 'الثلاثاء',
      'WED': 'الأربعاء',
      'THU': 'الخميس',
      'FRI': 'الجمعة',
    };
    return _isAr ? ar[d]! : d;
  }

  Widget _section(String title, String sub, Widget child, {String? note}) {
    return Container(
      margin: EdgeInsets.fromLTRB(4.8.w, 0, 4.8.w, 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Hp.heading),
          SizedBox(height: 0.4.h),
          Text(sub, style: Hp.caption.copyWith(height: 1.45)),
          SizedBox(height: 1.4.h),
          child,
          if (note != null) ...[
            SizedBox(height: 1.h),
            Text(
              note,
              style: Hp.caption.copyWith(
                color: Hp.warn,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pill(String label, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(horizontal: 3.6.w, vertical: 1.1.h),
        decoration: BoxDecoration(
          color: on ? Hp.orange : Hp.fill,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5.sp,
            fontWeight: FontWeight.w800,
            color: on ? Hp.onOrange : Hp.inkSoft,
          ),
        ),
      ),
    );
  }

  Widget _chips<T>({
    required T? selected,
    required Map<T, String> options,
    required ValueChanged<T> onTap,
  }) {
    return Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        for (final e in options.entries)
          _pill(e.value, selected == e.key, () => onTap(e.key)),
      ],
    );
  }

  Widget _multi({
    required Set<String> selected,
    required Map<String, String> options,
    required ValueChanged<String> onToggle,
  }) {
    return Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        for (final e in options.entries)
          _pill(e.value, selected.contains(e.key), () => onToggle(e.key)),
      ],
    );
  }

  Widget _exerciseList({
    required List<String> names,
    required String empty,
    required VoidCallback onAdd,
    required ValueChanged<String> onRemove,
  }) {
    return Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        if (names.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 1.1.h),
            child: Text(empty, style: Hp.caption),
          ),
        for (final n in names)
          Container(
            padding: EdgeInsetsDirectional.fromSTEB(3.w, 0.8.h, 1.5.w, 0.8.h),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 55.w),
                  child: Text(
                    cleanExerciseName(n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.ink,
                    ),
                  ),
                ),
                SizedBox(width: 1.w),
                GestureDetector(
                  onTap: () => onRemove(n),
                  child: AppGlyph(PhosphorIconsDuotone.x, size: 15.sp, color: Hp.muted),
                ),
              ],
            ),
          ),
        GestureDetector(
          onTap: onAdd,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 0.9.h),
            decoration: BoxDecoration(
              color: Hp.orangeBg,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppGlyph(PhosphorIconsDuotone.plus, size: 15.sp, color: Hp.orangeText),
                SizedBox(width: 1.w),
                Text(
                  L.t('Add', 'أضف'),
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.orangeText,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<List<String>?> _pickExercises(
    BuildContext context, {
    required String title,
    required List<String> initial,
  }) {
    return showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ExercisePicker(title: title, initial: initial),
    );
  }
}

/// Search the library and tick exercises; returns the ticked names.
class _ExercisePicker extends ConsumerStatefulWidget {
  const _ExercisePicker({required this.title, required this.initial});

  final String title;
  final List<String> initial;

  @override
  ConsumerState<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends ConsumerState<_ExercisePicker> {
  late final Set<String> _picked = {...widget.initial};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final groups = ref.watch(allExercisesProvider).asData?.value ?? const [];
    final seen = <String>{};
    final all = <ExerciseModel>[
      for (final g in groups)
        for (final e in g.exercises)
          if (seen.add(e.name)) e,
    ];
    final List<ExerciseModel> list;
    if (_query.trim().isEmpty) {
      // Nothing typed: what's already ticked, so it can be unticked.
      list = [for (final e in all) if (_picked.contains(e.name)) e];
    } else {
      final scored = <(int, ExerciseModel)>[
        for (final e in all)
          if (e.searchScore(_query) case final s when s > 0) (s, e),
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      list = [for (final r in scored.take(40)) r.$2];
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => Padding(
        padding: EdgeInsets.fromLTRB(4.w, 1.6.h, 4.w, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(widget.title, style: Hp.title)),
                TextButton(
                  onPressed: () =>
                      Navigator.of(context).pop(_picked.toList()),
                  child: Text(
                    L.t('Done', 'تم'),
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.orangeText,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.h),
            TextField(
              autofocus: true,
              onChanged: (v) => debounceSetState(this, () => setState(() => _query = v)),
              decoration: InputDecoration(
                hintText: L.t('Search exercises', 'دوّر على تمرين'),
                prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass),
                filled: true,
                fillColor: Hp.fill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(99),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 1.h),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final e = list[i];
                  final on = _picked.contains(e.name);
                  return CheckboxListTile(
                    value: on,
                    activeColor: Hp.orange,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      e.localizedName(lang),
                      style: Hp.body.copyWith(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      e.localizedTargetMuscleGroup(lang),
                      style: Hp.caption,
                    ),
                    onChanged: (_) => setState(() {
                      if (!_picked.remove(e.name)) _picked.add(e.name);
                    }),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How «ملفي التدريبي» opens.
enum QuestionnaireMode {
  /// Everything, to change any answer.
  edit,

  /// Only what is still unanswered — the rest is kept, nobody starts over.
  missing,

  /// "Is this still right?" — after a month, or a sore area reported.
  review,
}

/// Opens «ملفي التدريبي». Returns true when the player finished it (saved
/// with nothing missing, or confirmed it is still right).
Future<bool> openPlanQuestionnaire(
  BuildContext context, {
  QuestionnaireMode mode = QuestionnaireMode.edit,
}) async {
  final r = await Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => TrainingProfileScreen(mode: mode)),
  );
  return r ?? false;
}

/// «ملفي التدريبي» — the plan questionnaire as a screen of its own: the
/// body basics, the goal, the training profile and the health check. For
/// players who set up before parts of it existed, and to change answers.
///
/// Every answer is saved the moment it is given (as in the setup wizard);
/// the button at the bottom stamps "last updated" — what the plan screen,
/// the profile and the coach show.
class TrainingProfileScreen extends ConsumerStatefulWidget {
  const TrainingProfileScreen({super.key, this.mode = QuestionnaireMode.edit});

  final QuestionnaireMode mode;

  @override
  ConsumerState<TrainingProfileScreen> createState() =>
      _TrainingProfileScreenState();
}

class _TrainingProfileScreenState extends ConsumerState<TrainingProfileScreen> {
  /// What the plan was built from when the screen opened, to say on the way
  /// out what an edit changes (planChangeNotes).
  late final PlanInputs _before;

  @override
  void initState() {
    super.initState();
    // Taken now, at opening — a lazy initialiser would first run on the way
    // out and compare the edit with itself.
    _before = _inputs();
  }

  PlanInputs _inputs() {
    final s = ref.read(splitSetupDataProvider).value ?? SplitSetupData();
    final h = ref.read(healthScreenProvider).asData?.value;
    final goal = canonicalBodyGoal(ref.read(bodyMetricsProvider).asData?.value.goal);
    final injuries = {...?h?.knownInjuryAreas.map((a) => injuryById(a)?.id ?? a)};
    return PlanInputs(
      place: s.trainingPlace,
      kit: s.homeEquipment.toSet(),
      goal: goal,
      goalLabel: bodyGoalLabel(goal),
      years: s.yearsTraining,
      sleepShort: s.sleepsShort,
      freeDays: s.availableDays.toSet(),
      injuries: injuries,
      injuryLabels: {
        for (final i in injuries) i: injuryLabel(i, ar: L.isAr),
      },
      painMovements: {...?h?.painMovementsNow},
      holds: h?.holds ?? false,
    );
  }

  bool _changed = false;
  bool _stamped = false;
  bool _saving = false;

  /// The questionnaire was complete at the last build — read in dispose,
  /// where providers can no longer be.
  bool _complete = false;

  Future<bool> _stamp() async {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return false;
    try {
      await markBodyDataConfirmed(uid);
      _stamped = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _finish() async {
    final q = ref.read(planQuestionnaireProvider);
    if (!q.complete) {
      AppSnackbar.show(
        context,
        L.t('Still missing: ${q.missingText}', 'لسا ناقص: ${q.missingText}'),
        type: SnackType.warning,
      );
      return;
    }
    setState(() => _saving = true);
    final ok = await _stamp();
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) {
      AppSnackbar.show(
        context,
        L.t('Couldn\'t save — try again.', 'ما انحفظت، جرّب كمان مرة.'),
        type: SnackType.error,
      );
      return;
    }
    // Say what the edit does to the plan — specifically, not "saved".
    final notes = planChangeNotes(_before, _inputs());
    final nav = Navigator.of(context);
    final rootCtx = nav.context;
    nav.pop(true);
    if (notes.isNotEmpty && rootCtx.mounted) {
      await showDialog<void>(
        context: rootCtx,
        builder: (c) => AlertDialog(
          title: Text(L.t('Your plan will update', 'جدولك رح يتحدّث')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final n in notes)
                Padding(
                  padding: EdgeInsets.only(bottom: 0.8.h),
                  child: Text('• $n', style: Hp.body.copyWith(height: 1.5)),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(L.t('OK', 'تمام')),
            ),
          ],
        ),
      );
      return;
    }
    if (!rootCtx.mounted) return;
    AppSnackbar.success(
      rootCtx,
      widget.mode == QuestionnaireMode.review
          ? L.t('Thanks — noted', 'تمام، انسجّلت')
          : L.t('Saved — nothing in your plan changes',
              'انحفظ — ما تغيّر شي بجدولك'),
    );
  }

  @override
  void dispose() {
    // Answers changed and nothing is missing, but the player left with the
    // back arrow: it is still an update.
    if (_changed && !_stamped && _complete) {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) markBodyDataConfirmed(uid).catchError((Object _) {});
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = ref.watch(planQuestionnaireProvider);
    _complete = q.loaded && q.complete;
    final mode = widget.mode;

    final (String headTitle, String headBody, Color fg, Color bg, DuoIcon icon) =
        switch (mode) {
      QuestionnaireMode.missing => (
          L.t('Only what is missing', 'بس الناقص'),
          L.t('What you already answered is kept — nobody starts over.',
              'اللي جاوبته محفوظ — ما رح نرجّعك من الأول.'),
          Hp.orangeText,
          Hp.orangeBg,
          PhosphorIconsDuotone.listChecks,
        ),
      QuestionnaireMode.review => q.review == QReview.pain
          ? (
              L.t('You reported pain', 'سجّلت ألم'),
              L.t(
                'In: ${q.painArea}. If it is an injury, answer the health check below so your coach looks first. If all is still right, tap the button.',
                'بـ${q.painArea}. إذا إصابة، جاوب الفحص الصحي تحت عشان مدربك يراجع أول. وإذا كله لسا صح، اضغط الزر.',
              ),
              Hp.warn,
              Hp.warnBg,
              PhosphorIconsDuotone.bandaids,
            )
          : (
              L.t('Is it all still right?', 'كله لسا صح؟'),
              L.t(
                '${questionnaireUpdatedText(q.updatedAt)}. Change what is different, or confirm it as it is.',
                '${questionnaireUpdatedText(q.updatedAt)}. غيّر اللي تغيّر، أو أكّده زي ما هو.',
              ),
              Hp.blueText,
              Hp.blueBg,
              PhosphorIconsDuotone.listChecks,
            ),
      QuestionnaireMode.edit => q.complete
          ? (
              questionnaireUpdatedText(q.updatedAt),
              L.t('Your plan is built from these answers.',
                  'خطتك بتنبني من هالأجوبة.'),
              Hp.goodText,
              Hp.goodBg,
              PhosphorIconsDuotone.checkCircle,
            )
          : (
              L.t('Plan data missing', 'بيانات الخطة ناقصة'),
              L.t('Missing: ${q.missingText}', 'ناقص: ${q.missingText}'),
              Hp.orangeText,
              Hp.orangeBg,
              PhosphorIconsDuotone.warningCircle,
            ),
    };

    final button = switch (mode) {
      QuestionnaireMode.review => L.t('Yes, all still right', 'أيوه، كله صح'),
      QuestionnaireMode.missing => L.t('Done', 'تم'),
      QuestionnaireMode.edit => L.t('Save', 'احفظ'),
    };

    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        elevation: 0,
        title: Text(L.t('My training profile', 'ملفي التدريبي'),
            style: Hp.title),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.only(top: 1.h, bottom: 4.h),
          children: [
            Container(
              margin: EdgeInsets.fromLTRB(4.8.w, 0, 4.8.w, 1.6.h),
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppGlyph(icon, color: fg, size: 18.sp),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headTitle,
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w900,
                            color: fg,
                          ),
                        ),
                        SizedBox(height: 0.4.h),
                        Text(
                          headBody,
                          style: Hp.caption.copyWith(
                            color: Hp.inkSoft,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            TrainingProfileForm(
              keepPlanDays: true,
              onlyMissing: mode == QuestionnaireMode.missing,
              onChanged: () => _changed = true,
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.8.w),
              child: ElevatedButton(
                onPressed: _saving ? null : _finish,
                style: ElevatedButton.styleFrom(
                  backgroundColor: q.complete ? Hp.orange : Hp.line,
                  disabledBackgroundColor: Hp.line,
                  elevation: 0,
                  padding: EdgeInsets.symmetric(vertical: 2.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                child: _saving
                    ? SizedBox(
                        width: 5.w,
                        height: 5.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        button,
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w900,
                          color: q.complete ? Hp.onOrange : Hp.muted,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
