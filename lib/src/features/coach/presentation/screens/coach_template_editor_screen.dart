import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../smart_workout/providers/coach_plan_provider.dart';
import 'coach_workout_builder_screen.dart';

/// Edit a saved template's workouts. Each day opens the shared workout builder
/// in template mode; saving updates the template AND propagates to every player
/// currently assigned this template (handled in updateTemplateDay).
class CoachTemplateEditorScreen extends ConsumerWidget {
  final String templateId;
  const CoachTemplateEditorScreen({super.key, required this.templateId});

  static const _dayLabels = {
    'MON': 'الإثنين',
    'TUE': 'الثلاثاء',
    'WED': 'الأربعاء',
    'THU': 'الخميس',
    'FRI': 'الجمعة',
    'SAT': 'السبت',
    'SUN': 'الأحد',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templates =
        ref.watch(coachWorkoutTemplatesProvider).asData?.value ??
            const <CoachWorkoutTemplate>[];
    CoachWorkoutTemplate? template;
    for (final t in templates) {
      if (t.id == templateId) {
        template = t;
        break;
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F7),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        title: Text(
          template == null ? 'تعديل القالب' : 'تعديل: ${template.name}',
          style: TextStyle(
            color: const Color(0xFF1C1C1E),
            fontSize: 16.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
        iconTheme: const IconThemeData(color: Color(0xFF1C1C1E)),
      ),
      body: template == null
          ? Center(
              child: Text('القالب غير موجود',
                  style: TextStyle(fontSize: 13.sp, color: Colors.black54)),
            )
          : _body(context, ref, template),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, CoachWorkoutTemplate t) {
    final repo = ref.read(coachPlanRepositoryProvider);
    final days = t.trainingDays;
    return ListView(
      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
      children: [
        Container(
          padding: EdgeInsets.all(3.5.w),
          margin: EdgeInsets.only(bottom: 2.h),
          decoration: BoxDecoration(
            color: const Color(0xFFFF9500).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(3.w),
            border:
                Border.all(color: const Color(0xFFFF9500).withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              const Icon(Icons.info_outline_rounded,
                  color: Color(0xFFFF9500), size: 20),
              SizedBox(width: 2.5.w),
              Expanded(
                child: Text(
                  'أي تعديل تحفظه هون بيتحدّث بالقالب وبيوصل تلقائياً لكل اللاعبين المرتبطين فيه.',
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: const Color(0xFF1C1C1E),
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
        for (final day in days) _dayTile(context, repo, t, day),
      ],
    );
  }

  Widget _dayTile(
    BuildContext context,
    CoachPlanRepository repo,
    CoachWorkoutTemplate t,
    String day,
  ) {
    final routine = t.days[day];
    final count = routine?.exercises.length ?? 0;
    final label = _dayLabels[day] ?? day;

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CoachWorkoutBuilderScreen.forTemplate(
            dayName: day,
            initialRoutine: routine,
            titleText: '$label · ${t.name}',
            onSaveRoutine: (r) => repo.updateTemplateDay(
              templateId: t.id,
              dayName: day,
              routine: r,
            ),
          ),
        ),
      ),
      child: Container(
        margin: EdgeInsets.only(bottom: 1.4.h),
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.5.w),
          border: Border.all(color: const Color(0xFFECECEC)),
        ),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.7.h),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    routine?.routineName.trim().isNotEmpty ?? false
                        ? routine!.routineName
                        : 'يوم تدريب',
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1C1C1E),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    '$count ${count == 1 ? 'تمرين' : 'تمارين'}',
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      color: const Color(0xFF8E8E93),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.edit_rounded, color: Color(0xFFFF9500), size: 20),
          ],
        ),
      ),
    );
  }
}
