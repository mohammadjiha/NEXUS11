import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../auth/data/auth_repository.dart';
import '../../../smart_workout/models/routine_model.dart';
import '../../../smart_workout/providers/coach_plan_provider.dart';
import 'coach_workout_builder_screen.dart';

/// Edit a saved template: its name, and the workouts in it.
///
/// WHY THERE ARE NO WEEKDAYS ON THIS SCREEN ANY MORE
/// ─────────────────────────────────────────────────
/// A template used to be a weekly schedule — Monday back, Tuesday legs — and
/// this screen listed the seven weekday names to prove it. The player's week
/// is a pool now: they pick any untrained workout on any day, and the weekday
/// keys are ignored on the way through. Leaving "الإثنين" on a card meant the
/// coach was choosing a day that nothing would honour.
///
/// So a card shows the workout, and the coach adds workouts rather than days.
/// The keys are still weekdays underneath (see CoachWorkoutTemplate.slotOrder)
/// because that is how every stored template is already shaped; they just
/// stopped being something to show or decide.
///
/// Every save here reaches the assigned players immediately — that is what the
/// orange banner promises, and adding and removing now keep that promise too,
/// pool size included.
class CoachTemplateEditorScreen extends ConsumerWidget {
  final String templateId;
  const CoachTemplateEditorScreen({super.key, required this.templateId});

