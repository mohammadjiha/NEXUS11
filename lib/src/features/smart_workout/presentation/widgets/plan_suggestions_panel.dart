import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coach/presentation/screens/coach_workout_builder_screen.dart';
import '../../models/routine_model.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/routines_provider.dart';
import '../../providers/split_setup_provider.dart';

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
  });

  final String id;

  /// weight_up · weight_down · volume_up · reps_down · deload · pain
  final String kind;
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
    );
  }
}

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
              Text(
                coachView
                    ? L.t('💡 Plan suggestions', '💡 اقتراحات تعديل الخطة')
                    : L.t('💡 Your plan can adapt', '💡 خطتك جاهزة تتطوّر'),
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

  (String, Color, Color, IconData) _badge() {
    switch (s.kind) {
      case 'weight_up':
        return (L.t('Heavier', 'رفع الوزن'), Ax.goodText, Ax.goodBg,
            Icons.trending_up_rounded);
      case 'volume_up':
        return (L.t('One more set', 'جولة زيادة'), Ax.goodText, Ax.goodBg,
            Icons.add_circle_outline_rounded);
      case 'weight_down':
        return (L.t('Lighter', 'تخفيف الوزن'), Ax.blueText, Ax.blueBg,
            Icons.trending_down_rounded);
      case 'reps_down':
        return (L.t('Fewer reps', 'تكرار أقل'), Ax.blueText, Ax.blueBg,
            Icons.trending_down_rounded);
      case 'deload':
        return (L.t('Lighter week', 'أسبوع أخف'), Ax.warn, Ax.warnBg,
            Icons.autorenew_rounded);
      case 'pain':
        return (L.t('Pain reported', 'ألم'), Ax.danger, Ax.dangerBg,
            Icons.healing_rounded);
      default:
        return (s.kind, Ax.inkSoft, Ax.fill, Icons.tune_rounded);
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
                    Icon(icon, size: 13.sp, color: fg),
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
                  s.exercise,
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
                      '⁦$from⁩',
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w700,
                        color: Ax.muted,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                  Icon(
                    // Mirrors itself under RTL: points from "now" to "next".
                    Icons.arrow_forward_rounded,
                    size: 15.sp,
                    color: Ax.orangeText,
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      '⁦$to⁩',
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
