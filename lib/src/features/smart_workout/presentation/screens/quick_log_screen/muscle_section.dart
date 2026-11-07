part of '../quick_log_screen.dart';

extension _QuickLogScreenStateMuscleSection on _QuickLogScreenState {
  Widget _buildMuscleSection(
    BuildContext context,
    String mg,
    List<RoutineModel> routineOptions,
  ) {
    final manual = _manualExercises[mg] ?? const <RoutineExercise>[];
    // A ready-made routine and manual exercises are mutually exclusive per
    // muscle group — once one method is chosen for this muscle, the other
    // method is dimmed (but tapping it still explains why, via
    // _showExclusiveMethodMessage / the checks in _toggleRoutine and
    // _openExercisePicker).
    final bool routineSelectedForMg = _selectedRoutineIds.any(
      (id) => _routineLookup[id]?.category == mg,
    );
    final bool manualLocksRoutines = manual.isNotEmpty;
    return Container(
      margin: EdgeInsets.only(bottom: 2.5.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _isAr ? _muscleLabelAr(mg) : mg,
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
              GestureDetector(
                onTap: () => _openExercisePicker(context, mg),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 0.8.h,
                  ),
                  decoration: BoxDecoration(
                    color: routineSelectedForMg
                        ? Hp.faint
                        : Hp.ink,
                    borderRadius: BorderRadius.circular(2.5.w),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(
                        PhosphorIconsDuotone.plus,
                        color: Colors.white,
                        size: 14.sp,
                      ),
                      SizedBox(width: 1.w),
                      Text(
                        _isAr ? 'أضف تمرين' : 'Add exercise',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          if (routineOptions.isEmpty && manual.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 1.h),
              child: Text(
                'no_routines_found'.tr(context),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: Hp.muted,
                ),
              ),
            ),
          ...routineOptions.map(
            (routine) =>
                _routineCard(routine, context, locked: manualLocksRoutines),
          ),
          ...manual.asMap().entries.map(
            (entry) => _manualExerciseCard(mg, entry.key, entry.value),
          ),
        ],
      ),
    );
  }

  Widget _routineCard(
    RoutineModel routine,
    BuildContext context, {
    bool locked = false,
  }) {
    final bool isSelected = _selectedRoutineIds.contains(routine.id);
    return GestureDetector(
      onTap: () => _toggleRoutine(routine, context),
      child: Opacity(
        opacity: locked && !isSelected ? 0.45 : 1.0,
        child: Container(
          margin: EdgeInsets.only(bottom: 1.5.h),
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFFF4F9FF) : Colors.white,
            borderRadius: BorderRadius.circular(3.5.w),
            border: Border.all(
              color: isSelected
                  ? Hp.blue
                  : Hp.line,
              width: isSelected ? 2.0 : 0.5,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 12.w,
                height: 12.w,
                decoration: BoxDecoration(
                  color: isSelected
                      ? Hp.blue
                      : Hp.fill,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.barbell,
                  color: isSelected ? Colors.white : Hp.muted,
                  size: 18.sp,
                ),
              ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    routine.routineName,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                      letterSpacing: -0.3,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    '${routine.exercises.length} ${'exercises_label'.tr(context)} · ${routine.category}',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Container(
                width: 6.w,
                height: 6.w,
                decoration: const BoxDecoration(
                  color: Hp.blue,
                  shape: BoxShape.circle,
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.check,
                  color: Colors.white,
                  size: 14.sp,
                ),
              )
            else
              AppGlyph(
                PhosphorIconsDuotone.circle,
                color: Hp.faint,
                size: 18.sp,
              ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _manualExerciseCard(String mg, int index, RoutineExercise ex) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: const Color(0xFFF4FFF6),
        borderRadius: BorderRadius.circular(3.5.w),
        border: Border.all(color: Hp.good),
      ),
      child: Row(
        children: [
          Container(
            width: 12.w,
            height: 12.w,
            decoration: BoxDecoration(
              color: Hp.good,
              borderRadius: BorderRadius.circular(3.w),
            ),
            child: const AppGlyph(
              PhosphorIconsDuotone.barbell,
              color: Colors.white,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: GestureDetector(
              onTap: () => _editManualExercise(mg, index, ex),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ex.shownName,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    '${ex.sets} × ${ex.reps} · ${ref.read(weightUnitProvider).withUnit(ex.weight)}',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          GestureDetector(
            onTap: () => _rebuild(
              () => _manualExercises[mg]?.removeAt(index),
            ),
            child: AppGlyph(
              PhosphorIconsDuotone.x,
              color: Hp.muted,
              size: 18.sp,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveTemplate(BuildContext context) async {
    final combined = _combinedExercises();
    if (combined.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('select_routine_first'.tr(context))),
      );
      return;
    }

    final defaultName = _isAr ? 'تمرين مخصص' : 'Custom Workout';
    final nameCtrl = TextEditingController(text: defaultName);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(
          'save_as_template'.tr(context),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
            color: Hp.ink,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'give_template_name'.tr(context),
              style: TextStyle(fontSize: 14.sp, color: Hp.muted),
            ),
            SizedBox(height: 1.5.h),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: 'template_name'.tr(context),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 3.w,
                  vertical: 1.2.h,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2.5.w),
                  borderSide: const BorderSide(color: Hp.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2.5.w),
                  borderSide: const BorderSide(color: Hp.blue),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'cancel'.tr(context),
              style: TextStyle(fontSize: 14.sp, color: Hp.muted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'save_capital'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: Hp.blue,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('not_signed_in'.tr(context))));
      return;
    }

    final routineId = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    final name = nameCtrl.text.trim().isEmpty
        ? defaultName
        : nameCtrl.text.trim();

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('templates')
          .add({
            'name': name,
            'routineId': routineId,
            'routineName': name,
            'category': _selectedMuscles.join(' + '),
            'muscles': _selectedMuscles,
            'exercises': combined.map((e) => e.toJson()).toList(),
            'createdAt': FieldValue.serverTimestamp(),
          });
      if (mounted && context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('template_saved'.tr(context))));
      }
    } catch (e) {
      if (mounted && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${'failed_to_save'.tr(context)} $e')),
        );
      }
    }
  }

  Widget _buildSaveTemplate(BuildContext context) {
    final hasExercises = _combinedExercises().isNotEmpty;
    return GestureDetector(
      onTap: () => _saveTemplate(context),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.4.w),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
        decoration: BoxDecoration(
          color: hasExercises ? const Color(0xFFF4F9FF) : Hp.fill,
          borderRadius: BorderRadius.circular(4.w),
          border: Border.all(
            color: hasExercises
                ? Hp.blue.withValues(alpha: 0.3)
                : Hp.line,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 9.w,
              height: 9.w,
              decoration: BoxDecoration(
                color: hasExercises
                    ? Hp.blue
                    : Hp.faint,
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.bookmarkSimple,
                color: Colors.white,
                size: 16.sp,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'save_as_template'.tr(context),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: hasExercises
                          ? Hp.blue
                          : Hp.muted,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    hasExercises
                        ? (_isAr
                            ? 'احفظ هالتمرين المخصص عشان تستعمله بسرعة المرة الجاية'
                            : 'Save this custom workout for next time')
                        : 'select_routine_first'.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600,
                      color: hasExercises
                          ? Hp.blue.withValues(alpha: 0.6)
                          : Hp.faint,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            AppGlyph(
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              color: hasExercises
                  ? Hp.blue
                  : Hp.faint,
              size: 18.sp,
            ),
          ],
        ),
      ),
    );
  }
}
