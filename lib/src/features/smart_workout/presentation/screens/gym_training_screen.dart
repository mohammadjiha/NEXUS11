import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gym/data/exercises_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../providers/gym_training_provider.dart';
import '../../services/exercise_alternatives.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

/// «أجهزة وبدائل النادي» — for the gym's owner and coaches.
///
/// Equipment: everything is on until someone turns off what the floor
/// doesn't have; the app's plans in this gym then leave out what needs it.
/// Alternatives: for an exercise, what to do instead here — the first thing
/// a player sees when they swap it.
class GymTrainingScreen extends ConsumerWidget {
  const GymTrainingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId ?? '';
    final equipment = ref.watch(gymEquipmentProvider).asData?.value;
    final absent = equipment?.absent ?? const <String>{};
    final custom = equipment?.custom ?? const <GymCustomEquipment>[];
    final alts = ref.watch(gymAlternativesProvider).asData?.value ??
        const <String, List<String>>{};
    final groups = ref.watch(allExercisesProvider).asData?.value;
    final all = [
      if (groups != null)
        for (final g in groups) ...g.exercises,
    ];
    final byName = {for (final e in all) e.name.toLowerCase(): e};
    final lang = Localizations.localeOf(context).languageCode;
    String label(String name) =>
        byName[name.toLowerCase()]?.localizedName(lang) ??
        cleanExerciseName(name);
    final repo = ref.read(gymTrainingRepositoryProvider);

    Future<void> toggle(String id, bool present) async {
      if (gymId.isEmpty || me == null) return;
      final next = {...absent};
      present ? next.remove(id) : next.add(id);
      try {
        await repo.setAbsent(gymId, me.uid, next);
      } catch (caught) {
        logIgnoredError(caught, 'smart_workout.gym_training_screen');
        if (context.mounted) {
          AppSnackbar.error(
              context, L.t("Couldn't save — try again", 'ما انحفظ — جرّب كمان مرة'));
        }
      }
    }

