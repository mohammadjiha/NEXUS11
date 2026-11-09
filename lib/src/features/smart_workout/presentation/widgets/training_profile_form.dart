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

part 'training_profile_form/shows.dart';
part 'training_profile_form/exercise_picker.dart';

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
              // Each write is a merge on its own key, so they can all go at
              // once instead of one round trip per exercise.
              await Future.wait([
                for (final n in picked.where((n) => !disliked.contains(n)))
                  repo.exclude(uid, n, reason: ExcludeReason.manual),
                for (final n in disliked.where((n) => !picked.contains(n)))
                  repo.restore(uid, n),
              ]);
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

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