  /// Names the builder writes when the coach never chose one. Showing these
  /// back would be worse than showing nothing, so a numbered fallback is used
  /// instead.
  static const _genericNames = {'خطة المدرّب', "Coach's Workout"};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templates =
        ref.watch(coachWorkoutTemplatesProvider).asData?.value ??
            const <CoachWorkoutTemplate>[];
    CoachWorkoutTemplate? found;
    for (final t in templates) {
      if (t.id == templateId) {
        found = t;
        break;
      }
    }
    // Copied to a final local so the app-bar closure below can use it without
    // a null assertion.
    final template = found;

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
        actions: [
          // Same gate as the body: renaming is a write, and the rule refuses
          // it on a template that is not the coach's.
          if (template != null &&
              template.canEdit(ref.watch(authStateProvider).asData?.value?.uid))
            IconButton(
              tooltip: 'إعادة تسمية القالب',
              icon: const Icon(Icons.drive_file_rename_outline_rounded,
                  color: Color(0xFFFF9500)),
              onPressed: () => _rename(context, ref, template),
            ),
        ],
      ),
      body: template == null
          ? Center(
              child: Text('القالب غير موجود',
                  style: TextStyle(fontSize: 13.sp, color: Colors.black54)),
            )
          // A shared template opens read-only rather than not at all: the
          // coach still needs to see what is in it before deciding to copy
          // it. Every control that writes is what is withheld — the rule
          // refuses those writes anyway, so showing them would only be a
          // promise the server breaks.
          : template.canEdit(ref.watch(authStateProvider).asData?.value?.uid)
              ? _body(context, ref, template)
              : _readOnlyBody(context, template),
    );
  }

  // ── Naming ────────────────────────────────────────────────────────────────

  String _titleFor(RoutineModel? routine, int index) {
    final name = routine?.routineName.trim() ?? '';
    if (name.isEmpty || _genericNames.contains(name)) return 'تمرين ${index + 1}';
    return name;
  }

  // ── Read-only ─────────────────────────────────────────────────────────────

  /// The same list without anything that writes.
  ///
  /// Shown for a template handed down from the admin panel. Tapping a card
  /// does nothing here, so there is no editor to open and fail to save from;
  /// the way to change one of these is to copy it from "قوالبي" first, which
  /// the banner says.
  Widget _readOnlyBody(BuildContext context, CoachWorkoutTemplate t) {
    final slots = t.trainingDays;
    return ListView(
      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
      children: [
        Container(
          padding: EdgeInsets.all(3.5.w),
          margin: EdgeInsets.only(bottom: 2.h),
          decoration: BoxDecoration(
            color: const Color(0xFF0A64B0).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(3.w),
            border: Border.all(
                color: const Color(0xFF0A64B0).withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              const Icon(Icons.lock_outline_rounded,
                  color: Color(0xFF0A64B0), size: 20),
              SizedBox(width: 2.5.w),
              Expanded(
                child: Text(
                  'هذا القالب من الإدارة — بتقدر تشوفه وترسله، بس ما بتقدر '
                  'تعدّله. إذا بدك تغيّر فيه، انسخه لقوالبك من «قوالبي».',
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
        Padding(
          padding: EdgeInsets.only(right: 1.w, bottom: 1.2.h),
          child: Text(
            '${slots.length} ${slots.length == 1 ? 'تمرين' : 'تمارين'} بالأسبوع',
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF8E8E93),
            ),
          ),
        ),
        for (var i = 0; i < slots.length; i++)
          _readOnlyTile(t.days[slots[i]], i),
      ],
    );
  }

  Widget _readOnlyTile(RoutineModel? routine, int index) {
    final count = routine?.exercises.length ?? 0;
    return Container(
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
            width: 9.w,
            height: 9.w,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFF8E8E93),
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: Text(
              '${index + 1}',
              style: TextStyle(
                color: Colors.white,
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _titleFor(routine, index),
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
        ],
      ),
    );
  }

  // ── Body ──────────────────────────────────────────────────────────────────

  Widget _body(BuildContext context, WidgetRef ref, CoachWorkoutTemplate t) {
    final repo = ref.read(coachPlanRepositoryProvider);
    final slots = t.trainingDays;
    final free = t.nextFreeSlot;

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
                  'أي تعديل تحفظه هون — إضافة أو حذف أو تغيير — بيوصل تلقائياً '
                  'لكل اللاعبين المرتبطين بالقالب.',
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

        // How many workouts are in the week, said plainly. The player sees the
        // same number counted down in their nudges.
        Padding(
          padding: EdgeInsets.only(right: 1.w, bottom: 1.2.h),
          child: Text(
            '${slots.length} ${slots.length == 1 ? 'تمرين' : 'تمارين'} بالأسبوع',
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF8E8E93),
            ),
          ),
        ),

        for (var i = 0; i < slots.length; i++)
          _workoutTile(context, ref, repo, t, slots[i], i),

        SizedBox(height: 1.h),
        _addButton(context, ref, repo, t, free),
      ],
    );
  }

  // ── Add ───────────────────────────────────────────────────────────────────

  Widget _addButton(
    BuildContext context,
    WidgetRef ref,
    CoachPlanRepository repo,
    CoachWorkoutTemplate t,
    String? free,
  ) {
    // Seven slots is the real ceiling: the player can log one workout a day.
    if (free == null) {
      return Container(
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: const Color(0xFFF2F2F7),
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Row(
          children: [
            const Icon(Icons.check_circle_outline_rounded,
                color: Color(0xFF8E8E93), size: 19),
            SizedBox(width: 2.5.w),
            Expanded(
              child: Text(
                'وصلت ٧ تمارين — أكبر عدد، لأنه اللاعب بيقدر يلعب تمرين واحد باليوم.',
                style: TextStyle(
                    fontSize: 11.5.sp, color: const Color(0xFF8E8E93)),
              ),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CoachWorkoutBuilderScreen.forTemplate(
            dayName: free,
            initialRoutine: null,
            titleText: 'تمرين جديد · ${t.name}',
            // The builder refuses to save an empty workout, so an abandoned
            // "add" never leaves a blank card behind — the slot is only
            // written once there is something in it.
            onSaveRoutine: (r) => repo.updateTemplateDay(
              templateId: t.id,
              dayName: free,
              routine: r,
            ),
          ),
        ),
      ),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.9.h),
        decoration: BoxDecoration(
          color: const Color(0xFFFF9500).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(3.5.w),
          border: Border.all(
              color: const Color(0xFFFF9500).withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.add_rounded, color: Color(0xFFFF9500), size: 21),
            SizedBox(width: 2.w),
            Text(
              'إضافة تمرين',
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w800,
                color: const Color(0xFFFF9500),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── One workout ───────────────────────────────────────────────────────────

  Widget _workoutTile(
    BuildContext context,
    WidgetRef ref,
    CoachPlanRepository repo,
    CoachWorkoutTemplate t,
    String slot,
    int index,
  ) {
    final routine = t.days[slot];
    final count = routine?.exercises.length ?? 0;
    final title = _titleFor(routine, index);

    void openEditor() => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CoachWorkoutBuilderScreen.forTemplate(
              dayName: slot,
              initialRoutine: routine,
              titleText: '$title · ${t.name}',
              onSaveRoutine: (r) => repo.updateTemplateDay(
                templateId: t.id,
                dayName: slot,
                routine: r,
              ),
            ),
          ),
        );

    return GestureDetector(
      onTap: openEditor,
      child: Container(
        margin: EdgeInsets.only(bottom: 1.4.h),
        padding: EdgeInsets.fromLTRB(4.w, 3.4.w, 2.w, 3.4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.5.w),
          border: Border.all(color: const Color(0xFFECECEC)),
        ),
        child: Row(
          children: [
            Container(
              width: 9.w,
              height: 9.w,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Text(
                '${index + 1}',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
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
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded,
                  color: Color(0xFF8E8E93), size: 21),
              onSelected: (v) {
                if (v == 'edit') openEditor();
                if (v == 'delete') _confirmDelete(context, ref, t, slot, title);
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Row(children: [
                    const Icon(Icons.edit_rounded,
                        color: Color(0xFFFF9500), size: 19),
                    SizedBox(width: 2.5.w),
                    Text('تعديل', style: TextStyle(fontSize: 13.sp)),
                  ]),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(children: [
                    const Icon(Icons.delete_outline_rounded,
                        color: Color(0xFFD70015), size: 19),
                    SizedBox(width: 2.5.w),
                    Text('حذف',
                        style: TextStyle(
                            fontSize: 13.sp, color: const Color(0xFFD70015))),
                  ]),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Delete ────────────────────────────────────────────────────────────────

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    CoachWorkoutTemplate t,
    String slot,
    String title,
  ) async {
    final assigned = await ref
        .read(coachPlanRepositoryProvider)
        .assignedPlayerCount(t.id);
    if (!context.mounted) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text('حذف "$title"؟',
            style:
                TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800)),
        content: Text(
          assigned > 0
              // Say the number. "Will reach assigned players" is vague enough
              // that a coach can delete a workout from twenty live plans
              // thinking they are tidying up their own draft.
              ? 'رح ينحذف من القالب ومن خطة $assigned '
                  '${assigned == 1 ? 'لاعب مرتبط' : 'لاعبين مرتبطين'} فوراً.'
              : 'رح ينحذف من القالب. ما في لاعبين مرتبطين حالياً.',
          style: TextStyle(fontSize: 12.5.sp, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('إلغاء',
                style: TextStyle(
                    fontSize: 13.sp, color: const Color(0xFF8E8E93))),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('حذف',
                style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFFD70015))),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    try {
      await ref.read(coachPlanRepositoryProvider).removeTemplateDay(
            templateId: t.id,
            dayName: slot,
          );
      if (context.mounted) _toast(context, 'انحذف "$title".');
    } on StateError {
      // The repository refuses to empty a template — see removeTemplateDay.
      if (context.mounted) {
        _toast(
          context,
          'ما بتقدر تحذف آخر تمرين. إذا بدك تلغي القالب كله، احذفه من قوالبي.',
        );
      }
    } catch (_) {
      if (context.mounted) _toast(context, 'ما زبط الحذف. جرّب كمان مرة.');
    }
  }

  // ── Rename ────────────────────────────────────────────────────────────────

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    CoachWorkoutTemplate t,
  ) async {
    final ctrl = TextEditingController(text: t.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text('اسم القالب',
            style:
                TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 80, // matches the firestore rule on create
          style: TextStyle(fontSize: 14.sp),
          decoration: InputDecoration(
            hintText: 'مثلاً: قاما ٦ أيام',
            filled: true,
            fillColor: const Color(0xFFF2F2F7),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide: BorderSide.none,
            ),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('إلغاء',
                style: TextStyle(
                    fontSize: 13.sp, color: const Color(0xFF8E8E93))),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text('حفظ',
                style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFFFF9500))),
          ),
        ],
      ),
    );

    final clean = name?.trim() ?? '';
    if (clean.isEmpty || clean == t.name || !context.mounted) return;
    try {
      await ref
          .read(coachPlanRepositoryProvider)
          .renameTemplate(templateId: t.id, newName: clean);
    } catch (_) {
      if (context.mounted) _toast(context, 'ما زبطت إعادة التسمية.');
    }
  }

  void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: TextStyle(fontSize: 12.5.sp)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
