import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../coach/presentation/screens/coach_workout_builder_screen.dart';
import '../../models/routine_model.dart';
import '../../providers/routines_provider.dart';
import '../../providers/plan_questionnaire_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../services/workout_plan_engine.dart';
import 'training_profile_form.dart' show openPlanQuestionnaire, QuestionnaireMode;

class RoutineEditBottomSheet extends StatelessWidget {
  final VoidCallback onAdjustTime;
  final VoidCallback onAdjustIntensity;
  final VoidCallback onChangeMuscle;
  final VoidCallback onRebuildPlan;

  /// Opens the full exercise editor (the same one coaches use). Null for a
  /// coach's routine — the coach owns that one.
  final VoidCallback? onEditExercises;

  const RoutineEditBottomSheet({
    super.key,
    this.onEditExercises,
    required this.onAdjustTime,
    required this.onAdjustIntensity,
    required this.onChangeMuscle,
    required this.onRebuildPlan,
  });

  static Future<void> show(
    BuildContext context,
    WidgetRef ref,
    RoutineModel routine,
  ) async {
    // The screen's context: the rebuild may first open the questionnaire,
    // and the sheet's own context is gone by the time that returns.
    final outer = context;
    await showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => RoutineEditBottomSheet(
        onEditExercises: routine.id.startsWith('coach_')
            ? null
            : () {
                Navigator.pop(context);
                _openFullEditor(context, ref, routine);
              },
        onAdjustTime: () {
          Navigator.pop(context);
          _showTimeSheet(context, ref, routine);
        },
        onAdjustIntensity: () {
          Navigator.pop(context);
          _showIntensitySheet(context, ref, routine);
        },
        onChangeMuscle: () {
          Navigator.pop(context);
          _showMuscleSheet(context, ref, routine);
        },
        onRebuildPlan: () {
          Navigator.pop(context);
          _showRebuildPlanDialog(outer, ref);
        },
      ),
    );
  }

  /// A player without a coach edits their own routine with the coach's
  /// builder: add, remove, reorder exercises and set sets, reps and weight.
  /// The routine keeps its id, category and description so it stays the same
  /// slot in the week; only its exercises (and a custom name) change.
  static Future<void> _openFullEditor(
    BuildContext context,
    WidgetRef ref,
    RoutineModel routine,
  ) async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CoachWorkoutBuilderScreen.forTemplate(
          dayName: '',
          initialRoutine: routine,
          titleText: isArabic ? 'عدّل تمرينك' : 'Edit your workout',
          onSaveRoutine: (edited) async {
            // The builder names an unnamed result like a coach day; keep the
            // player's own name in that case.
            const generic = {'خطة المدرّب', "Coach's Workout"};
            ref.read(msRoutinesProvider.notifier).updateRoutine(
                  routine.id,
                  routine.copyWith(
                    exercises: edited.exercises,
                    routineName: generic.contains(edited.routineName)
                        ? routine.routineName
                        : edited.routineName,
                  ),
                );
          },
        ),
      ),
    );
  }

  /// Confirms then REBUILDS the whole weekly plan with a fresh exercise
  /// variant (same split/days/level, different — equally safe — picks).
  static Future<void> _showRebuildPlanDialog(
      BuildContext context, WidgetRef ref) async {
    // A new plan is built from the questionnaire: anything still missing is
    // asked first — only that, then on to the rebuild.
    final q = ref.read(planQuestionnaireProvider);
    if (q.loaded && !q.complete) {
      final done =
          await openPlanQuestionnaire(context, mode: QuestionnaireMode.missing);
      if (!done || !context.mounted) return;
    }
    if (!context.mounted) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          isArabic ? 'إعادة بناء الجدول؟' : 'Rebuild your plan?',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Text(
          isArabic
              ? 'بنولّد لك جدول أسبوعي جديد بتمارين مختلفة، بنفس مستواك وأيام تمرينك. تعديلاتك السابقة على الجدول بتنمسح.'
              : "We'll generate a fresh weekly plan with different exercises, keeping your level and training days. Your previous plan edits will be cleared.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              isArabic ? 'إلغاء' : 'Cancel',
              style: const TextStyle(color: Colors.grey),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.black),
            onPressed: () async {
              Navigator.pop(dialogContext);
              await ref
                  .read(msRoutinesProvider.notifier)
                  .clearGeneratedModifications();
              await ref
                  .read(splitSetupDataProvider.notifier)
                  .regeneratePlan();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      isArabic
                          ? 'تم! جدولك الجديد جاهز 💪'
                          : 'Done! Your new plan is ready 💪',
                    ),
                  ),
                );
              }
            },
            child: Text(
              isArabic ? 'إعادة البناء' : 'Rebuild',
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  static void _showTimeSheet(
    BuildContext context,
    WidgetRef ref,
    RoutineModel routine,
  ) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 2.h),
              Text(
                'short_on_time'.tr(context),
                style: TextStyle(fontSize: 20.sp, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 0.5.h),
              Text(
                'No problem — we\'ve got you.',
                style: TextStyle(
                  fontSize: 14.sp,
                  color: const Color(0xFF8E8E93),
                ),
              ),
              SizedBox(height: 3.h),
              SizedBox(height: 3.h),
            ],
          ),
        );
      },
    );
  }


  static void _showIntensitySheet(
    BuildContext context,
    WidgetRef ref,
    RoutineModel routine,
  ) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 2.h),
              Text(
                'adjust_intensity'.tr(context),
                style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 1.h),
              _buildIntensityTile(
                context,
                ref,
                routine,
                'easy',
                '🪫|Easy Mode',
                'Trim sets, lighter weight, more rest',
              ),
              _buildIntensityTile(
                context,
                ref,
                routine,
                'lighter',
                '🔋|Lighter',
                'Slightly lighter, no exercises removed',
              ),
              _buildIntensityTile(
                context,
                ref,
                routine,
                'normal',
                '⚡|As Planned (Default)',
                'Original workout exactly as planned',
              ),
              _buildIntensityTile(
                context,
                ref,
                routine,
                'harder',
                '🔥|Push Harder',
                'Heavier weight, shorter rest, Rest-Pause',
              ),
              _buildIntensityTile(
                context,
                ref,
                routine,
                'beast',
                '💀|Beast Mode',
                'Drop sets, Supersets, pure intensity!',
              ),
              SizedBox(height: 2.h),
            ],
          ),
        );
      },
    );
  }

  static Widget _buildIntensityTile(
    BuildContext context,
    WidgetRef ref,
    RoutineModel routine,
    String level,
    String title,
    String subtitle,
  ) {
    // title is 'emoji|label'; the emoji picks the icon.
    final parts = title.split('|');
    final emoji = parts.length > 1 ? parts.first : '';
    final label = parts.last;
    return ListTile(
      leading: emoji.isEmpty ? null : AppGlyph.emoji(emoji, badge: true),
      title: Text(
        label,
        style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.bold),
      ), // Increased from 15.sp
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 12.sp, color: const Color(0xFF8E8E93)),
      ), // Increased from 11.sp
      onTap: () {
        Navigator.pop(context);
        ref
            .read(msRoutinesProvider.notifier)
            .adjustIntensityLevel(routine.id, level);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${'intensity_set_to'.tr(context)} $label!')),
        );
      },
    );
  }

  static void _showMuscleSheet(
    BuildContext context,
    WidgetRef ref,
    RoutineModel currentRoutine,
  ) {
    // Offer only the categories this player's split actually trains. The list
    // used to be a fixed Chest/Back/Legs/Arms/Core/Shoulders, so an
    // upper/lower lifter was offered "Chest" — a day their plan never has.
    // A custom split trains whatever muscles the player assigned themselves.
    final setup = ref.read(splitSetupDataProvider).value;
    List<String> muscles;
    if (setup == null) {
      muscles = const ['Chest', 'Back', 'Legs', 'Arms', 'Core', 'Shoulders'];
    } else if (setup.splitType == 'custom') {
      final picked = <String>[];
      for (final list in setup.customDayMuscles.values) {
        for (final m in list) {
          if (!picked.contains(m)) picked.add(m);
        }
      }
      muscles = picked.isNotEmpty
          ? picked
          : const ['Chest', 'Back', 'Legs', 'Arms', 'Core', 'Shoulders'];
    } else {
      muscles = WorkoutPlanEngine.categoriesForSplit(
        setup.daysPerWeek,
        setup.splitType,
      );
    }
    final history = ref.read(workoutHistoryProvider);

    List<Map<String, dynamic>> muscleData = [];

    for (var m in muscles) {
      if (m == currentRoutine.category) continue;
      final score = ref.read(recoveryScoreProvider(m));
      if (score < 40) continue;

      final mHistory = history.where((h) => h.category == m).toList();
      String lastTrained = 'never'.tr(context);
      DateTime? lastDate;
      if (mHistory.isNotEmpty && mHistory.first.timestampIso != null) {
        lastDate = mHistory.first.timestamp!;
        final days = DateTime.now().difference(lastDate).inDays;
        lastTrained = days == 0
            ? 'today'.tr(context)
            : (days == 1
                  ? 'yesterday'.tr(context)
                  : '$days ${'days_ago'.tr(context)}');
      }

      muscleData.add({
        'name': m,
        'score': score,
        'lastTrained': lastTrained,
        'lastDate': lastDate,
      });
    }

    // Sort: Score Descending, then Last Date Ascending
    muscleData.sort((a, b) {
      int scoreCmp = (b['score'] as int).compareTo(a['score'] as int);
      if (scoreCmp != 0) return scoreCmp;
      DateTime? dateA = a['lastDate'] as DateTime?;
      DateTime? dateB = b['lastDate'] as DateTime?;
      if (dateA == null && dateB == null) return 0;
      if (dateA == null) return -1;
      if (dateB == null) return 1;
      return dateA.compareTo(dateB);
    });

    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 2.h),
              Text(
                'change_target_muscle'.tr(context),
                style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 1.h),
              Expanded(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: muscleData.length,
                  itemBuilder: (context, index) {
                    final data = muscleData[index];
                    final name = data['name'] as String;
                    final score = data['score'] as int;
                    final lastTrained = data['lastTrained'] as String;

                    Color statusColor = Colors.red;
                    String statusText = 'Too Soon';
                    if (score >= 80) {
                      statusColor = Colors.green;
                      statusText = 'Ready ✓';
                    } else if (score >= 60) {
                      statusColor = Colors.orange;
                      statusText = 'OK';
                    }

                    return ListTile(
                      title: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            name,
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            statusText,
                            style: TextStyle(
                              fontSize: 12.sp,
                              color: statusColor,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(height: 0.5.h),
                          LinearProgressIndicator(
                            value: score / 100,
                            backgroundColor: Colors.grey.shade200,
                            color: statusColor,
                            minHeight: 6,
                          ),
                          SizedBox(height: 0.5.h),
                          Text(
                            'Last trained: $lastTrained',
                            style: TextStyle(
                              fontSize: 11.sp,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        _showSwapConfirmationDialog(
                          context,
                          ref,
                          currentRoutine,
                          name,
                          lastTrained,
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static void _showSwapConfirmationDialog(
    BuildContext context,
    WidgetRef ref,
    RoutineModel currentRoutine,
    String newMuscle,
    String lastTrainedText,
  ) {
    final newRoutine = ref
        .read(msRoutinesProvider.notifier)
        .previewMuscleSwap(currentRoutine, newMuscle);
    if (newRoutine == null) return;

    final oldExNames =
        currentRoutine.exercises.map((e) => e.name).take(3).join(', ') +
        (currentRoutine.exercises.length > 3 ? '...' : '');
    final newExNames =
        newRoutine.exercises.map((e) => e.name).take(3).join(', ') +
        (newRoutine.exercises.length > 3 ? '...' : '');

    // Estimate duration
    final duration =
        newRoutine.exercises.fold(
          0,
          (sum, e) => sum + (e.sets * (e.restTime + 45)),
        ) ~/
        60;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'confirm_switch'.tr(context),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Changed: ${currentRoutine.category} → $newMuscle',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 1.h),
            Text(
              '${'removed'.tr(context)}: $oldExNames',
              style: TextStyle(color: Colors.red.shade700),
            ),
            SizedBox(height: 0.5.h),
            Text(
              '${'added'.tr(context)}: $newExNames',
              style: TextStyle(color: Colors.green.shade700),
            ),
            SizedBox(height: 1.h),
            Text(
              '${'duration_approx'.tr(context)} $duration ${'min_same'.tr(context)}',
            ),
            SizedBox(height: 1.h),
            Text(
              'Last trained $newMuscle: $lastTrainedText — perfect timing',
              style: const TextStyle(fontStyle: FontStyle.italic),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'keep_original'.tr(context),
              style: const TextStyle(color: Colors.grey),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.black),
            onPressed: () {
              Navigator.pop(context);
              // The muscle swap used to hunt for a future day already
              // training this muscle and SWAP the two days, rather than
              // change today's workout. With a pool there are no days to
              // swap — the routine itself is replaced, which is what the
              // button said it would do all along.
              {
                // Fallback: If muscle not found in future, just overwrite current routine
                ref
                    .read(msRoutinesProvider.notifier)
                    .updateRoutine(currentRoutine.id, newRoutine);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('${'switched_to'.tr(context)} $newMuscle!'),
                  ),
                );
              }
            },
            child: Text(
              'confirm_switch'.tr(context),
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      padding: EdgeInsetsDirectional.only(
        start: 5.w,
        end: 5.w,
        top: 2.h,
        bottom: 4.h + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 12.w,
              height: 0.6.h,
              decoration: BoxDecoration(
                color: const Color(0xFFE5E5EA),
                borderRadius: BorderRadius.circular(1.w),
              ),
            ),
          ),
          SizedBox(height: 3.h),

          Text(
            'customize_routine'.tr(context),
            style: TextStyle(
              fontSize: 22.sp, // Increased from 18.sp
              fontWeight: FontWeight.w800,
              color: const Color(0xFF1C1C1E),
              letterSpacing: -0.5,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            'tell_ai_adjust_workout'.tr(context),
            style: TextStyle(
              fontSize: 14.sp, // Increased from 12.sp
              color: const Color(0xFF8E8E93),
              height: 1.4,
            ),
          ),
          SizedBox(height: 3.h),

          if (onEditExercises != null)
            _buildOptionTile(
              context,
              icon: PhosphorIconsDuotone.slidersHorizontal,
              title: Localizations.localeOf(context).languageCode == 'ar'
                  ? 'عدّل التمارين بالكامل'
                  : 'Edit exercises',
              subtitle: Localizations.localeOf(context).languageCode == 'ar'
                  ? 'زيد، شيل، بدّل، وغيّر الجولات والعدّات والوزن'
                  : 'Add, remove, swap — sets, reps and weight',
              onTap: onEditExercises!,
            ),
          _buildOptionTile(
            context,
            icon: PhosphorIconsDuotone.timer,
            title: 'short_on_time'.tr(context),
            subtitle: 'trim_workout_not_skip'.tr(context),
            onTap: onAdjustTime,
          ),
          _buildOptionTile(
            context,
            icon: PhosphorIconsDuotone.batteryCharging,
            title: 'adjust_intensity'.tr(context),
            subtitle: 'make_easier_or_harder_today'.tr(context),
            onTap: onAdjustIntensity,
          ),
          _buildOptionTile(
            context,
            icon: PhosphorIconsDuotone.target,
            title: 'change_target_muscle'.tr(context),
            subtitle: 'train_different_muscle_group'.tr(context),
            onTap: onChangeMuscle,
          ),
          _buildOptionTile(
            context,
            icon: PhosphorIconsDuotone.arrowCounterClockwise,
            title: Localizations.localeOf(context).languageCode == 'ar'
                ? 'إعادة بناء الجدول'
                : 'Rebuild my plan',
            subtitle: Localizations.localeOf(context).languageCode == 'ar'
                ? 'جدول أسبوعي جديد بتمارين مختلفة، بدون إعادة الإعداد'
                : 'Fresh weekly plan with different exercises, no setup redo',
            onTap: onRebuildPlan,
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _buildOptionTile(
    BuildContext context, {
    required DuoIcon icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool isLast = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 2.h),
        decoration: BoxDecoration(
          border: isLast
              ? null
              : const Border(bottom: BorderSide(color: Color(0xFFF5F5F7))),
        ),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F7),
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: AppGlyph(icon, color: const Color(0xFF1C1C1E), size: 18.sp),
            ),
            SizedBox(width: 4.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16.sp, // Increased from 14.sp
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF1C1C1E),
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12.sp, // Increased from 11.sp
                      color: const Color(0xFF8E8E93),
                    ),
                  ),
                ],
              ),
            ),
            AppGlyph(
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              color: const Color(0xFFC7C7CC),
              size: 20.sp,
            ),
          ],
        ),
      ),
    );
  }
}
