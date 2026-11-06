part of '../smart_workout_home_screen.dart';

extension _SlotReminder on SmartWorkoutHomeScreen {
  /// Day + time for one workout in "Left this week", and a notification with
  /// sound at that moment — delivered by the OS, so it rings with the app
  /// closed. Only the days still open this week are offered.
  Future<void> _pickSlotReminder(
    BuildContext context,
    WidgetRef ref,
    RoutineModel routine,
    List<DateTime> openDays,
    DateTime? current,
  ) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final setup = ref.read(splitSetupDataProvider).value;
    DateTime day = current != null
        ? DateTime(current.year, current.month, current.day)
        : openDays.first;
    if (!openDays.any((d) =>
        d.year == day.year && d.month == day.month && d.day == day.day)) {
      day = openDays.first;
    }
    TimeOfDay time = current != null
        ? TimeOfDay(hour: current.hour, minute: current.minute)
        : TimeOfDay(
            hour: setup?.reminderHour ?? ReminderDefaults.workoutTime.hour,
            minute:
                setup?.reminderMinute ?? ReminderDefaults.workoutTime.minute,
          );

    await showModalBottomSheet<void>(
      context: context,
      // Root navigator: the floating tab bar must not cover the sheet.
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) {
          final at = DateTime(
            day.year, day.month, day.day, time.hour, time.minute,
          );
          final inPast = !at.isAfter(DateTime.now());
          // One workout a day: another workout already booked on this day?
          final notifier = ref.read(workoutSlotRemindersProvider.notifier);
          final clashId = notifier.routineOnDay(day, except: routine.id);
          String? clashName;
          if (clashId != null) {
            for (final r in ref.read(remainingRoutinesProvider)) {
              if (r.id == clashId) clashName = r.routineName;
            }
          }
          return Container(
            decoration: BoxDecoration(
              color: Hp.ground,
              borderRadius: BorderRadius.vertical(top: Radius.circular(7.w)),
            ),
            padding: EdgeInsets.fromLTRB(
              5.w,
              1.4.h,
              5.w,
              MediaQuery.viewPaddingOf(sheetCtx).bottom + 2.h,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 11.w,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Hp.line,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
                SizedBox(height: 2.h),
                Row(
                  children: [
                    Container(
                      width: 11.w,
                      height: 11.w,
                      decoration: BoxDecoration(
                        color: Hp.orangeBg,
                        borderRadius: BorderRadius.circular(3.5.w),
                      ),
                      child: AppGlyph(
                        PhosphorIconsDuotone.alarm,
                        color: Hp.orangeText,
                        size: 18.sp,
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            L.t('Workout reminder', 'موعد التمرين'),
                            style: TextStyle(
                              fontSize: 17.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.ink,
                            ),
                          ),
                          Text(
                            routine.routineName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w600,
                              color: Hp.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 2.4.h),

                // Day
                Text(
                  L.t('Day', 'اليوم'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 1.h),
                Wrap(
                  spacing: 2.w,
                  runSpacing: 1.h,
                  children: [
                    for (final d in openDays)
                      GestureDetector(
                        onTap: () => setSheet(() => day = d),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: EdgeInsets.symmetric(
                            horizontal: 3.6.w,
                            vertical: 1.1.h,
                          ),
                          decoration: BoxDecoration(
                            color: (d.year == day.year &&
                                    d.month == day.month &&
                                    d.day == day.day)
                                ? Hp.ink
                                : Colors.white,
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: Hp.cardShadow,
                          ),
                          child: Text(
                            '${SmartWorkoutHomeScreen._dayFull(d, isAr)} ${d.day}',
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w800,
                              color: (d.year == day.year &&
                                      d.month == day.month &&
                                      d.day == day.day)
                                  ? Colors.white
                                  : Hp.ink,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: 2.2.h),

                // Time
                GestureDetector(
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: sheetCtx,
                      initialTime: time,
                      builder: (ctx, child) => Theme(
                        data: Theme.of(ctx).copyWith(
                          colorScheme: Theme.of(ctx).colorScheme.copyWith(
                            primary: Hp.orange,
                          ),
                        ),
                        child: child!,
                      ),
                    );
                    if (picked != null) setSheet(() => time = picked);
                  },
                  child: Container(
                    padding: EdgeInsets.all(4.w),
                    decoration: Hp.card,
                    child: Row(
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.clock,
                          color: Hp.orangeText,
                          size: 18.sp,
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Text(
                            L.t('Time', 'الوقت'),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.ink,
                            ),
                          ),
                        ),
                        Text(
                          SmartWorkoutHomeScreen._hhmm(at),
                          style: TextStyle(
                            fontSize: 20.sp,
                            fontWeight: FontWeight.w900,
                            color: Hp.ink,
                          ),
                        ),
                        SizedBox(width: 2.w),
                        AppGlyph(
                          PhosphorIconsDuotone.pencilSimple,
                          color: Hp.muted,
                          size: 15.sp,
                        ),
                      ],
                    ),
                  ),
                ),
                if (clashId != null) ...[
                  SizedBox(height: 1.h),
                  Container(
                    padding: EdgeInsets.all(3.w),
                    decoration: BoxDecoration(
                      color: Hp.warnBg,
                      borderRadius: BorderRadius.circular(3.5.w),
                    ),
                    child: Row(
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.info,
                          size: 15.sp,
                          color: Hp.warn,
                        ),
                        SizedBox(width: 2.w),
                        Expanded(
                          child: Text(
                            L.t(
                              'This day already has a reminder for ${clashName ?? 'another workout'} — saving moves the day to this workout.',
                              'هاد اليوم عليه موعد لـ ${clashName ?? 'تمرين تاني'} — إذا حفظت، بينتقل اليوم لهاد التمرين.',
                            ),
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700,
                              color: Hp.warn,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (inPast) ...[
                  SizedBox(height: 1.h),
                  Text(
                    L.t(
                      'That time has already passed — pick a later one.',
                      'هاد الوقت مرق — اختار وقت لاحق.',
                    ),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.danger,
                    ),
                  ),
                ],
                SizedBox(height: 2.4.h),

                // Save
                GestureDetector(
                  onTap: inPast
                      ? null
                      : () async {
                          // The other workout on this day gives it up.
                          if (clashId != null) await notifier.clear(clashId);
                          await ref
                              .read(workoutSlotRemindersProvider.notifier)
                              .set(
                                routine.id,
                                at,
                                title: L.t('⏰ Workout time!', '⏰ وقت تمرينك!'),
                                body: L.t(
                                  '${routine.routineName} — let\'s go!',
                                  '${routine.routineName} — يلا نبدأ!',
                                ),
                              );
                          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                behavior: SnackBarBehavior.floating,
                                content: Text(
                                  L.t(
                                    'Reminder set · ${SmartWorkoutHomeScreen._dayFull(at, false)} ${SmartWorkoutHomeScreen._hhmm(at)}',
                                    'تم ضبط التذكير · ${SmartWorkoutHomeScreen._dayFull(at, true)} ${SmartWorkoutHomeScreen._hhmm(at)}',
                                  ),
                                ),
                              ),
                            );
                          }
                        },
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(vertical: 2.h),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: inPast ? Hp.fill : Hp.orange,
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: inPast ? null : Hp.orangeShadow,
                    ),
                    child: Text(
                      L.t('Set reminder', 'اضبط التذكير'),
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w900,
                        // Navy: white on this orange is 2.8:1.
                        color: inPast ? Hp.muted : Hp.onOrange,
                      ),
                    ),
                  ),
                ),
                if (current != null) ...[
                  SizedBox(height: 1.h),
                  Center(
                    child: TextButton(
                      onPressed: () async {
                        await ref
                            .read(workoutSlotRemindersProvider.notifier)
                            .clear(routine.id);
                        if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                      },
                      child: Text(
                        L.t('Remove reminder', 'إلغاء التذكير'),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.danger,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  // ── Timeline pieces ─────────────────────────────────────────────────────────
}
