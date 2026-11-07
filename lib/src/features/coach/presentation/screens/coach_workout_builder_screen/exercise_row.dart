part of '../coach_workout_builder_screen.dart';

extension _CoachWorkoutBuilderScreenStateExerciseRow on _CoachWorkoutBuilderScreenState {
  Widget _exerciseRow(int i, RoutineExercise ex) {
    return Container(
      // Key by name AND position: ReorderableListView needs each child
      // uniquely keyed, and a coach can legitimately add the same exercise
      // twice in one day (say, a drop set opener and a finisher).
      key: ValueKey('${ex.name}_$i'),
      margin: EdgeInsets.only(bottom: NxSpace.sm),
      padding: EdgeInsets.all(NxSpace.sm),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Explicit handle rather than buildDefaultDragHandles.
              //
              // The default makes a long-press anywhere on the row start a
              // drag, and this row is mostly tap targets — the name and the
              // pencil open the reps editor, and the bin deletes. A coach
              // resting a thumb while reading would pick the exercise up.
              // A handle says where to grab and leaves the rest alone.
              ReorderableDragStartListener(
                index: i,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(end: 1.w),
                  child: AppGlyph(
                    PhosphorIconsDuotone.dotsSixVertical,
                    size: 18.sp,
                    color: Hp.faint,
                  ),
                ),
              ),
              // Its place in the order the player trains in.
              Container(
                width: 6.5.w,
                height: 6.5.w,
                margin: EdgeInsetsDirectional.only(end: 2.w),
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: Hp.ink, shape: BoxShape.circle),
                child: Text('${i + 1}',
                    style: NxType.caption.copyWith(color: Colors.white, fontWeight: NxType.strong)),
              ),
              // Watch the exercise from inside the template too.
              //
              // The picker now has this button, but a coach revisiting a
              // template they built weeks ago is in exactly the same
              // position — a name, and no way to check what it is without
              // leaving the editor.
              GestureDetector(
                onTap: () => ExerciseVideoSheet.show(context, ex.name),
                child: Padding(
                  padding: EdgeInsetsDirectional.only(end: 1.w),
                  child: AppGlyph(PhosphorIconsDuotone.playCircle,
                      size: 19.sp, color: Hp.faint),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => _editRepsWeight(i),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Stored raw, shown clean — every name in the library
                      // ends with " Video Exercise Guide", left there by
                      // whatever scraped it. This screen and the picker below
                      // were the last two places in the app still showing it,
                      // so the coach built plans out of names no other screen
                      // displayed that way.
                      Text(ex.shownName,
                          style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: Hp.ink)),
                      if ((ex.displayName ?? '').trim().isNotEmpty)
                        Text(
                          cleanExerciseName(ex.name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11.sp,
                              color: Hp.muted),
                        ),
                      SizedBox(height: 0.3.h),
                      Text(
                        '${ex.reps}${ex.muscleGroup != null ? ' · ${ex.muscleGroup}' : ''}${ex.weight > 0 ? ' · ${ref.read(weightUnitProvider).withUnit(ex.weight)}' : ''}',
                        style: TextStyle(
                            fontSize: 12.sp, color: Hp.muted),
                      ),
                    ],
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => _editRepsWeight(i),
                child: Container(
                  padding: EdgeInsets.all(1.5.w),
                  margin: EdgeInsets.only(right: 1.5.w),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(1.5.w),
                  ),
                  child: AppGlyph(PhosphorIconsDuotone.pencilSimple,
                      color: Hp.ink, size: 16.sp),
                ),
              ),
              GestureDetector(
                onTap: () => _removeAt(i),
                child: AppGlyph(PhosphorIconsDuotone.trash,
                    color: Hp.danger, size: 20.sp),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          // NEXUS Scan: the machine it needs and what the player may use
          // instead.
          GestureDetector(
            onTap: () => _editMachine(i),
            child: Container(
              width: double.infinity,
              margin: EdgeInsets.only(bottom: 1.h),
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.9.h),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Row(
                children: [
                  AppGlyph(PhosphorIconsDuotone.qrCode,
                      size: 15.sp, color: Hp.inkSoft),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      [
                        ex.machineType == null
                            ? (_isAr ? 'أي جهاز مناسب' : 'Any machine that fits')
                            : machineTypeName(machineTypeOf(
                                ref.read(machineTypesProvider).asData?.value,
                                ex.machineType!)),
                        _isAr
                            ? '${ex.alternatives.length} بدائل مسموحة'
                            : '${ex.alternatives.length} allowed alternatives',
                      ].join(' · '),
                      style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: Hp.inkSoft),
                    ),
                  ),
                  Text(_isAr ? 'الجهاز والبدائل' : 'Machine & alternatives',
                      style: TextStyle(
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.orangeText)),
                ],
              ),
            ),
          ),
          _machineInfoRow(i, ex),
          Row(
            children: [
              Text('${_isAr ? 'مجموعات' : 'Sets'}: ',
                  style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600,
                      color: Hp.inkSoft)),
              _stepBtn(PhosphorIconsDuotone.minus, () => _setSets(i, -1)),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 3.w),
                child: Text('${ex.sets}',
                    style: TextStyle(
                        fontSize: 16.sp, fontWeight: FontWeight.w800)),
              ),
              _stepBtn(PhosphorIconsDuotone.plus, () => _setSets(i, 1)),
            ],
          ),
        ],
      ),
    );
  }

  /// «معلومات الجهاز» under the exercise: what the player will see, or an
  /// invitation to add it. Info from another club counts as none.
  Widget _machineInfoRow(int i, RoutineExercise ex) {
    final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
    final info = (ex.machineInfo?.shownIn(gymId) ?? false) ? ex.machineInfo : null;
    final summary = info == null
        ? (_isAr ? 'بدون معلومات جهاز' : 'No machine info')
        : [
            if (info.number.isNotEmpty)
              _isAr ? 'جهاز ${info.number}' : 'Machine ${info.number}',
            if (info.location.isNotEmpty) info.location,
            if (info.number.isEmpty && info.location.isEmpty)
              info.photoUrl.isNotEmpty
                  ? (_isAr ? 'صورة الجهاز' : 'Machine photo')
                  : (_isAr ? 'ملاحظة للاعب' : 'Note for the player'),
          ].join(' · ');
    return GestureDetector(
      onTap: () => _editMachineInfo(i),
      child: Container(
        width: double.infinity,
        margin: EdgeInsets.only(bottom: 1.h),
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.9.h),
        decoration: BoxDecoration(
          color: info == null ? Hp.fill : Hp.blueBg,
          borderRadius: BorderRadius.circular(2.w),
        ),
        child: Row(
          children: [
            AppGlyph(PhosphorIconsDuotone.mapPin,
                size: 15.sp,
                color: info == null ? Hp.inkSoft : Hp.blueText),
            SizedBox(width: 2.w),
            Expanded(
              child: Text(
                summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: info == null ? Hp.inkSoft : Hp.blueText),
              ),
            ),
            Text(
                info == null
                    ? (_isAr ? 'أضف معلومات الجهاز' : 'Add machine info')
                    : (_isAr ? 'معلومات الجهاز' : 'Machine info'),
                style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.orangeText)),
          ],
        ),
      ),
    );
  }

  Widget _stepBtn(DuoIcon icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 8.w,
        height: 8.w,
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.w),
          border: Border.all(color: Hp.line),
        ),
        child: AppGlyph(icon, size: 16.sp, color: Hp.ink),
      ),
    );
  }
}
