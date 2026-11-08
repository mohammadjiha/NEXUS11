part of '../../coach_player_detail_screen.dart';

extension _CoachPlanTabStateConfigRow on _CoachPlanTabState {
  Widget _configRow(String label, String value, DuoIcon icon) {
    return Row(
      children: [
        Container(
          width: 8.w,
          height: 8.w,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(2.w),
          ),
          alignment: Alignment.center,
          child: AppGlyph(icon, color: Colors.white, size: 14.sp),
        ),
        SizedBox(width: 3.w),
        Text(
          label,
          style: TextStyle(
            color: Colors.white54,
            fontSize: 14.sp,
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(width: 3.w),
        // Expanded (not Spacer) so a long value like the full training-days
        // list ("MON · TUE · WED · THU · FRI · SAT") wraps onto a second line
        // instead of overflowing the row off-screen.
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: Colors.white,
              fontSize: 16.sp,
              fontWeight: FontWeight.w700,
            ),
            textAlign: TextAlign.end,
          ),
        ),
      ],
    );
  }

  Widget _buildWeekStrip(List<WorkoutDay> plan) {
    if (plan.isEmpty) return const SizedBox();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: plan.map((day) {
          final isRest = day.isRest;
          return Container(
            width: 30.w,
            margin: EdgeInsetsDirectional.only(end: 2.5.w),
            padding: EdgeInsets.all(3.w),
            decoration: BoxDecoration(
              color: isRest ? Hp.fill : Colors.white,
              borderRadius: BorderRadius.circular(3.5.w),
              border: Border.all(
                color: isRest
                    ? Hp.line
                    : Hp.ink.withValues(alpha: 0.15),
                width: isRest ? 0.5 : 1.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  day.dayName,
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.muted,
                  ),
                ),
                SizedBox(height: 0.8.h),
                Text(
                  isRest ? 'rest_day_short_label'.tr(context) : day.title,
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1.h),
                AppGlyph(
                  isRest ? PhosphorIconsDuotone.couch : PhosphorIconsDuotone.barbell,
                  size: 14.sp,
                  color: isRest
                      ? Hp.muted
                      : Hp.ink,
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Future<void> _showSaveTemplateSheet(CoachPlan plan) async {
    final coach = ref.read(currentUserModelProvider).asData?.value;
    final authUser = ref.read(authStateProvider).asData?.value;
    final gymId = coach?.gymId ?? widget.player.gymId;
    final coachId = coach?.uid ?? authUser?.uid;
    if (gymId == null || gymId.isEmpty || coachId == null || coachId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.t("Couldn't identify the club or the coach account", 'تعذر تحديد النادي أو حساب المدرب'))),
      );
      return;
    }

    final defaultName = L.t("${widget.player.firstName ?? ''} plan", 'جدول ${widget.player.firstName ?? ''}').trim();
    final nameCtrl = TextEditingController(
      text: defaultName.isEmpty ? L.t('Group plan', 'جدول جماعي') : defaultName,
    );
    final name = await showModalBottomSheet<String>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          5.w,
          2.h,
          5.w,
          MediaQuery.of(ctx).viewInsets.bottom +
              MediaQuery.of(ctx).viewPadding.bottom +
              3.h,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 4,
                decoration: BoxDecoration(
                  color: Hp.line,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            SizedBox(height: 2.h),
            Text(
              L.t('Save plan as a template', 'حفظ جدول كقالب'),
              style: TextStyle(
                fontSize: 18.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 1.h),
            SizedBox(
              height: 7.h,
              child: TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: '\u0627\u0633\u0645 \u0627\u0644\u0642\u0627\u0644\u0628',
                  hintText: '\u0645\u062B\u0627\u0644: \u062C\u062F\u0648\u0644 A \u0644\u0644\u0645\u0628\u062A\u062F\u0626\u064A\u0646',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
              ),
            ),
            SizedBox(height: 2.h),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx, nameCtrl.text.trim()),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.ink,
                  padding: EdgeInsets.symmetric(vertical: 1.8.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
                child: Text(
                  L.t('Save template', 'حفظ القالب'),
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    // Defer disposal: showModalBottomSheet's future resolves as the close
    // animation STARTS, so the still-animating TextField would touch a disposed
    // controller if we dispose synchronously here — that's the crash that took
    // the whole app to the error screen on the 2nd save. Wait past the exit
    // animation, then dispose. (Disposing a standalone controller later is
    // always safe.)
    Future.delayed(const Duration(milliseconds: 500), nameCtrl.dispose);
    if (name == null || name.isEmpty) return;

    _rebuild(() => _savingTemplate = true);
    try {
      await ref
          .read(coachPlanRepositoryProvider)
          .saveTemplateFromPlan(
            name: name,
            gymId: gymId,
            coachId: coachId,
            plan: plan,
          );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(L.t('Template saved', 'تم حفظ القالب'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(L.t("Couldn't save the template: $e", 'تعذر حفظ القالب: $e'))));
      }
    } finally {
      if (mounted) _rebuild(() => _savingTemplate = false);
    }
  }

  Future<void> _showPushTemplateSheet() async {
    final players =
        ref.read(coachMembersProvider).asData?.value ?? const <UserModel>[];
    await showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => _PushWorkoutTemplateSheet(players: players),
    );
  }

  Future<void> _setPlayerCoachLock(bool locked) async {
    try {
      await ref.read(coachPlanRepositoryProvider).setCoachPlanLock(
            playerId: widget.player.uid,
            locked: locked,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            locked
                ? L.t("The player is locked to the coach's plan", 'تم قفل اللاعب على خطة المدرب')
                : L.t('The player can now edit and choose', 'تم السماح للاعب بالتعديل والاختيار'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.t("Couldn't update the player's permission: $e", 'تعذر تحديث صلاحية اللاعب: $e'))),
      );
    }
  }

  void _showEditSheet(BuildContext context, SplitSetupData current) {
    showModalBottomSheet<void>(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EditPlanSheet(
        player: widget.player,
        current: current,
        onSaved: () {
          // StreamProviders auto-update from Firestore — no manual invalidation needed
        },
      ),
    );
  }
}
