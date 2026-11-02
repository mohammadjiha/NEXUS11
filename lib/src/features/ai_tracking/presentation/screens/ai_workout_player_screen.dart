import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../smart_workout/models/routine_model.dart';
import '../../data/ai_tracking_repository.dart';
import '../widgets/ai_review_sheet.dart';

/// In-page workout player for the AI plan. Deliberately self-contained:
/// the finished session is saved ONLY under `users/{uid}/aiTracking/*` —
/// it never writes to `workoutHistory`, the coach plan, or any other page.
class AiWorkoutPlayerScreen extends ConsumerStatefulWidget {
  final RoutineModel routine;
  final String day;

  const AiWorkoutPlayerScreen({
    super.key,
    required this.routine,
    required this.day,
  });

  @override
  ConsumerState<AiWorkoutPlayerScreen> createState() =>
      _AiWorkoutPlayerScreenState();
}

class _SetEntry {
  final TextEditingController kgCtrl;
  final TextEditingController repsCtrl;
  bool done = false;

  _SetEntry(double kg, String reps)
      : kgCtrl = TextEditingController(
            text: kg > 0 ? kg.toStringAsFixed(kg % 1 == 0 ? 0 : 1) : ''),
        repsCtrl = TextEditingController(text: reps);
}

class _AiWorkoutPlayerScreenState extends ConsumerState<AiWorkoutPlayerScreen> {
  static const _bg = Color(0xFFF5F5F7);
  static const _ink = Color(0xFF1C1C1E);
  static const _gray = Color(0xFF8E8E93);
  static const _accent = Color(0xFF8E2DE2);
  static const _green = Color(0xFF34C759);

  late final List<List<_SetEntry>> _sets;
  Timer? _timer;
  int _elapsedSeconds = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _sets = widget.routine.exercises
        .map((ex) => List.generate(
            ex.sets.clamp(1, 12), (_) => _SetEntry(ex.weight, ex.reps)))
        .toList();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final ex in _sets) {
      for (final s in ex) {
        s.kgCtrl.dispose();
        s.repsCtrl.dispose();
      }
    }
    super.dispose();
  }

  String get _clock {
    final m = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  int get _completedSets =>
      _sets.fold(0, (sum, ex) => sum + ex.where((s) => s.done).length);

  int get _totalSets => _sets.fold(0, (sum, ex) => sum + ex.length);

  Future<void> _finish() async {
    if (_saving) return;
    final user = ref.read(authStateProvider).asData?.value;
    if (user == null) return;
    setState(() => _saving = true);
    _timer?.cancel();

    final exercisesLog = <Map<String, dynamic>>[];
    for (int i = 0; i < widget.routine.exercises.length; i++) {
      final ex = widget.routine.exercises[i];
      exercisesLog.add({
        'name': ex.name,
        'sets': [
          for (int s = 0; s < _sets[i].length; s++)
            {
              'setIndex': s + 1,
              'kg': _sets[i][s].kgCtrl.text,
              'reps': _sets[i][s].repsCtrl.text,
              'skipped': !_sets[i][s].done,
            }
        ],
      });
    }

    // Post-workout review: how it went, fatigue, pain, anything important.
    // Feeds the next AI analysis so the plan adapts to what the player felt.
    Map<String, dynamic>? review;
    if (mounted) {
      review = await showAiReviewSheet(
        context,
        title: 'ai_review_workout_title'.tr(context),
      );
    }

    try {
      await ref.read(aiTrackingRepositoryProvider).addAiSession(user.uid, {
        'routineName': widget.routine.routineName,
        'category': widget.routine.category,
        'day': widget.day,
        'durationMinutes': (_elapsedSeconds ~/ 60).clamp(1, 300),
        'completedSets': _completedSets,
        'totalSets': _totalSets,
        'timestampIso': DateTime.now().toIso8601String(),
        'exercisesLog': exercisesLog,
        if (review != null && (review['rating'] as int? ?? 0) > 0)
          'rating': review['rating'],
        if (review != null && '${review['review']}'.isNotEmpty)
          'review': review['review'],
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ai_session_saved'.tr(context))),
      );
      Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('ai_analysis_failed'.tr(context))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        iconTheme: const IconThemeData(color: _ink),
        title: Text(
          widget.routine.routineName,
          style: TextStyle(
            color: _ink,
            fontWeight: FontWeight.w800,
            fontSize: 17.sp,
          ),
        ),
        actions: [
          Center(
            child: Padding(
              padding: EdgeInsetsDirectional.only(end: 4.w),
              child: Text(
                _clock,
                style: TextStyle(
                  color: _accent,
                  fontWeight: FontWeight.w800,
                  fontSize: 16.sp,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                padding: EdgeInsets.fromLTRB(5.w, 1.h, 5.w, 2.h),
                itemCount: widget.routine.exercises.length,
                itemBuilder: (context, i) =>
                    _exerciseCard(context, widget.routine.exercises[i], i),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 0, 5.w, 2.h),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _finish,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3.5.w)),
                    padding: EdgeInsets.symmetric(vertical: 1.7.h),
                  ),
                  icon: _saving
                      ? SizedBox(
                          width: 5.w,
                          height: 5.w,
                          child: const CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const AppGlyph(PhosphorIconsDuotone.flag),
                  label: Text(
                    '${'ai_finish'.tr(context)} ($_completedSets/$_totalSets)',
                    style:
                        TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _exerciseCard(BuildContext context, RoutineExercise ex, int i) {
    return Container(
      margin: EdgeInsets.only(bottom: 2.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.5.w),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ex.name,
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
              ),
              if (ex.muscleGroup != null)
                Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.4.h),
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Text(
                    ex.muscleGroup!,
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w700,
                      color: _accent,
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: 1.2.h),
          ...List.generate(_sets[i].length, (s) {
            final entry = _sets[i][s];
            return Padding(
              padding: EdgeInsets.only(bottom: 0.8.h),
              child: Row(
                children: [
                  SizedBox(
                    width: 8.w,
                    child: Text(
                      '${s + 1}',
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: _gray,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _numField(entry.kgCtrl, 'kg'),
                  ),
                  SizedBox(width: 2.5.w),
                  Expanded(
                    child: _numField(entry.repsCtrl, 'ai_reps'.tr(context)),
                  ),
                  SizedBox(width: 2.5.w),
                  GestureDetector(
                    onTap: () => setState(() => entry.done = !entry.done),
                    child: Container(
                      width: 9.w,
                      height: 9.w,
                      decoration: BoxDecoration(
                        color: entry.done
                            ? _green
                            : _gray.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: AppGlyph(
                        PhosphorIconsDuotone.check,
                        size: 16.sp,
                        color: entry.done ? Colors.white : _gray,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _numField(TextEditingController ctrl, String hint) {
    return TextField(
      controller: ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 13.5.sp,
        fontWeight: FontWeight.w700,
        color: _ink,
      ),
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: TextStyle(fontSize: 12.sp, color: _gray),
        contentPadding: EdgeInsets.symmetric(vertical: 1.h, horizontal: 2.w),
        filled: true,
        fillColor: _bg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2.5.w),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
