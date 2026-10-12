import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gym/data/exercises_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../../profile/data/body_data.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/health_screen_provider.dart';
import '../../providers/split_setup_provider.dart';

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
  const TrainingProfileForm({super.key, this.keepPlanDays = false});

  /// Outside the setup wizard the plan already has its number of days, so
  /// fewer free days than that can't be picked here (the number is changed
  /// from the plan settings).
  final bool keepPlanDays;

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
  String? _daysNote;
  String? _goal;

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  SplitSetupData get _setup =>
      ref.read(splitSetupDataProvider).value ?? SplitSetupData();

  /// The goal is the body data's — the same field the profile, the coach
  /// and the admin edit — so a change here shows everywhere.
  Future<void> _setGoal(String v) async {
    setState(() => _goal = v);
    try {
      await ref.read(bodyMetricsProvider.notifier).updateMetrics(goal: v);
    } catch (_) {}
    if (_setup.trainingGoal.isNotEmpty) _save();
  }

  void _save() {
    final s = _setup;
    ref.read(splitSetupDataProvider.notifier).saveTrainingProfile(
          yearsTraining: _years ?? s.yearsTraining,
          sleepBucket: _sleep ?? s.sleepBucket,
          trainingPlace: _place ?? s.trainingPlace,
          homeEquipment: (_kit ?? s.homeEquipment.toSet()).toList(),
          availableDays: [
            for (final d in _week)
              if ((_days ?? s.availableDays.toSet()).contains(d)) d,
          ],
          preferredExercises: _liked ?? s.preferredExercises,
          // The goal no longer lives here — it is the one goal on the body
          // data (see _setGoal). Cleared so an old separate pick cannot
          // override what the coach and the player both see.
          trainingGoal: '',
        );
  }

  Future<void> _saveHealth(Map<String, bool> answers) async {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return;
    try {
      await ref.read(healthScreenRepositoryProvider).saveAnswers(uid, answers);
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
    final days = _days ?? setup.availableDays.toSet();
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
    final prefs =
        ref.watch(exercisePrefsProvider).asData?.value ?? ExercisePrefs.empty;
    final disliked = [
      for (final e in prefs.excluded.values)
        if (e.reason == ExcludeReason.manual) e.name,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                  style: Ax.caption.copyWith(fontWeight: FontWeight.w700),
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
            },
            onRemove: (n) {
              final uid = ref.read(authStateProvider).asData?.value?.uid;
              if (uid == null) return;
              ref.read(exercisePrefsRepositoryProvider).restore(uid, n);
            },
          ),
        ),
        _healthSection(health),
      ],
    );
  }

  // ── Health check ──────────────────────────────────────────────────────────

  Widget _healthSection(Map<String, bool> answers) {
    final anyYes = answers.values.any((v) => v);
    return _section(
      L.t('Before we build your plan', 'قبل ما نبني خطتك'),
      L.t(
        'A quick health check. The app doesn\'t diagnose anything — a "yes" just means your coach looks first.',
        'فحص صحي سريع. التطبيق ما بيشخّص شي، بس إذا جاوبت «نعم» مدربك بيراجع أول.',
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final id in HealthScreen.questions) ...[
            Text(healthQuestionText(id), style: Ax.body.copyWith(height: 1.45)),
            SizedBox(height: 0.8.h),
            _chips<bool>(
              selected: answers[id],
              options: {
                false: L.t('No', 'لا'),
                true: L.t('Yes', 'نعم'),
              },
              onTap: (v) {
                final next = {...answers, id: v};
                setState(() => _health = next);
                // Saved once every question has an answer, so a half-done
                // screen never reads as "all clear".
                if (HealthScreen.questions.every(next.containsKey)) {
                  _saveHealth(next);
                }
              },
            ),
            SizedBox(height: 1.6.h),
          ],
          if (anyYes)
            Container(
              padding: EdgeInsets.all(3.5.w),
              decoration: BoxDecoration(
                color: Ax.warnBg,
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.health_and_safety_rounded,
                      color: Ax.warn, size: 18.sp),
                  SizedBox(width: 2.5.w),
                  Expanded(
                    child: Text(
                      L.t(
                        'Your coach will review this before an automatic plan is built. Your coach can still build your plan by hand.',
                        'رح يراجع مدربك جوابك قبل ما تنبني خطة تلقائية. ومدربك بيقدر يبنيلك خطتك بإيده.',
                      ),
                      style: Ax.caption.copyWith(
                        color: Ax.warn,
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
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Ax.heading),
          SizedBox(height: 0.4.h),
          Text(sub, style: Ax.caption.copyWith(height: 1.45)),
          SizedBox(height: 1.4.h),
          child,
          if (note != null) ...[
            SizedBox(height: 1.h),
            Text(
              note,
              style: Ax.caption.copyWith(
                color: Ax.warn,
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
          color: on ? Ax.orange : Ax.fill,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5.sp,
            fontWeight: FontWeight.w800,
            color: on ? Ax.onOrange : Ax.inkSoft,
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
            child: Text(empty, style: Ax.caption),
          ),
        for (final n in names)
          Container(
            padding: EdgeInsetsDirectional.fromSTEB(3.w, 0.8.h, 1.5.w, 0.8.h),
            decoration: BoxDecoration(
              color: Ax.fill,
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
                      color: Ax.ink,
                    ),
                  ),
                ),
                SizedBox(width: 1.w),
                GestureDetector(
                  onTap: () => onRemove(n),
                  child: Icon(Icons.close_rounded, size: 15.sp, color: Ax.muted),
                ),
              ],
            ),
          ),
        GestureDetector(
          onTap: onAdd,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 0.9.h),
            decoration: BoxDecoration(
              color: Ax.orangeBg,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_rounded, size: 15.sp, color: Ax.orangeText),
                SizedBox(width: 1.w),
                Text(
                  L.t('Add', 'أضف'),
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.orangeText,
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
                Expanded(child: Text(widget.title, style: Ax.title)),
                TextButton(
                  onPressed: () =>
                      Navigator.of(context).pop(_picked.toList()),
                  child: Text(
                    L.t('Done', 'تم'),
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.orangeText,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.h),
            TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: L.t('Search exercises', 'دوّر على تمرين'),
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: Ax.fill,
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
                    activeColor: Ax.orange,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      e.localizedName(lang),
                      style: Ax.body.copyWith(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      e.localizedTargetMuscleGroup(lang),
                      style: Ax.caption,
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

/// The training profile as a screen of its own — for players who set up
/// before it existed, and to change answers later.
class TrainingProfileScreen extends StatelessWidget {
  const TrainingProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        elevation: 0,
        title: Text(L.t('Your training profile', 'ملفك التدريبي'),
            style: Ax.title),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.only(top: 1.h, bottom: 4.h),
          children: [
            const TrainingProfileForm(keepPlanDays: true),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.8.w),
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Ax.orange,
                  padding: EdgeInsets.symmetric(vertical: 2.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                child: Text(
                  L.t('Done', 'تم'),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.onOrange,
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
