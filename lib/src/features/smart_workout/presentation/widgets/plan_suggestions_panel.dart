import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coach/presentation/screens/coach_workout_builder_screen.dart';
import '../../../coach/providers/coach_monitoring_provider.dart'
    show playerSplitSetupProvider, playerTrainingProfileProvider;
import '../../models/routine_model.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/routines_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../services/workout_plan_engine.dart';

/// One suggestion written by the server (onWorkoutFeedback).
class PlanSuggestion {
  PlanSuggestion({
    required this.id,
    required this.kind,
    required this.exercise,
    required this.routineId,
    required this.target,
    required this.reasonAr,
    required this.reasonEn,
    this.current,
    this.proposed,
    this.muscle = '',
    this.decidedAt,
  });

  final String id;

  /// Per exercise (onWorkoutFeedback): weight_up · weight_down · volume_up ·
  /// reps_down · deload · pain.
  /// Per muscle (onWeeklyReviewWritten): muscle_volume_up · muscle_swap ·
  /// muscle_lighten — [exercise] then holds the muscle.
  final String kind;

  /// The catalog muscle of a per-muscle suggestion ('' otherwise).
  final String muscle;

  final DateTime? decidedAt;

  bool get isMuscle => kind.startsWith('muscle_');
  final String exercise;
  final String? routineId;

  /// 'coach' — the coach decides; 'self' — the player does.
  final String target;
  final String reasonAr;
  final String reasonEn;
  final Map<String, dynamic>? current;
  final Map<String, dynamic>? proposed;

  bool get isPain => kind == 'pain';

  static PlanSuggestion fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return PlanSuggestion(
      id: d.id,
      kind: m['kind'] as String? ?? '',
      exercise: m['exercise'] as String? ?? '',
      routineId: m['routineId'] as String?,
      target: m['target'] as String? ?? 'self',
      reasonAr: m['reasonAr'] as String? ?? '',
      reasonEn: m['reasonEn'] as String? ?? '',
      current: (m['current'] as Map?)?.cast<String, dynamic>(),
      proposed: (m['proposed'] as Map?)?.cast<String, dynamic>(),
      muscle: m['muscle'] as String? ?? '',
      decidedAt: m['decidedAt'] is Timestamp
          ? (m['decidedAt'] as Timestamp).toDate()
          : null,
    );
  }
}

/// A catalog muscle's name in the reader's language.
String muscleLabel(String muscle) => switch (muscle) {
      'Chest' => L.t('Chest', 'الصدر'),
      'Back' => L.t('Back', 'الظهر'),
      'Shoulders' => L.t('Shoulders', 'الأكتاف'),
      'Legs' => L.t('Legs', 'الأرجل'),
      'Biceps' => L.t('Biceps', 'البايسبس'),
      'Triceps' => L.t('Triceps', 'الترايسبس'),
      'Traps' => L.t('Traps', 'الترابيس'),
      'Forearms' => L.t('Forearms', 'الساعد'),
      'Abs' => L.t('Abs', 'البطن'),
      _ => muscle,
    };

/// Muscles on a lighter week right now: an approved "lighter week" for that
/// muscle (muscle_lighten), for [days] from the decision. The session takes
/// about a third of the sets off their exercises until then.
final muscleReliefProvider = StreamProvider<Map<String, DateTime>>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
  if (uid == null) return Stream.value(const {});
  return FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('planSuggestions')
      .where('kind', isEqualTo: 'muscle_lighten')
      .where('status', isEqualTo: 'approved')
      .snapshots()
      .map((q) {
        final now = DateTime.now();
        final out = <String, DateTime>{};
        for (final d in q.docs) {
          final s = PlanSuggestion.fromDoc(d);
          final at = s.decidedAt;
          if (s.muscle.isEmpty || at == null) continue;
          final days = (s.proposed?['days'] as num?)?.toInt() ?? 7;
          final until = at.add(Duration(days: days));
          if (until.isAfter(now)) out[s.muscle] = until;
        }
        return out;
      })
      .handleError((Object _) {});
});

