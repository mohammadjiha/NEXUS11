import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../../smart_workout/models/exercise_meta.dart';
import '../../../smart_workout/providers/exercise_meta_provider.dart';
import '../../../smart_workout/services/workout_plan_engine.dart';
import 'sa_ui.dart';

/// Coach review of the exercise facts the plan engine uses (ExerciseMeta).
///
/// The list is the exercises the engine actually puts in plans — found by
/// building plans for every level, goal and week length — most used first.
/// "Prepare drafts" saves the app's first guess for the ones without an
/// entry; a coach then opens each, corrects it and approves it. Only
/// approved entries reach the engine.
class SaExerciseReviewScreen extends ConsumerStatefulWidget {
  const SaExerciseReviewScreen({super.key});

  @override
  ConsumerState<SaExerciseReviewScreen> createState() =>
      _SaExerciseReviewScreenState();
}

enum _Filter { all, missing, draft, reviewed }

class _SaExerciseReviewScreenState
    extends ConsumerState<SaExerciseReviewScreen> {
  /// Exercise name → how many generated plans used it.
  Map<String, int>? _usage;
  double _progress = 0;
  bool _busy = false;
  String _q = '';
  _Filter _filter = _Filter.all;

  /// The list as last shown — "approve & next" walks it.
  List<String> _visible = const [];

  static const _limit = 200;

  @override
  void initState() {
    super.initState();
    Future.microtask(_measureUsage);
  }

  /// Builds plans across levels, goals, week lengths and seeds and counts
  /// which exercises they use. Yields between plans so the screen stays
  /// responsive.
  Future<void> _measureUsage() async {
    final catalog = await ref.read(firebaseExerciseCatalogProvider.future);
    if (catalog.isEmpty) {
      if (mounted) setState(() => _usage = const {});
      return;
    }
    const levels = ['beginner', 'intermediate', 'advanced'];
    const goals = ['muscle_gain', 'fat_loss', 'recomp'];
    const week = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    const dayCounts = [2, 3, 4, 5, 6];
    const seeds = [1, 2, 3];
    const blocks = [0, 1];
    final total =
        levels.length * goals.length * dayCounts.length * seeds.length * blocks.length;
    var done = 0;
    final counts = <String, int>{};
    for (final level in levels) {
      for (final goal in goals) {
        for (final days in dayCounts) {
          for (final seed in seeds) {
            for (final block in blocks) {
              final result = WorkoutPlanEngine.generate(
                experienceLevel: level,
                daysPerWeek: days,
                splitType: 'ai_decide',
                trainingDays: week.take(days).toList(),
                exerciseCatalog: catalog,
                startDate: DateTime(2026, 1, 3),
                profile: TrainingProfile(goal: goal, seed: seed * 7919),
                block: block,
              );
              for (final r in result.routines.values) {
                for (final e in r.exercises) {
                  counts[e.name] = (counts[e.name] ?? 0) + 1;
                }
              }
              done++;
              if (done % 6 == 0) {
                if (!mounted) return;
                setState(() => _progress = done / total);
                await Future<void>.delayed(Duration.zero);
              }
            }
          }
        }
      }
    }
    final top = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (!mounted) return;
    setState(() {
      _usage = {for (final e in top.take(_limit)) e.key: e.value};
      _progress = 1;
    });
  }

  Map<String, (ExerciseModel, String)> _catalogIndex(
    Map<String, List<ExerciseModel>> catalog,
  ) =>
      {
        for (final g in catalog.entries)
          for (final e in g.value) e.name: (e, g.key),
      };

  Future<void> _prepareDrafts(Map<String, ExerciseMeta> existing) async {
    final usage = _usage;
    if (usage == null || _busy) return;
    setState(() => _busy = true);
    try {
      final catalog =
          ref.read(firebaseExerciseCatalogProvider).value ?? const {};
      final index = _catalogIndex(catalog);
      final drafts = <ExerciseMeta>[];
      for (final name in usage.keys) {
        if (existing.containsKey(name)) continue;
        final hit = index[name];
        if (hit == null) continue;
        final (e, muscle) = hit;
        drafts.add(ExerciseMeta.draftFor(e,
            muscle: muscle, sameMuscle: catalog[muscle] ?? const []));
      }
      final added = await ref
          .read(exerciseMetaRepositoryProvider)
          .addDrafts(drafts, existing: existing.keys.toSet());
      if (mounted) {
        AppSnackbar.success(context, L.t('Saved $added drafts — review and approve them.', 'انحفظت $added مسودة — راجعها واعتمدها.'));
      }
    } catch (e) {
      if (mounted) AppSnackbar.error(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(String name, ExerciseMeta? meta) async {
    final catalog = ref.read(firebaseExerciseCatalogProvider).value ?? const {};
    final hit = _catalogIndex(catalog)[name];
    if (hit == null) return;
    final (e, muscle) = hit;
    final start = meta ??
        ExerciseMeta.draftFor(e,
            muscle: muscle, sameMuscle: catalog[muscle] ?? const []);
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _MetaEditor(
        meta: start,
        sameMuscle: catalog[muscle] ?? const [],
      ),
    );
    if (result != 'next' || !mounted) return;
    // The next one in the list that isn't approved yet.
    final all = ref.read(allExerciseMetaProvider).value ?? const {};
    final at = _visible.indexOf(name);
    for (var i = at + 1; i < _visible.length; i++) {
      final n = _visible[i];
      if (all[n]?.reviewed ?? false) continue;
      await _open(n, all[n]);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final metaAsync = ref.watch(allExerciseMetaProvider);
    final meta = metaAsync.asData?.value ?? const <String, ExerciseMeta>{};
    final usage = _usage;
    final names = usage?.keys.toList() ?? const <String>[];
    final reviewed = names.where((n) => meta[n]?.reviewed ?? false).length;
    final drafts =
        names.where((n) => meta[n] != null && !meta[n]!.reviewed).length;
    final missing = names.where((n) => meta[n] == null).length;

    final q = _q.trim().toLowerCase();
    final list = [
      for (final n in names)
        if ((q.isEmpty || n.toLowerCase().contains(q)) &&
            switch (_filter) {
              _Filter.all => true,
              _Filter.missing => meta[n] == null,
              _Filter.draft => meta[n] != null && !meta[n]!.reviewed,
              _Filter.reviewed => meta[n]?.reviewed ?? false,
            })
          n,
    ];
    _visible = list;

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        SaHero(
          title: L.t('Exercise review', 'مراجعة التمارين'),
          subtitle: usage == null
              ? L.t('Based on the exercises the engine uses…', 'بحسب التمارين اللي بيستعملها المحرك…')
              : L.t('${names.length} exercises · $reviewed approved · $drafts drafts · $missing without', '${names.length} تمرين · $reviewed معتمد · $drafts مسودة · $missing بدون'),
          trailing: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          child: Column(children: [
            SaSearchField(
              hint: L.t('Search by exercise name', 'دوّر باسم التمرين'),
              onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
            ),
            SizedBox(height: 1.h),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final (f, label) in [
                  (_Filter.all, L.t('All', 'الكل')),
                  (_Filter.missing, L.t('No draft', 'بدون مسودة')),
                  (_Filter.draft, L.t('Draft', 'مسودة')),
                  (_Filter.reviewed, L.t('Approved', 'معتمد')),
                ])
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: 2.w),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _filter == f,
                      selectedColor: Ax.orange.withValues(alpha: 0.3),
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
        Expanded(
          child: usage == null
              ? Center(
                  child: Padding(
                    padding: EdgeInsets.all(8.w),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      LinearProgressIndicator(
                        value: _progress == 0 ? null : _progress,
                        color: Ax.orange,
                        backgroundColor: Ax.fill,
                      ),
                      SizedBox(height: 1.6.h),
                      Text(
                        L.t('Building plans for every level and goal to see which exercises the engine uses…', 'بنبني خطط لكل المستويات والأهداف لنعرف أي تمارين بيستعملها المحرك…'),
                        textAlign: TextAlign.center,
                        style: Ax.caption,
                      ),
                    ]),
                  ),
                )
              : ListView(
                  padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
                  children: [
                    Container(
                      padding: EdgeInsets.all(4.w),
                      decoration: Ax.card,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            L.t("The engine only relies on approved exercises. A draft is the app's first suggestion — a qualified coach has to review and adjust it before approving it.", 'المحرك بيعتمد بس على التمارين المعتمدة. المسودة اقتراح أولي من التطبيق — لازم يراجعها مدرب مؤهل ويعدّلها قبل ما يعتمدها.'),
                            style: Ax.caption.copyWith(height: 1.5),
                          ),
                          if (missing > 0) ...[
                            SizedBox(height: 1.4.h),
                            ElevatedButton.icon(
                              onPressed:
                                  _busy ? null : () => _prepareDrafts(meta),
                              icon: _busy
                                  ? SizedBox(
                                      width: 4.w,
                                      height: 4.w,
                                      child: const CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.auto_fix_high_rounded),
                              label: Text(L.t('Prepare $missing drafts', 'جهّز $missing مسودة')),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Ax.orange,
                                foregroundColor: Ax.onOrange,
                                elevation: 0,
                                padding: EdgeInsets.symmetric(vertical: 1.4.h),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(height: 1.6.h),
                    for (final n in list)
                      Padding(
                        padding: EdgeInsets.only(bottom: 1.h),
                        child: Container(
                          decoration: Ax.card,
                          child: SaTile(
                            icon: meta[n]?.reviewed ?? false
                                ? Icons.verified_rounded
                                : meta[n] != null
                                    ? Icons.edit_note_rounded
                                    : Icons.help_outline_rounded,
                            color: meta[n]?.reviewed ?? false
                                ? Ax.goodText
                                : meta[n] != null
                                    ? Ax.warn
                                    : Ax.muted,
                            title: cleanExerciseName(n),
                            subtitle: [
                              meta[n]?.muscle ?? '',
                              L.t('In ${usage[n]} plans', 'بـ ${usage[n]} خطة'),
                              if (meta[n]?.reviewed ?? false)
                                L.t('Approved by ${meta[n]!.reviewedByName}', 'اعتمده ${meta[n]!.reviewedByName}'),
                            ].where((x) => x.isNotEmpty).join(' · '),
                            onTap: () => _open(n, meta[n]),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ]),
    );
  }
}

class _MetaEditor extends ConsumerStatefulWidget {
  const _MetaEditor({required this.meta, required this.sameMuscle});

  final ExerciseMeta meta;
  final List<ExerciseModel> sameMuscle;

  @override
  ConsumerState<_MetaEditor> createState() => _MetaEditorState();
}

class _MetaEditorState extends ConsumerState<_MetaEditor> {
  late Set<String> _actions = {...widget.meta.jointActions};
  late int _skill = widget.meta.skill;
  late int _stability = widget.meta.stability;
  late final Map<String, int> _fit = {
    for (final g in ExerciseMeta.goals) g: widget.meta.goalFit[g] ?? 1,
  };
  late Set<String> _places = {...widget.meta.places};
  late List<String> _alts = [...widget.meta.alternatives];
  late final _ar = TextEditingController(text: widget.meta.safetyAr);
  late final _en = TextEditingController(text: widget.meta.safetyEn);
  bool _saving = false;

  @override
  void dispose() {
    _ar.dispose();
    _en.dispose();
    super.dispose();
  }

  Future<void> _save({required bool approve, bool next = false}) async {
    final me = ref.read(currentUserModelProvider).asData?.value;
    if (me == null) return;
    if (approve && _actions.isEmpty) {
      AppSnackbar.error(context, L.t('Pick at least one joint function before approving.', 'حدّد وظيفة مفصل وحدة على الأقل قبل الاعتماد.'));
      return;
    }
    setState(() => _saving = true);
    final name = [me.firstName, me.lastName]
        .where((x) => x != null && x.trim().isNotEmpty)
        .map((x) => x!.trim())
        .join(' ');
    try {
      await ref.read(exerciseMetaRepositoryProvider).save(
            widget.meta.copyWith(
              jointActions: _actions.toList(),
              skill: _skill,
              stability: _stability,
              goalFit: Map.of(_fit),
              places: _places.isEmpty ? const ['gym'] : _places.toList(),
              alternatives: _alts,
              safetyAr: _ar.text.trim(),
              safetyEn: _en.text.trim(),
            ),
            approve: approve,
            byUid: me.uid,
            byName: name.isEmpty ? 'Super Admin' : name,
          );
      if (mounted) {
        AppSnackbar.success(
            context, approve ? L.t('Approved ✅', 'اعتُمد ✅') : L.t('Draft saved', 'انحفظت المسودة'));
        Navigator.of(context).pop(next ? 'next' : null);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        AppSnackbar.error(context, '$e');
      }
    }
  }

  Future<void> _addAlternative() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (_) => _AltPicker(
        options: [
          for (final e in widget.sameMuscle)
            if (e.name != widget.meta.name && !_alts.contains(e.name)) e.name,
        ],
      ),
    );
    if (picked != null) setState(() => _alts = [..._alts, picked]);
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
        children: [
          Text(cleanExerciseName(widget.meta.name), style: Ax.title),
          SizedBox(height: 0.4.h),
          Text(
            [
              widget.meta.muscle,
              widget.meta.reviewed
                  ? L.t('Approved — ${widget.meta.reviewedByName}', 'معتمد — ${widget.meta.reviewedByName}')
                  : L.t('Draft', 'مسودة'),
            ].join(' · '),
            style: Ax.caption,
          ),
          _head(L.t('Joint function', 'وظيفة المفصل'), L.t('The first one is the main one.', 'أول وحدة هي الأساسية.')),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: [
              for (final e in kJointActions.entries)
                FilterChip(
                  label: Text(e.value.$2),
                  selected: _actions.contains(e.key),
                  selectedColor: Ax.orange.withValues(alpha: 0.3),
                  onSelected: (on) => setState(() {
                    _actions = {..._actions};
                    if (on) {
                      _actions.add(e.key);
                    } else {
                      _actions.remove(e.key);
                    }
                  }),
                ),
            ],
          ),
          _head(L.t('Skill', 'المهارة'), L.t("A beginner gets 1, or 2 if stability isn't 3. Intermediate up to 2.", 'المبتدئ بياخد 1، أو 2 إذا الثبات مش 3. المتوسط لحد 2.')),
          _choice<int>(
            value: _skill,
            options: {1: L.t('Simple', 'بسيط'), 2: L.t('Needs practice', 'بدّه تمرين'), 3: L.t('Technical', 'تقني')},
            onPick: (v) => setState(() => _skill = v),
          ),
          _head(L.t('Stability', 'الثبات'), L.t('How much balance the movement needs.', 'قديش الحركة بدها توازن.')),
          _choice<int>(
            value: _stability,
            options: {1: L.t('Supported', 'مدعوم'), 2: L.t('Free', 'حر'), 3: L.t('Unstable / one side', 'غير ثابت / جهة وحدة')},
            onPick: (v) => setState(() => _stability = v),
          ),
          _head(L.t('Fit for each goal', 'ملاءمته لكل هدف'), L.t('«Not suitable» makes the engine avoid it for that goal.', '«مش مناسب» بيخلّي المحرك يتجنّبه لهالهدف.')),
          for (final (g, label) in const [
            ('muscle_gain', 'بناء عضل'),
            ('fat_loss', 'تنشيف'),
            ('strength', 'قوة'),
            ('power', 'قدرة / سرعة'),
          ]) ...[
            Text(label, style: Ax.body.copyWith(fontWeight: FontWeight.w800)),
            SizedBox(height: 0.6.h),
            _choice<int>(
              value: _fit[g] ?? 1,
              options: {0: L.t('Not suitable', 'مش مناسب'), 1: L.t('Suitable', 'مناسب'), 2: L.t('Excellent', 'ممتاز')},
              onPick: (v) => setState(() => _fit[g] = v),
            ),
            SizedBox(height: 1.h),
          ],
          _head(L.t("Where it's done", 'وين بينعمل'), L.t("At home it still needs the right equipment at the player's place.", 'بالبيت بيضل يحتاج الأداة المناسبة عند اللاعب.')),
          Wrap(spacing: 2.w, children: [
            for (final (p, label) in const [('gym', 'النادي'), ('home', 'البيت')])
              FilterChip(
                label: Text(label),
                selected: _places.contains(p),
                selectedColor: Ax.orange.withValues(alpha: 0.3),
                onSelected: (on) => setState(() {
                  _places = {..._places};
                  if (on) {
                    _places.add(p);
                  } else {
                    _places.remove(p);
                  }
                }),
              ),
          ]),
          _head(L.t('Close alternatives', 'بدائل قريبة'), L.t('In order: the engine tries the first one first.', 'بالترتيب: الأول بيجرّبه المحرك أول.')),
          for (final a in _alts)
            Padding(
              padding: EdgeInsets.only(bottom: 0.6.h),
              child: Row(children: [
                Expanded(
                  child: Text(cleanExerciseName(a), style: Ax.body),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: Ax.muted, size: 16.sp),
                  onPressed: () => setState(
                      () => _alts = [..._alts]..remove(a)),
                ),
              ]),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _addAlternative,
              icon: const Icon(Icons.add_rounded),
              label: Text(L.t('Add an alternative', 'أضف بديل')),
            ),
          ),
          _head(L.t('Safety note', 'ملاحظة سلامة'), L.t('Shown to the player above the workout rounds.', 'بتطلع للاعب فوق جولات التمرين.')),
          TextField(
            controller: _ar,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: L.t('In Arabic', 'بالعربي'),
              border: const OutlineInputBorder(),
            ),
          ),
          SizedBox(height: 1.2.h),
          TextField(
            controller: _en,
            maxLines: 3,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'English',
              border: OutlineInputBorder(),
            ),
          ),
          SizedBox(height: 3.h),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => _save(approve: false),
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.symmetric(vertical: 1.6.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                child: Text(L.t('Save as draft', 'احفظ كمسودة')),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: ElevatedButton(
                onPressed: _saving ? null : () => _save(approve: true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Ax.orange,
                  foregroundColor: Ax.onOrange,
                  elevation: 0,
                  padding: EdgeInsets.symmetric(vertical: 1.6.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                child: Text(L.t('Approve ✓', 'اعتمد ✓')),
              ),
            ),
          ]),
          SizedBox(height: 1.2.h),
          TextButton(
            onPressed:
                _saving ? null : () => _save(approve: true, next: true),
            child: Text(L.t('Approve and go to the next →', 'اعتمد وروح عالتالي ←')),
          ),
        ],
      ),
    );
  }

  Widget _head(String title, String sub) => Padding(
        padding: EdgeInsets.only(top: 2.4.h, bottom: 1.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Ax.heading),
            Text(sub, style: Ax.caption),
          ],
        ),
      );

  Widget _choice<T>({
    required T value,
    required Map<T, String> options,
    required ValueChanged<T> onPick,
  }) =>
      Wrap(
        spacing: 2.w,
        runSpacing: 1.h,
        children: [
          for (final e in options.entries)
            ChoiceChip(
              label: Text(e.value),
              selected: value == e.key,
              selectedColor: Ax.orange.withValues(alpha: 0.3),
              onSelected: (_) => onPick(e.key),
            ),
        ],
      );
}

class _AltPicker extends StatefulWidget {
  const _AltPicker({required this.options});

  final List<String> options;

  @override
  State<_AltPicker> createState() => _AltPickerState();
}

class _AltPickerState extends State<_AltPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = [
      for (final o in widget.options)
        if (q.isEmpty || o.toLowerCase().contains(q)) o,
    ];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (ctx, scroll) => Padding(
        padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
        child: Column(children: [
          TextField(
            autofocus: true,
            onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
            decoration: InputDecoration(
              hintText: L.t('Search for the alternative', 'دوّر على البديل'),
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: scroll,
              itemCount: list.length,
              itemBuilder: (_, i) => ListTile(
                title: Text(cleanExerciseName(list[i])),
                onTap: () => Navigator.of(context).pop(list[i]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
