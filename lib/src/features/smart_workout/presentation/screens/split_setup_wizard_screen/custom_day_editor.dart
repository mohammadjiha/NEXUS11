part of '../split_setup_wizard_screen.dart';

extension _CustomDayEditor on _SplitSetupWizardScreenState {
  Widget _buildCustomDayEditor(String dayLabel, SplitSetupData setupData) {
    final selected = setupData.customDayMuscles[dayLabel] ?? const <String>[];
    return Container(
      margin: EdgeInsets.fromLTRB(4.8.w, 0, 4.8.w, 1.5.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Hp.ground,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                _dayName(dayLabel),
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
              const Spacer(),
              Text(
                selected.isEmpty
                    ? (_isAr ? 'اختر العضلات' : 'Pick muscles')
                    : '${selected.length} ${_isAr ? 'عضلة' : 'selected'}',
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                  color: Hp.muted,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: _SplitSetupWizardScreenState._customMuscleOptions.map((mg) {
              final isSel = selected.contains(mg);
              return GestureDetector(
                onTap: () => _onCustomMuscleTap(dayLabel, mg, isSel, setupData),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 0.8.h,
                  ),
                  decoration: BoxDecoration(
                    color: isSel ? Hp.ink : Colors.white,
                    borderRadius: BorderRadius.circular(5.w),
                    border: Border.all(
                      color: isSel
                          ? Hp.ink
                          : Hp.faint,
                    ),
                  ),
                  child: Text(
                    _muscleLabel(mg),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: isSel ? Colors.white : Hp.inkSoft,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildAssignedDayRow(
    String dayLabel,
    String title,
    List<Map<String, dynamic>> tags,
    String? routineName,
    String? routineId,
  ) {
    return GestureDetector(
      onTap: () {
        if (routineId != null) _showRoutineDetails(routineId, context);
      },
      child: Container(
        margin: EdgeInsetsDirectional.only(bottom: 1.h, start: 4.8.w, end: 4.8.w),
        padding: EdgeInsets.all(3.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.5.w),
        ),
        child: Row(
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: _getCategoryBgColor(
                  tags.isNotEmpty ? (tags.first['name'] as String) : '',
                ),
                borderRadius: BorderRadius.circular(2.5.w),
              ),
              alignment: Alignment.center,
              child: Text(
                dayLabel.substring(0, 3),
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                  color: _getCategoryTextColor(
                    tags.isNotEmpty ? (tags.first['name'] as String) : '',
                  ),
                ),
              ),
            ),
            SizedBox(width: 3.5.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  if (routineName != null) ...[
                    SizedBox(height: 0.3.h),
                    Text(
                      _isAr ? 'المعين: $routineName' : 'Assigned: $routineName',
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: Hp.orange,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  SizedBox(height: 0.8.h),
                  Wrap(
                    spacing: 1.5.w,
                    runSpacing: 1.5.w,
                    children: tags
                        .map(
                          (t) => Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.5.w,
                              vertical: 0.4.h,
                            ),
                            decoration: BoxDecoration(
                              color: t['bg'] as Color,
                              borderRadius: BorderRadius.circular(2.w),
                            ),
                            child: Text(
                              t['name'] as String,
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w800,
                                color: t['c'] as Color,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ),
            AppGlyph(
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              color: Hp.faint,
              size: 18.sp,
            ),
          ],
        ),
      ),
    );
  }

  // ─── STEP 4 ─────────────────────────────────────────────────────────────────

  /// The AI builds the plan as soon as the player reaches this page, from
  /// every answer; the rule engine's plan shows meanwhile, and stays if the
  /// AI can't answer. Not for «ابنِ بنفسك», which the player builds.
  void _autoBuildAi() {
    if (!FeatureFlags.aiPlanBuilder) return;
    final setup = ref.read(splitSetupDataProvider).value;
    if (setup == null || setup.splitType == 'custom') return;
    final saved = ref.read(aiWorkoutPlanProvider).asData?.value;
    if (saved?.signature == ref.read(aiPlanSignatureProvider)) return;
    _runAi();
  }

  Future<void> _runAi() async {
    if (ref.read(aiPlanGeneratingProvider)) return;
    final built = await generateAiWorkoutPlan(ref);
    if (!built && mounted) {
      // The plan below is the regular one; say so rather than letting the
      // button pretend the AI built it.
      AppSnackbar.warning(
        context,
        _isAr
            ? 'الذكاء مش متاح هلأ — خطتك مبنية بالطريقة العادية.'
            : 'AI is unavailable right now — your plan uses the standard builder.',
      );
    }
  }

  /// "Let AI build my workouts" — builds it again (the plan preview below
  /// updates by itself). Hidden for the fully-manual "Build My Own" split.
  /// Any failure/slow AI falls back to the instant rule engine, so the button
  /// can never leave the user stuck.
  Widget _buildAiGenerateButton(BuildContext context, SplitSetupData setupData) {
    if (!FeatureFlags.aiPlanBuilder || setupData.splitType == 'custom') {
      return const SizedBox.shrink();
    }
    final generating = ref.watch(aiPlanGeneratingProvider);
    final built = ref.watch(aiWorkoutPlanProvider).asData?.value?.signature ==
        ref.watch(aiPlanSignatureProvider);
    return Padding(
      padding: EdgeInsets.fromLTRB(4.8.w, 0.5.h, 4.8.w, 0.5.h),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: generating ? null : _runAi,
          style: ElevatedButton.styleFrom(
            backgroundColor: Hp.orange,
            foregroundColor: Colors.white,
            padding: EdgeInsets.symmetric(vertical: 1.7.h),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99)),
          ),
          icon: generating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2))
              : const AppGlyph(PhosphorIconsDuotone.sparkle, size: 18),
          label: Text(
            generating
                ? (_isAr ? 'الذكاء يبني خطتك…' : 'AI is building…')
                : built
                    ? (_isAr
                        ? 'بُنيت بالذكاء — أعد البناء'
                        : 'AI-built — rebuild')
                    : (_isAr
                        ? 'دع الذكاء يبني تماريني'
                        : 'Let AI build my workouts'),
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }
}