/// [sets] on a muscle's lighter week: about a third fewer, never under 2
/// (or under what there was).
int relievedSets(int sets) => sets <= 2 ? sets : max(2, (sets * 0.67).round());

/// A player's suggestions still waiting for a decision.
final pendingPlanSuggestionsProvider = StreamProvider.autoDispose
    .family<List<PlanSuggestion>, String>((ref, playerId) {
      return FirebaseFirestore.instance
          .collection('users')
          .doc(playerId)
          .collection('planSuggestions')
          .where('status', isEqualTo: 'pending')
          .snapshots()
          .map((s) => s.docs.map(PlanSuggestion.fromDoc).toList());
    });

/// "Your plan can adapt": the pending suggestions, each with its reason and
/// approve / adjust / reject.
///
/// [coachView] true — the coach, on a player's page: suggestions addressed to
/// the coach, applied to the player's coach plan.
/// [coachView] false — the player, on the workout tab: suggestions addressed
/// to them (players without a coach), applied to their own routines.
///
/// Nothing is ever applied without one of these buttons.
class PlanSuggestionsPanel extends ConsumerWidget {
  const PlanSuggestionsPanel({
    super.key,
    required this.playerId,
    required this.coachView,
  });

  final String playerId;
  final bool coachView;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(pendingPlanSuggestionsProvider(playerId)).asData?.value ??
        const <PlanSuggestion>[];
    final mine = all
        .where((s) => coachView ? s.target == 'coach' : s.target == 'self')
        .toList();
    if (mine.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.fromLTRB(4.4.w, 1.h, 4.4.w, 1.6.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppGlyph(PhosphorIconsDuotone.lightbulb, size: 20, color: AppGlyphs.brand),
              SizedBox(width: 1.5.w),
              Text(
                coachView
                    ? L.t('Plan suggestions', 'اقتراحات تعديل الخطة')
                    : L.t('Your plan can adapt', 'خطتك جاهزة تتطوّر'),
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.ink,
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.2.w, vertical: 0.3.h),
                decoration: BoxDecoration(
                  color: Ax.orange,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${mine.length}',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.onOrange,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 0.4.h),
          Text(
            coachView
                ? L.t('From the player\'s last sessions. Nothing changes until you decide.',
                    'من آخر جلسات اللاعب. ما بيتغيّر إشي إلا بقرارك.')
                : L.t('From your last sessions. Nothing changes until you decide.',
                    'من آخر جلساتك. ما بيتغيّر إشي إلا بقرارك.'),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w600,
              color: Ax.muted,
            ),
          ),
          SizedBox(height: 1.2.h),
          for (final s in mine)
            _SuggestionCard(
              suggestion: s,
              playerId: playerId,
              coachView: coachView,
            ),
        ],
      ),
    );
  }
}

class _SuggestionCard extends ConsumerStatefulWidget {
  const _SuggestionCard({
    required this.suggestion,
    required this.playerId,
    required this.coachView,
  });

  final PlanSuggestion suggestion;
  final String playerId;
  final bool coachView;

  @override
  ConsumerState<_SuggestionCard> createState() => _SuggestionCardState();
}

class _SuggestionCardState extends ConsumerState<_SuggestionCard> {
  bool _busy = false;

  PlanSuggestion get s => widget.suggestion;