    /// «ضيف جهاز»: a name and the exercises done on it; or, for [old], its
    /// edit (an empty name removes it).
    Future<void> addOrEdit([GymCustomEquipment? old]) async {
      if (gymId.isEmpty || me == null || all.isEmpty) return;
      final res = await showDialog<String>(
        context: context,
        builder: (ctx) {
          final c = TextEditingController(text: old?.name ?? '');
          return AlertDialog(
            title: Text(old == null
                ? L.t('Add equipment', 'ضيف جهاز')
                : L.t('Rename', 'غيّر الاسم')),
            content: TextField(
              controller: c,
              autofocus: true,
              maxLength: 60,
              decoration: InputDecoration(
                hintText: L.t('e.g. Glute kickback machine',
                    'مثلاً: جهاز كيك باك للمؤخرة'),
              ),
            ),
            actions: [
              if (old != null)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, ''),
                  child: Text(L.t('Remove', 'احذف'),
                      style: const TextStyle(color: Ax.danger)),
                ),
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(L.t('Cancel', 'إلغاء'))),
              TextButton(
                  onPressed: () => Navigator.pop(ctx, c.text.trim()),
                  child: Text(L.t('Next', 'التالي'))),
            ],
          );
        },
      );
      if (res == null || !context.mounted) return;
      List<GymCustomEquipment> next;
      if (res.isEmpty) {
        if (old == null) return;
        next = [for (final x in custom) if (x.id != old.id) x];
      } else {
        final chosen = await pickLibraryExercises(
          context,
          all,
          title: L.t('Exercises done on $res', 'التمارين اللي بتنعمل على $res'),
          selected: old?.exercises ?? const [],
          max: 30,
        );
        if (chosen == null || !context.mounted) return;
        final item = GymCustomEquipment(
          id: old?.id ??
              '$kCustomEquipmentPrefix${DateTime.now().millisecondsSinceEpoch}',
          name: res,
          exercises: chosen,
        );
        next = [
          for (final x in custom) x.id == item.id ? item : x,
          if (old == null) item,
        ];
        if (next.length > kMaxCustomEquipment) {
          AppSnackbar.warning(
              context,
              L.t('Up to $kMaxCustomEquipment added pieces',
                  'الحد $kMaxCustomEquipment جهاز مضاف'));
          return;
        }
      }
      try {
        await repo.setCustom(gymId, me.uid, next);
        // A removed piece leaves nothing turned off behind it.
        if (res.isEmpty && old != null && absent.contains(old.id)) {
          await repo.setAbsent(gymId, me.uid, {...absent}..remove(old.id));
        }
      } catch (caught) {
        logIgnoredError(caught, 'smart_workout.gym_training_screen');
        if (context.mounted) {
          AppSnackbar.error(
              context, L.t("Couldn't save — try again", 'ما انحفظ — جرّب كمان مرة'));
        }
      }
    }

    Widget toggleRow(String id, String title, {String? subtitle, VoidCallback? onEdit}) =>
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          activeThumbColor: Ax.orange,
          title: Text(title,
              style: TextStyle(
                  fontSize: 14.sp, fontWeight: FontWeight.w700, color: Ax.ink)),
          subtitle: subtitle == null && onEdit == null
              ? null
              : InkWell(
                  onTap: onEdit,
                  child: Text(
                    [
                      ?subtitle,
                      if (onEdit != null) L.t('Edit', 'تعديل'),
                    ].join(' · '),
                    style: TextStyle(
                        fontSize: 12.sp,
                        color: onEdit != null ? Ax.orangeText : Ax.muted),
                  ),
                ),
          value: !absent.contains(id),
          onChanged: (v) => toggle(id, v),
        );

    Widget subhead(String t) => Padding(
          padding: EdgeInsets.only(top: 1.6.h, bottom: 0.4.h),
          child: Text(t,
              style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.inkSoft)),
        );

    Future<void> edit(String? name) async {
      if (gymId.isEmpty || me == null || all.isEmpty) return;
      final exercise = name ??
          (await pickLibraryExercises(
            context,
            all,
            title: L.t('Which exercise?', 'أي تمرين؟'),
            single: true,
          ))
              ?.firstOrNull;
      if (exercise == null || !context.mounted) return;
      final current = byName[exercise.toLowerCase()];
      final chosen = await pickLibraryExercises(
        context,
        all,
        title: L.t('Alternatives here for ${label(exercise)}',
            'بدائل ${label(exercise)} بالنادي'),
        selected: alts[exercise.toLowerCase()] ?? const [],
        suggestFor: current,
        exclude: exercise,
      );
      if (chosen == null || !context.mounted) return;
      try {
        await repo.setAlternatives(gymId, me.uid, current?.name ?? exercise, chosen);
        if (context.mounted) {
          AppSnackbar.success(
            context,
            chosen.isEmpty
                ? L.t('Link removed', 'انشال الربط')
                : L.t('Saved — players see these first when they swap it',
                    'انحفظ — اللاعبين بيشوفوها أول شي لما يبدّلوه'),
          );
        }
      } catch (caught) {
        logIgnoredError(caught, 'smart_workout.gym_training_screen');
        if (context.mounted) {
          AppSnackbar.error(
              context, L.t("Couldn't save — try again", 'ما انحفظ — جرّب كمان مرة'));
        }
      }
    }

    final linked = alts.entries.toList()
      ..sort((a, b) => label(a.key).compareTo(label(b.key)));

    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        elevation: 0,
        foregroundColor: Ax.ink,
        title: Text(
          L.t('Gym equipment & alternatives', 'أجهزة وبدائل النادي'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
        ),
      ),
      body: gymId.isEmpty
          ? Center(
              child: Text(L.t('No gym on this account', 'ما في نادي على هالحساب'),
                  style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
              children: [
                _Section(
                  title: L.t('Equipment on the floor', 'الأجهزة الموجودة'),
                  hint: L.t(
                    "Turn off what the gym doesn't have: the app's plans here leave out exercises that need it.",
                    'طفّي اللي مش موجود بالنادي: خطط التطبيق هون ما بتحط تمارين بتحتاجه.',
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (id, en, ar) in kGymEquipment)
                        toggleRow(id, L.t(en, ar)),
                      subhead(L.t('Machines', 'الأجهزة بالتفصيل')),
                      for (final t in kGymMachineEquipment)
                        toggleRow('$kMachineEquipmentPrefix${t.id}',
                            L.t(t.en, t.ar)),
                      subhead(L.t('Added by the gym', 'أجهزة ضافها النادي')),
                      for (final c in custom)
                        toggleRow(
                          c.id,
                          c.name,
                          subtitle: L.t('${c.exercises.length} exercises',
                              '${c.exercises.length} تمرين'),
                          onEdit: () => addOrEdit(c),
                        ),
                      SizedBox(height: 0.6.h),
                      OutlinedButton.icon(
                        onPressed: all.isEmpty ? null : () => addOrEdit(),
                        icon: const AppGlyph(PhosphorIconsDuotone.plus),
                        label: Text(
                          L.t('Add equipment', 'ضيف جهاز'),
                          style: TextStyle(
                              fontSize: 14.sp, fontWeight: FontWeight.w800),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Ax.orangeText,
                          padding: EdgeInsets.symmetric(vertical: 1.4.h),
                          side: const BorderSide(color: Ax.line),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 1.6.h),
                _Section(
                  title: L.t('Alternatives', 'بدائل التمارين'),
                  hint: L.t(
                    'Link an exercise to what to do instead at this gym. When a player taps «Swap», these come first.',
                    'اربط تمرين بالبديل المناسب بهالنادي. لما اللاعب يكبس «بدّل التمرين» بتطلعله هي أول شي.',
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final e in linked)
                        InkWell(
                          onTap: () => edit(e.key),
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 1.1.h),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(label(e.key),
                                    style: TextStyle(
                                        fontSize: 14.5.sp,
                                        fontWeight: FontWeight.w800,
                                        color: Ax.ink)),
                                SizedBox(height: 0.3.h),
                                Text(
                                  '↳ ${e.value.map(label).join(L.isAr ? '، ' : ', ')}',
                                  style: TextStyle(
                                      fontSize: 12.5.sp, color: Ax.muted),
                                ),
                              ],
                            ),
                          ),
                        ),
                      SizedBox(height: 0.8.h),
                      OutlinedButton.icon(
                        onPressed: all.isEmpty ? null : () => edit(null),
                        icon: const AppGlyph(PhosphorIconsDuotone.link),
                        label: Text(
                          L.t('Link an exercise', 'اربط تمرين ببدائل'),
                          style: TextStyle(
                              fontSize: 14.sp, fontWeight: FontWeight.w800),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Ax.orangeText,
                          padding: EdgeInsets.symmetric(vertical: 1.4.h),
                          side: const BorderSide(color: Ax.line),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.hint, required this.child});
  final String title;
  final String hint;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.w),
          border: Border.all(color: Ax.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 16.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            SizedBox(height: 0.4.h),
            Text(hint,
                style: TextStyle(fontSize: 12.5.sp, color: Ax.muted, height: 1.4)),
            SizedBox(height: 1.h),
            child,
          ],
        ),
      );
}

