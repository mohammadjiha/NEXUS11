part of '../active_session_screen.dart';

extension _TopBarAndTools on _ActiveSessionScreenState {
  /// [ActiveSessionScreen.practice]: the coach mark on the first set, then
  /// "that's it" and on with the tour.
  Widget _buildPracticeCoach() {
    if (!_practiceLogged) {
      return TourSpotlight(
        key: const ValueKey('practice-log'),
        target: _practiceRow,
        title: L.t('Log your first set', 'سجّل أول جولة'),
        body: L.t(
          'Set the weight and the reps you did, then tap «Log the set». It is a practice — nothing is saved.',
          'حدّد الوزن والعدّات اللي عملتها، وبعدين اضغط «سجّل الجولة». هاي تجربة — ما رح ينحفظ شي.'),
        onSkip: () => context.pop(false),
      );
    }
    return TourSpotlight(
      key: const ValueKey('practice-done'),
      target: _practiceRow,
      targetTappable: false,
      title: L.t('That\'s how you log a set', 'هيك بتسجّل كل جولة'),
      body: L.t(
        'In a real workout the rest timer starts by itself after each set, and «Not for me» swaps an exercise that doesn\'t suit you.',
        'بالتمرين الحقيقي، بعد كل جولة مؤقت الراحة بيشتغل لحاله، و«ما بناسبني» بيبدّل أي تمرين ما بناسبك.'),
      action: FilledButton(
        onPressed: () => context.pop(true),
        style: FilledButton.styleFrom(backgroundColor: Hp.orange),
        child: Text(L.t('Continue the tour', 'كمّل الجولة'),
            style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
                color: Hp.onOrange)),
      ),
    );
  }

  // ── Presentation helpers ──────────────────────────────────────────────────

  // Names on screen come from RoutineExercise.shownName: the coach's label
  // when there is one, otherwise the library name without its
  // "Video Exercise Guide" suffix. Lookups still use the stored name.

  /// Latin digits come from a fallback face (Tajawal ships none), so every
  /// numeral that has to sit dead-centre in a box forces its own strut.
  StrutStyle _numStrut(double size) => StrutStyle(
    fontSize: size,
    height: 1.0,
    leading: 0,
    forceStrutHeight: true,
    leadingDistribution: TextLeadingDistribution.even,
  );

  Widget _statChip({
    required DuoIcon icon,
    required String text,
    required Color fg,
    required Color bg,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.6.h),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppGlyph(icon, size: 13.sp, color: fg),
          SizedBox(width: 1.2.w),
          Text(
            text,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w900,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  // ── Top bar ───────────────────────────────────────────────────────────────

  /// The live header, after Bevel: the session clock big at the start — the
  /// one number a player glances at all session long — with what we train
  /// under it, and «إنهاء» and ⋯ at the end.
  ///
  /// Pause moved here from the bottom bar: into ⋯, and onto the clock
  /// itself, which goes grey with a pause mark while stopped.
  Widget _buildTopBar(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final live = !widget.isViewOnly && !widget.practice;
    final category = localizeWorkoutLabel(widget.routine.category, lang);
    final name = localizeWorkoutLabel(widget.routine.routineName, lang);
    return Padding(
      padding: EdgeInsets.fromLTRB(4.4.w, 1.h, 4.4.w, 0.4.h),
      child: Row(
        children: [
          // arrow_back_rounded mirrors itself under RTL.
          _circleButton(
            icon: PhosphorIconsDuotone.arrowLeft,
            label: L.t('Back', 'رجوع'),
            onTap: () => context.pop(),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Consumer(
                  builder: (context, ref, _) {
                    final time = ref.watch(formattedTimeProvider);
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: live ? _togglePause : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            time,
                            textDirection: TextDirection.ltr,
                            strutStyle: _numStrut(27.sp),
                            style: TextStyle(
                              fontSize: 27.sp,
                              fontWeight: FontWeight.w900,
                              color: _isPaused ? Hp.muted : Hp.ink,
                              height: 1.0,
                              letterSpacing: -0.8,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          SizedBox(width: 2.w),
                          // Orange dot while running, a pause mark stopped.
                          if (_isPaused)
                            AppGlyph(
                              PhosphorIconsDuotone.pauseCircle,
                              size: 17.sp,
                              color: Hp.muted,
                            )
                          else
                            Container(
                              width: 2.2.w,
                              height: 2.2.w,
                              decoration: BoxDecoration(
                                color: Hp.orange,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Hp.orange.withValues(alpha: 0.6),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
                SizedBox(height: 0.5.h),
                Text(
                  _isPaused
                      ? L.t('Paused · tap the clock to resume',
                          'متوقف · اضغط الساعة لتكمل')
                      : category == name
                      ? category
                      : '$category · $name',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: _isPaused ? Hp.orangeText : Hp.muted,
                  ),
                ),
              ],
            ),
          ),
          if (live) ...[
            SizedBox(width: 2.w),
            // Soft, not solid: ending is not the thing to do next.
            GestureDetector(
              onTap: () => _confirmFinish(context),
              child: Container(
                height: 11.w,
                padding: EdgeInsets.symmetric(horizontal: 4.4.w),
                decoration: BoxDecoration(
                  color: Hp.orangeBg,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: Hp.orange.withValues(alpha: 0.25),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  'finish'.tr(context),
                  style: TextStyle(
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.orangeText,
                  ),
                ),
              ),
            ),
          ],
          SizedBox(width: 2.w),
          _sessionMenu(context),
        ],
      ),
    );
  }

  /// White circle for the top bar's controls.
  Widget _circleButton({
    required DuoIcon icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 11.w,
          height: 11.w,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: Hp.cardShadow,
          ),
          child: AppGlyph(icon, size: 16.sp, color: Hp.ink),
        ),
      ),
    );
  }

  void _togglePause() {
    _rebuild(() => _isPaused = !_isPaused);
    if (_isPaused) {
      ref.read(activeSessionTimerProvider.notifier).pause();
    } else {
      ref.read(activeSessionTimerProvider.notifier).resume();
    }
  }

  /// ⋯ — the session menu: pause, kg | lb, this exercise's rest, the plate
  /// calculator and «why this exercise». Every entry calls what the screen
  /// already had; they used to be spread over the sets card and the panel.
  Widget _sessionMenu(BuildContext context) {
    final live = !widget.isViewOnly && !widget.practice;
    final rest = _restDurations[_currentExerciseIndex] ?? 90;

    PopupMenuItem<String> item(
      String value,
      DuoIcon icon,
      String label, {
      Widget? trailing,
      String? image,
    }) {
      return PopupMenuItem<String>(
        value: value,
        height: 6.h,
        child: Row(
          children: [
            image != null
                ? AppIcon(image, size: 22.sp)
                : AppGlyph(icon, size: 17.sp, color: Hp.ink),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      );
    }

    // kg | lb with the one in use filled, like the old switch.
    Widget unitBadge() {
      Widget seg(WeightUnit u) => Container(
        padding: EdgeInsets.symmetric(horizontal: 2.4.w, vertical: 0.4.h),
        decoration: BoxDecoration(
          color: _unit == u ? Hp.ink : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          u.label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w800,
            color: _unit == u ? Colors.white : Hp.muted,
          ),
        ),
      );
      return Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          children: [seg(WeightUnit.kg), seg(WeightUnit.lb)],
        ),
      );
    }

    return PopupMenuButton<String>(
      tooltip: L.t('More', 'المزيد'),
      color: Colors.white,
      elevation: 12,
      shadowColor: Hp.ink.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5.w)),
      position: PopupMenuPosition.under,
      onSelected: (v) {
        switch (v) {
          case 'pause':
            _togglePause();
          case 'unit':
            // The same path as the kg | lb switch: convert what is typed,
            // then flip the unit.
            final from = _unit;
            final to = from == WeightUnit.kg ? WeightUnit.lb : WeightUnit.kg;
            _convertAllFields(from, to);
            ref.read(weightUnitProvider.notifier).set(to);
          case 'rest':
            _showRestDurationPicker(context);
          case 'plates':
            PlateCalculatorSheet.show(context);
          case 'why':
            _showWhy();
        }
      },
      itemBuilder: (context) => [
        if (live)
          item(
            'pause',
            _isPaused ? PhosphorIconsDuotone.play : PhosphorIconsDuotone.pause,
            _isPaused
                ? L.t('Resume workout', 'كمّل التمرين')
                : L.t('Pause workout', 'إيقاف مؤقت للتمرين'),
          ),
        item(
          'unit',
          PhosphorIconsDuotone.scales,
          L.t('Unit', 'الوحدة'),
          trailing: unitBadge(),
        ),
        if (live)
          item(
            'rest',
            PhosphorIconsDuotone.timer,
            '${L.t('Rest time', 'وقت الراحة')} · \u2066${_fmtRest(rest)}\u2069',
            image: AppIcons.restTimer,
          ),
        if (!widget.practice)
          item(
            'plates',
            PhosphorIconsDuotone.calculator,
            L.t('Plates', 'حاسبة الأوزان'),
            image: AppIcons.plateCalculator,
          ),
        item(
          'why',
          PhosphorIconsDuotone.question,
          L.t('Why this exercise?', 'ليش هاد التمرين؟'),
        ),
      ],
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: Hp.cardShadow,
        ),
        child: AppGlyph(PhosphorIconsDuotone.dotsThree, size: 18.sp, color: Hp.ink),
      ),
    );
  }

  // ── Exercise strip ────────────────────────────────────────────────────────

  /// Where this exercise sits in the session: which of how many, one
  /// segment per exercise (done, now, to come) and the arrows between them.
  /// It used to sit at the bottom of the photo card.
  Widget _buildExerciseStrip() {
    final count = _exercises.length;

    Widget arrow(DuoIcon icon, String label, VoidCallback onTap) => Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: Hp.cardShadow,
          ),
          child: AppGlyph(icon, size: 17.sp, color: Hp.inkSoft),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(4.4.w, 1.4.h, 4.4.w, 1.4.h),
      child: Row(
        children: [
          Text(
            // Isolated, or "1 / 7" reads "7 / 1".
            '\u2066${_currentExerciseIndex + 1} / $count\u2069',
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w900,
              color: Hp.muted,
            ),
          ),
          SizedBox(width: 2.6.w),
          Expanded(
            child: Row(
              children: List.generate(count, (index) {
                Color color = Hp.line;
                if (index < _currentExerciseIndex) color = Hp.good;
                if (index == _currentExerciseIndex) color = Hp.orange;
                return Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                );
              }),
            ),
          ),
          SizedBox(width: 2.6.w),
          // chevron_left/right mirror under RTL on their own.
          arrow(
            PhosphorIconsDuotone.caretLeft,
            L.t('Previous exercise', 'التمرين السابق'),
            _prevExercise,
          ),
          SizedBox(width: 1.6.w),
          arrow(
            PhosphorIconsDuotone.caretRight,
            L.t('Next exercise', 'التمرين التالي'),
            _nextExercise,
          ),
        ],
      ),
    );
  }

  // ── Tools ─────────────────────────────────────────────────────────────────

  /// What the player may reach for on this exercise, in one row inside the
  /// card: watch the form, the club's machine info, a spot, NEXUS Scan,
  /// «not for me». Scrolls sideways rather than wrapping.
  Widget _buildToolsRow() {
    final current = _exercises[_currentExerciseIndex];
    final info = visibleMachineInfo(ref, current);
    final machine = _machineOf[_currentExerciseIndex];

    Widget tool(
      DuoIcon icon,
      String label,
      VoidCallback onTap, {
      bool lit = false,
      bool primary = false,
      String? image,
    }) {
      final fg = primary
          ? Hp.onOrange
          : lit
          ? Hp.orangeText
          : Hp.inkSoft;
      return GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.85.h),
          decoration: BoxDecoration(
            color: primary
                ? Hp.orange
                : lit
                ? Hp.orangeBg
                : Colors.white,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: primary
                  ? Hp.orange
                  : lit
                  ? Hp.orange.withValues(alpha: 0.4)
                  : Hp.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              image != null
                  ? AppIcon(image, size: 18.sp)
                  : AppGlyph(icon, size: 14.sp, color: fg),
              SizedBox(width: 1.2.w),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 30.w),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // Always offered: the sheet works from the exercise name, not
          // from whichever image happened to render.
          tool(
            PhosphorIconsDuotone.play,
            L.t('Watch form', 'شاهد الأداء'),
            () => _watchForm(current.name),
            primary: true,
            image: AppIcons.watchForm,
          ),
          // «معلومات الجهاز»: only when the coach wrote some for this club.
          // A dialog over the session, so the timer and the logged sets are
          // untouched.
          if (info != null) ...[
            SizedBox(width: 1.8.w),
            MachineInfoChip(info: info, exerciseName: current.shownName),
          ],
          if (!widget.isViewOnly) ...[
            SizedBox(width: 1.8.w),
            // «حدا يسنّدني؟» — ask for a spot on this exercise.
            tool(
              PhosphorIconsDuotone.hand,
              L.t('Spot me', 'سنّدني'),
              _askForSpot,
              image: AppIcons.spotMe,
            ),
            SizedBox(width: 1.8.w),
            // NEXUS Scan: which machine this is done on, named once scanned.
            tool(
              PhosphorIconsDuotone.scan,
              machine?.name ?? 'Scan',
              _scanMachine,
              lit: machine != null,
              image: AppIcons.machineScan,
            ),
            SizedBox(width: 1.8.w),
            tool(
              PhosphorIconsDuotone.arrowsLeftRight,
              L.t('Not for me', 'ما بناسبني'),
              _swapCurrentExercise,
            ),
          ],
        ],
      ),
    );
  }

  // ── Sets ──────────────────────────────────────────────────────────────────
}