  (String, Color, Color, DuoIcon) _badge() {
    switch (s.kind) {
      case 'weight_up':
        return (L.t('Heavier', 'رفع الوزن'), Ax.goodText, Ax.goodBg,
            PhosphorIconsDuotone.trendUp);
      case 'volume_up':
        return (L.t('One more set', 'جولة زيادة'), Ax.goodText, Ax.goodBg,
            PhosphorIconsDuotone.plusCircle);
      case 'weight_down':
        return (L.t('Lighter', 'تخفيف الوزن'), Ax.blueText, Ax.blueBg,
            PhosphorIconsDuotone.trendDown);
      case 'reps_down':
        return (L.t('Fewer reps', 'تكرار أقل'), Ax.blueText, Ax.blueBg,
            PhosphorIconsDuotone.trendDown);
      case 'deload':
        return (L.t('Lighter week', 'أسبوع أخف'), Ax.warn, Ax.warnBg,
            PhosphorIconsDuotone.arrowsClockwise);
      case 'pain':
        return (L.t('Pain reported', 'ألم'), Ax.danger, Ax.dangerBg,
            PhosphorIconsDuotone.bandaids);
      case 'muscle_volume_up':
        return (L.t('A bit more volume', 'حجم أكثر شوي'), Ax.goodText,
            Ax.goodBg, PhosphorIconsDuotone.plusCircle);
      case 'muscle_swap':
        return (L.t('Swap an exercise', 'تبديل تمرين'), Ax.blueText, Ax.blueBg,
            PhosphorIconsDuotone.arrowsLeftRight);
      case 'muscle_lighten':
        return (L.t('Lighter week', 'أسبوع أخف'), Ax.warn, Ax.warnBg,
            PhosphorIconsDuotone.flowerLotus);
      default:
        return (s.kind, Ax.inkSoft, Ax.fill, PhosphorIconsDuotone.slidersHorizontal);
    }
  }

  String _describe(Map<String, dynamic>? v) {
    if (v == null) return '';
    final sets = v['sets'];
    final reps = v['reps'];
    final w = (v['weight'] as num?) ?? 0;
    final parts = <String>[
      if (sets != null && reps != null) '$sets × $reps',
      if (w > 0) ref.read(weightUnitProvider).withUnit(w.toDouble()),
    ];
    return parts.join(' · ');
  }

  /// The routine this suggestion is about, and (coach plan) its weekday.
  (RoutineModel?, String?) _findRoutine() {
    if (widget.coachView) {
      final plan = ref.read(playerCoachPlanProvider(widget.playerId)).value;
      if (plan == null) return (null, null);
      for (final e in plan.days.entries) {
        if (e.value.id == s.routineId) return (e.value, e.key);
      }
      for (final e in plan.days.entries) {
        if (e.value.exercises.any((x) => x.name == s.exercise)) {
          return (e.value, e.key);
        }
      }
      return (null, null);
    }
    final generated = ref.read(generatedRoutinesProvider);
    if (s.routineId != null && generated[s.routineId] != null) {
      return (generated[s.routineId], null);
    }
    final list = ref.read(msRoutinesProvider).value ?? const <RoutineModel>[];
    for (final r in list) {
      if (r.id == s.routineId) return (r, null);
    }
    for (final r in [...generated.values, ...list]) {
      if (r.exercises.any((x) => x.name == s.exercise)) return (r, null);
    }
    return (null, null);
  }

  RoutineModel _withProposal(RoutineModel r) {
    final p = s.proposed ?? const {};
    return r.copyWith(
      exercises: [
        for (final e in r.exercises)
          if (e.name == s.exercise)
            e.copyWith(
              sets: (p['sets'] as num?)?.toInt() ?? e.sets,
              reps: p['reps']?.toString() ?? e.reps,
              weight: (p['weight'] as num?)?.toDouble() ?? e.weight,
            )
          else
            e,
      ],
    );
  }

  Future<void> _save(RoutineModel routine, String? dayName) async {
    if (widget.coachView) {
      await ref.read(coachPlanRepositoryProvider).setDayRoutine(
            playerId: widget.playerId,
            dayName: dayName!,
            routine: routine,
            coachId: ref.read(authStateProvider).asData?.value?.uid,
          );
    } else {
      ref.read(msRoutinesProvider.notifier).updateRoutine(routine.id, routine);
    }
  }