/// Picks exercises from the library: one ([single]) or several (up to
/// [max], ticked). Before typing it lists [suggestions], then — for
/// [suggestFor] — the alternatives the engine would offer. Null = closed.
Future<List<String>?> pickLibraryExercises(
  BuildContext context,
  List<ExerciseModel> all, {
  required String title,
  bool single = false,
  List<String> selected = const [],
  ExerciseModel? suggestFor,
  String? exclude,
  List<ExerciseModel> suggestions = const [],
  int max = kMaxGymAlternatives,
}) =>
    showModalBottomSheet<List<String>>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) => _ExercisePicker(
        all: all,
        title: title,
        single: single,
        selected: selected,
        suggestFor: suggestFor,
        exclude: exclude,
        suggestions: suggestions,
        max: max,
      ),
    );

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker({
    required this.all,
    required this.title,
    required this.single,
    required this.selected,
    this.suggestFor,
    this.exclude,
    this.suggestions = const [],
    this.max = kMaxGymAlternatives,
  });
  final List<ExerciseModel> suggestions;
  final int max;
  final List<ExerciseModel> all;
  final String title;
  final bool single;
  final List<String> selected;
  final ExerciseModel? suggestFor;
  final String? exclude;

  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  String _query = '';
  late final List<String> _picked = List.of(widget.selected);

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final ex = widget.exclude?.toLowerCase();
    final List<ExerciseModel> list;
    if (_query.trim().isNotEmpty) {
      final scored = <(int, ExerciseModel)>[
        for (final e in widget.all)
          if (e.name.toLowerCase() != ex)
            if (e.searchScore(_query) case final s when s > 0) (s, e),
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      list = [for (final r in scored.take(40)) r.$2];
    } else {
      final byName = {for (final e in widget.all) e.name.toLowerCase(): e};
      final s = widget.suggestFor;
      list = [
        // What is ticked stays on top, so it can be unticked.
        for (final n in _picked) ?byName[n.toLowerCase()],
        for (final e in widget.suggestions)
          if (!_picked.any((n) => n.toLowerCase() == e.name.toLowerCase())) e,
        if (s != null)
          for (final e in alternativesFor(widget.all, s, limit: 30))
            if (!_picked.any((n) => n.toLowerCase() == e.name.toLowerCase()))
              e,
      ];
    }
    final full = _picked.length >= widget.max;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => Padding(
        padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title,
                style: TextStyle(
                    fontSize: 17.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            SizedBox(height: 1.2.h),
            TextField(
              onChanged: (v) => debounceSetState(this, () => setState(() => _query = v)),
              style: TextStyle(fontSize: 14.sp, color: Ax.ink),
              decoration: InputDecoration(
                hintText: L.t('Search any exercise…', 'دوّر على أي تمرين…'),
                hintStyle: TextStyle(fontSize: 13.sp, color: Ax.faint),
                prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Ax.muted),
                filled: true,
                fillColor: Ax.fill,
                contentPadding: EdgeInsets.symmetric(vertical: 1.2.h),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(3.w),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 0.8.h),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                itemCount: list.length,
                itemBuilder: (c, i) {
                  final e = list[i];
                  final on = _picked
                      .any((n) => n.toLowerCase() == e.name.toLowerCase());
                  final subtitle =
                      '${e.localizedTargetMuscleGroup(lang)} · ${e.localizedEquipmentRequired(lang)}';
                  if (widget.single) {
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(e.localizedName(lang),
                          style: TextStyle(
                              fontSize: 14.sp, fontWeight: FontWeight.w700)),
                      subtitle: Text(subtitle,
                          style: TextStyle(fontSize: 12.sp, color: Ax.muted)),
                      onTap: () => Navigator.pop(context, [e.name]),
                    );
                  }
                  return CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: Ax.orange,
                    value: on,
                    title: Text(e.localizedName(lang),
                        style: TextStyle(
                            fontSize: 14.sp, fontWeight: FontWeight.w700)),
                    subtitle: Text(subtitle,
                        style: TextStyle(fontSize: 12.sp, color: Ax.muted)),
                    onChanged: !on && full
                        ? null
                        : (v) => setState(() {
                              (v ?? false)
                                  ? _picked.add(e.name)
                                  : _picked.removeWhere((n) =>
                                      n.toLowerCase() == e.name.toLowerCase());
                            }),
                  );
                },
              ),
            ),
            if (!widget.single)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 1.4.h),
                child: FilledButton(
                  onPressed: () => Navigator.pop(context, _picked),
                  style: FilledButton.styleFrom(
                    backgroundColor: Ax.orange,
                    padding: EdgeInsets.symmetric(vertical: 1.6.h),
                  ),
                  child: Text(
                    _picked.isEmpty
                        ? L.t('Save (no alternatives)', 'حفظ (بدون بدائل)')
                        : L.t('Save ${_picked.length}', 'حفظ ${_picked.length}'),
                    style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: Ax.onOrange),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The owner's way in (admin "More"), styled like the other gym tiles.
class GymTrainingTile extends ConsumerWidget {
  const GymTrainingTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final absent = ref.watch(gymEquipmentProvider).asData?.value.absent ??
        const <String>{};
    final links = ref.watch(gymAlternativesProvider).asData?.value.length ?? 0;
    return InkWell(
      borderRadius: BorderRadius.circular(4.w),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const GymTrainingScreen()),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: AppIcon(AppIcons.workoutToday, size: (16.sp) * 1.3),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L.t('Gym equipment & alternatives', 'أجهزة وبدائل النادي'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.ink,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    L.t(
                      absent.isEmpty
                          ? 'All equipment on · $links linked'
                          : '${absent.length} not here · $links linked',
                      absent.isEmpty
                          ? 'كل الأجهزة موجودة · $links ربط'
                          : '${absent.length} مش موجود · $links ربط',
                    ),
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: Ax.muted,
                    ),
                  ),
                ],
              ),
            ),
            AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true, color: Ax.faint, size: 18.sp),
          ],
        ),
      ),
    );
  }
}