  Future<void> _decide(String status, {Map<String, dynamic>? applied}) async {
    await FirebaseFirestore.instance
        .collection('users')
        .doc(widget.playerId)
        .collection('planSuggestions')
        .doc(s.id)
        .update({
          'status': status,
          'decidedAt': FieldValue.serverTimestamp(),
          'decidedBy': ref.read(authStateProvider).asData?.value?.uid,
          if (applied != null) 'applied': applied,
        });
  }

  Future<void> _approve() async {
    if (_busy) return;
    if (s.isMuscle) return _approveMuscle();
    setState(() => _busy = true);
    try {
      if (!s.isPain) {
        final (routine, day) = _findRoutine();
        if (routine == null || (widget.coachView && day == null)) {
          AppSnackbar.error(
            context,
            L.t('Could not find this exercise in the plan any more.',
                'ما لقيت هاد التمرين بالخطة الحالية.'),
          );
          await _decide('rejected');
          return;
        }
        await _save(_withProposal(routine), day);
      }
      await _decide('approved', applied: s.proposed);
      if (mounted && !s.isPain) {
        AppSnackbar.success(
          context,
          L.t('Plan updated ✅', 'تم تعديل الخطة ✅'),
        );
      }
    } catch (e) {
      if (mounted) AppSnackbar.error(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Per-muscle suggestions ──────────────────────────────────────────────

  /// The plan's routines as they are saved (not the lighter-week view), with
  /// what saves each one back: the coach's days for the coach, the player's
  /// own plan otherwise.
  List<(RoutineModel, String?)> _planRoutines() {
    if (widget.coachView) {
      final plan = ref.read(playerCoachPlanProvider(widget.playerId)).value;
      if (plan == null) return const [];
      return [for (final e in plan.days.entries) (e.value, e.key)];
    }
    final result = ref.read(workoutPlanResultProvider);
    final mods = ref.read(routineModificationsProvider).value ?? const {};
    final ids = <String>{
      for (final d in result.days)
        if (!d.isRest && d.assignedRoutineId != null) d.assignedRoutineId!,
    };
    return [
      for (final id in ids)
        if ((mods[id] ?? result.routines[id]) != null)
          (mods[id] ?? result.routines[id]!, null),
    ];
  }

  Map<String, String> _muscleOf() {
    final catalog =
        ref.read(firebaseExerciseCatalogProvider).value ?? const {};
    return {
      for (final e in catalog.entries)
        for (final ex in e.value) ex.name: e.key,
    };
  }

  bool _isOfMuscle(RoutineExercise e, Map<String, String> muscleOf) =>
      (muscleOf[e.name] ?? e.muscleGroup ?? '').toLowerCase() ==
      s.muscle.toLowerCase();

  /// +1 set on the muscle's first exercise in every routine that trains it.
  List<(RoutineModel, String?)> _withMoreVolume(
    List<(RoutineModel, String?)> plan,
    Map<String, String> muscleOf,
  ) {
    final add = (s.proposed?['addSets'] as num?)?.toInt() ?? 1;
    final out = <(RoutineModel, String?)>[];
    for (final (r, day) in plan) {
      final i = r.exercises.indexWhere((e) => _isOfMuscle(e, muscleOf));
      if (i == -1) continue;
      final ex = [...r.exercises];
      ex[i] = ex[i].copyWith(sets: min(5, ex[i].sets + add));
      out.add((r.copyWith(exercises: ex), day));
    }
    return out;
  }

  /// One assistance exercise of the muscle swapped for a close alternative,
  /// wherever it appears. The muscle's first (main) exercise in a routine is
  /// never the one swapped; one that held flat this week is preferred.
  (List<(RoutineModel, String?)>, String, String) _withSwap(
    List<(RoutineModel, String?)> plan,
    Map<String, String> muscleOf,
  ) {
    final mains = <String>{};
    final assistance = <String>[];
    for (final (r, _) in plan) {
      var first = true;
      for (final e in r.exercises) {
        if (!_isOfMuscle(e, muscleOf)) continue;
        if (first) {
          mains.add(e.name);
          first = false;
        } else if (!assistance.contains(e.name)) {
          assistance.add(e.name);
        }
      }
    }
    final stalled = [
      for (final x in (s.proposed?['stalled'] as List?) ?? const [])
        if (x is String) x,
    ];
    final candidates = [
      for (final n in stalled)
        if (assistance.contains(n) && !mains.contains(n)) n,
      for (final n in assistance)
        if (!mains.contains(n)) n,
    ];
    if (candidates.isEmpty) return (const [], '', '');
    final target = candidates.first;

    final catalog =
        ref.read(firebaseExerciseCatalogProvider).value ?? const {};
    final TrainingProfile profile;
    final String level;
    if (widget.coachView) {
      profile = ref.read(playerTrainingProfileProvider(widget.playerId));
      level = ref.read(playerSplitSetupProvider(widget.playerId)).value
              ?.experienceLevel ??
          'intermediate';
    } else {
      profile = ref.read(trainingProfileProvider);
      level = ref.read(splitSetupDataProvider).value?.experienceLevel ??
          'beginner';
    }
    final used = <String>{
      for (final (r, _) in plan)
        for (final e in r.exercises) e.name,
    };
    RoutineExercise? replacement;
    final out = <(RoutineModel, String?)>[];
    for (final (r, day) in plan) {
      final i = r.exercises.indexWhere((e) => e.name == target);
      if (i == -1) continue;
      if (replacement == null) {
        final swapped = WorkoutPlanEngine.replaceExercise(
          routine: r,
          exerciseName: target,
          catalog: catalog,
          experienceLevel: level,
          profile: profile,
          usedNames: used,
        );
        if (swapped == null) return (const [], target, '');
        replacement = swapped.exercises[i];
        out.add((swapped, day));
      } else {
        final old = r.exercises[i];
        final ex = [...r.exercises];
        ex[i] = replacement.copyWith(sets: old.sets, reps: old.reps);
        out.add((r.copyWith(exercises: ex), day));
      }
    }
    return (out, target, replacement?.name ?? '');
  }

  Future<void> _approveMuscle() async {
    setState(() => _busy = true);
    try {
      Map<String, dynamic>? applied = s.proposed;
      if (s.kind != 'muscle_lighten') {
        final plan = _planRoutines();
        final muscleOf = _muscleOf();
        final List<(RoutineModel, String?)> changed;
        if (s.kind == 'muscle_volume_up') {
          changed = _withMoreVolume(plan, muscleOf);
        } else {
          final (routines, from, to) = _withSwap(plan, muscleOf);
          changed = routines;
          applied = {'muscle': s.muscle, 'swapped': from, 'with': to};
        }
        if (changed.isEmpty) {
          if (mounted) {
            AppSnackbar.error(
              context,
              s.kind == 'muscle_swap'
                  ? L.t(
                      'No assistance exercise for this muscle to swap in the plan.',
                      'ما في تمرين مساعد لهالعضلة بالخطة نبدّله.')
                  : L.t('This muscle isn\'t in the plan any more.',
                      'هالعضلة مش موجودة بالخطة الحالية.'),
            );
          }
          await _decide('rejected');
          return;
        }
        if (widget.coachView && changed.any((c) => c.$2 == null)) {
          throw StateError('coach day missing');
        }
        for (final (r, day) in changed) {
          await _save(r, day);
        }
      }
      await _decide('approved', applied: applied);
      if (mounted) {
        AppSnackbar.success(
          context,
          s.kind == 'muscle_lighten'
              ? L.t('${muscleLabel(s.muscle)}: a lighter week starts now ✅',
                  '${muscleLabel(s.muscle)}: بلّش أسبوع أخف ✅')
              : L.t('Plan updated ✅', 'تم تعديل الخطة ✅'),
        );
      }
    } catch (e) {
      if (mounted) AppSnackbar.error(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _adjust() async {
    final (routine, day) = _findRoutine();
    if (routine == null || (widget.coachView && day == null)) {
      AppSnackbar.error(
        context,
        L.t('Could not find this exercise in the plan any more.',
            'ما لقيت هاد التمرين بالخطة الحالية.'),
      );
      return;
    }
    // The builder opens with the suggestion already applied; whatever is
    // saved there is what gets applied.
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CoachWorkoutBuilderScreen.forTemplate(
          dayName: day ?? '',
          initialRoutine: _withProposal(routine),
          titleText: L.t('Adjust workout', 'عدّل التمرين'),
          onSaveRoutine: (edited) async {
            // Keep the routine's identity: the builder names and ids its
            // result like a coach day; the plan needs the original.
            const generic = {'خطة المدرّب', "Coach's Workout"};
            final kept = routine.copyWith(
              exercises: edited.exercises,
              routineName: generic.contains(edited.routineName)
                  ? routine.routineName
                  : edited.routineName,
            );
            await _save(kept, day);
            final ex = kept.exercises.where((e) => e.name == s.exercise);
            await _decide(
              'edited',
              applied: ex.isEmpty
                  ? null
                  : {
                      'sets': ex.first.sets,
                      'reps': ex.first.reps,
                      'weight': ex.first.weight,
                    },
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (label, fg, bg, icon) = _badge();
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    // Written on the server in kg — redrawn in the reader's unit.
    final reason = convertKgText(isAr ? s.reasonAr : s.reasonEn, ref.watch(weightUnitProvider));
    final from = _describe(s.current);
    final to = _describe(s.proposed);

    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.all(4.w),
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.4.w, vertical: 0.5.h),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppGlyph(icon, size: 13.sp, color: fg),
                    SizedBox(width: 1.2.w),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w900,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  s.isMuscle ? muscleLabel(s.muscle) : s.exercise,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.ink,
                  ),
                ),
              ),
            ],
          ),
          if (from.isNotEmpty && to.isNotEmpty) ...[
            SizedBox(height: 1.2.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '\u2066$from\u2069',
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w700,
                        color: Ax.muted,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                  AppGlyph(
                    // Mirrors itself under RTL: points from "now" to "next".
                    PhosphorIconsDuotone.arrowRight, matchTextDirection: true,
                    size: 15.sp,
                    color: Ax.orangeText,
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      '\u2066$to\u2069',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w900,
                        color: Ax.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          SizedBox(height: 1.h),
          Text(
            reason,
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
              color: Ax.inkSoft,
              height: 1.5,
            ),
          ),
          SizedBox(height: 1.4.h),
          if (s.isPain)
            _button(
              L.t('Got it — I\'ll check in', 'تمام — براجع معه'),
              Ax.ink,
              Colors.white,
              _busy ? null : _approve,
            )
          else
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: _button(
                    L.t('Apply', 'موافق'),
                    Ax.orange,
                    Ax.onOrange,
                    _busy ? null : _approve,
                  ),
                ),
                // A per-muscle change touches several days at once — it is
                // taken or left as a whole.
                if (!s.isMuscle) ...[
                  SizedBox(width: 2.w),
                  Expanded(
                    flex: 2,
                    child: _button(
                      L.t('Adjust', 'عدّل'),
                      Ax.fill,
                      Ax.ink,
                      _busy ? null : _adjust,
                    ),
                  ),
                ],
                SizedBox(width: 2.w),
                Expanded(
                  flex: 2,
                  child: _button(
                    L.t('Dismiss', 'رفض'),
                    Colors.white,
                    Ax.muted,
                    _busy ? null : () => _decide('rejected'),
                    outlined: true,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _button(
    String text,
    Color bg,
    Color fg,
    VoidCallback? onTap, {
    bool outlined = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.2.h),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(99),
          border: outlined ? Border.all(color: Ax.line, width: 1.4) : null,
        ),
        child: _busy && onTap == null
            ? SizedBox(
                width: 4.w,
                height: 4.w,
                child: CircularProgressIndicator(strokeWidth: 2, color: fg),
              )
            : Text(
                text,
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w900,
                  color: fg,
                ),
              ),
      ),
    );
  }
}
