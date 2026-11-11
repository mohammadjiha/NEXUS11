part of '../active_session_screen.dart';

extension _ExerciseSection on _ActiveSessionScreenState {
  /// The exercise as one card, after Bevel's: a small picture and the name
  /// up top, the tools, then the sets as a table — set · weight · reps ·
  /// a round button — with the rest on a hairline between the rows. The set
  /// being done opens in its own row instead of a separate panel above, so
  /// it no longer shows twice.
  Widget _buildExerciseSection(
    RoutineExercise ex,
    List<Map<String, dynamic>> sets,
  ) {
    // The set the big button will log next — first one that is neither done,
    // skipped nor resting. The same rule as _logNextSet; read here only to
    // open that row.
    int activeIdx = -1;
    for (var i = 0; i < sets.length; i++) {
      final s = sets[i];
      final resting =
          _pendingExerciseIndex == _currentExerciseIndex &&
          _pendingSetIndex == i;
      if (s['done'] != true && s['skipped'] != true && !resting) {
        activeIdx = i;
        break;
      }
    }

    // The set in the open row: the one tapped, else the next to do.
    int? focusIdx;
    final editing = _editing;
    if (editing != null &&
        editing.ex == _currentExerciseIndex &&
        editing.set < sets.length) {
      focusIdx = editing.set;
    } else if (activeIdx >= 0) {
      focusIdx = activeIdx;
    }

    final doneCount = sets.where((s) => s['done'] == true).length;
    // Volume in kg (decimals count — 82.5 used to read as 0), shown in the
    // chosen unit.
    double volKg = 0;
    for (final s in sets) {
      if (s['done'] == true) {
        final r =
            int.tryParse((s['repsCtrl'] as TextEditingController).text) ?? 0;
        volKg += r * _unit.parseToKg((s['kgCtrl'] as TextEditingController).text);
      }
    }
    final vol = _unit.show(volKg);
    final rest = _restDurations[_currentExerciseIndex] ?? 90;

    final rows = <Widget>[];
    for (var i = 0; i < sets.length; i++) {
      rows.add(
        i == focusIdx && !widget.isViewOnly
            ? _buildFocusPanel(ex, sets, i)
            : _buildSetRow(sets, i),
      );
      rows.add(_restDivider(i, rest));
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6.w),
          boxShadow: Hp.cardShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(3.4.w, 1.8.h, 3.4.w, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildExerciseHeader(ex, sets.length, doneCount, vol, rest),
                  SizedBox(height: 1.4.h),
                  _buildToolsRow(),
                  // A coach-reviewed safety note for this exercise.
                  if (_safetyNote() case final note?) ...[
                    SizedBox(height: 1.2.h),
                    Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: 3.w, vertical: 1.h),
                      decoration: BoxDecoration(
                        color: Hp.warnBg,
                        borderRadius: BorderRadius.circular(3.w),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppGlyph(PhosphorIconsDuotone.shield,
                              size: 15.sp, color: Hp.warn),
                          SizedBox(width: 2.w),
                          Expanded(
                            child: Text(
                              note,
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w700,
                                color: Hp.inkSoft,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: 1.8.h),
                  _setsHeader(),
                  SizedBox(height: 0.8.h),
                  ...rows,
                  // Every set is in: what is left is the next exercise.
                  if (focusIdx == null && !widget.isViewOnly)
                    _buildFocusPanel(ex, sets, null),
                ],
              ),
            ),
            SizedBox(height: 1.h),
            // «ليش هاد التمرين؟» | «+ إضافة جولة», split by a hairline.
            Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Hp.line)),
              ),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _cardFooterButton(
                        PhosphorIconsDuotone.question,
                        L.t('Why this exercise?', 'ليش هاد التمرين؟'),
                        Hp.blueText,
                        _showWhy,
                      ),
                    ),
                    if (!widget.isViewOnly) ...[
                      const VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: Hp.line,
                      ),
                      Expanded(
                        child: _cardFooterButton(
                          PhosphorIconsDuotone.plus,
                          'add_set'.tr(context),
                          Hp.orangeText,
                          () => _addSet(sets),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Picture · name · the target · this exercise's rest.
  ///
  /// The picture was a photo card filling half the screen; now it is a
  /// thumbnail that still opens the form video. It comes from
  /// exerciseHeroProvider: the local muscle-group picture first, YouTube's
  /// thumbnail only if that asset is missing.
  Widget _buildExerciseHeader(
    RoutineExercise ex,
    int setCount,
    int doneCount,
    String vol,
    int rest,
  ) {
    return Consumer(
      builder: (context, ref, _) {
        final hero = ref.watch(exerciseHeroProvider(ex.name));
        return Row(
          children: [
            GestureDetector(
              onTap: () => _watchForm(ex.name),
              child: SizedBox(
                width: 14.w,
                height: 14.w,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3.6.w),
                        child: ColoredBox(
                          color: Hp.fill,
                          child: Image.asset(
                            hero.assetPath,
                            fit: BoxFit.cover,
                            cacheWidth: 300,
                            errorBuilder: (c, e, st) {
                              final url = hero.thumbnailUrl;
                              if (url == null) {
                                return AppGlyph(
                                  PhosphorIconsDuotone.barbell,
                                  color: Hp.faint,
                                  size: 18.sp,
                                );
                              }
                              return Image(
                                image: netImage(url, cacheWidth: 300),
                                fit: BoxFit.cover,
                                errorBuilder: (c, e, st) =>
                                    const SizedBox.shrink(),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      bottom: 0.8.w,
                      end: 0.8.w,
                      child: Container(
                        width: 5.w,
                        height: 5.w,
                        decoration: BoxDecoration(
                          color: Hp.orange,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: AppGlyph(
                          PhosphorIconsDuotone.play,
                          size: 11.sp,
                          color: Hp.onOrange,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The gentle rehab exercise an injury puts first
                  // (WorkoutPlanEngine.withRehab): say how to do it.
                  if (ex.note == WorkoutPlanEngine.rehabNote)
                    Text(
                      L.t('Rehab · slow, controlled, no pain',
                          'تأهيل · ببطء وتحكّم وبدون ألم'),
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.warn,
                      ),
                    ),
                  Text(
                    ex.shownName,
                    textDirection: _dirOf(ex.shownName),
                    textAlign: _startAlign(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.5.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                      letterSpacing: -0.2,
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  // The prescription as a target, the effort to aim for,
                  // and once a set is in, what is banked.
                  Text.rich(
                    TextSpan(
                      text: L.t('Target ', 'الهدف '),
                      children: [
                        TextSpan(
                          // Isolated: "3 × 8-12" is a Latin run inside an
                          // Arabic line, and bidi would reorder it.
                          text: '\u2066${ex.sets} × ${ex.reps}\u2069',
                          style: const TextStyle(
                            color: Hp.ink,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        TextSpan(
                          text: L.t(
                            '  ·  leave ${_targetRir(_currentExerciseIndex)}',
                            '  ·  خلّي ${_targetRir(_currentExerciseIndex)}',
                          ),
                        ),
                        if (doneCount > 0) ...[
                          const TextSpan(text: '  ·  '),
                          TextSpan(
                            // Isolated, or "1 / 3" reads "3 / 1".
                            text: '✓ \u2066$doneCount / $setCount\u2069',
                            style: const TextStyle(color: Hp.goodText),
                          ),
                          TextSpan(
                            text: '  ·  \u2066$vol\u2069 ${_unitWord()}',
                          ),
                        ],
                      ],
                    ),
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.muted,
                    ),
                  ),
                  ?_returnBlockedNote(),
                  ?_decisionNote(),
                  ?_returnNote(),
                  ?_warmUpNote(),
                  if (_relieved.contains(_currentExerciseIndex)) ...[
                    SizedBox(height: 0.6.h),
                    _statChip(
                      icon: PhosphorIconsDuotone.flowerLotus,
                      text: L.t('Lighter week', 'أسبوع أخف'),
                      fg: Hp.warn,
                      bg: Hp.warnBg,
                    ),
                  ],
                ],
              ),
            ),
            // This exercise's rest — Bevel's stopwatch button.
            if (!widget.isViewOnly && !widget.practice) ...[
              SizedBox(width: 2.w),
              GestureDetector(
                onTap: () => _showRestDurationPicker(context),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: EdgeInsets.symmetric(horizontal: 2.8.w),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(PhosphorIconsDuotone.timer,
                          size: 14.sp, color: Hp.inkSoft),
                      SizedBox(width: 1.2.w),
                      Text(
                        _fmtRest(rest),
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  /// SET · WEIGHT · REPS over the table's columns.
  Widget _setsHeader() {
    final style = TextStyle(
      fontSize: 11.sp,
      fontWeight: FontWeight.w800,
      color: Hp.muted,
      letterSpacing: 0.3,
    );
    return Row(
      children: [
        SizedBox(
          width: 9.w,
          child: Text(L.t('Set', 'جولة'),
              textAlign: TextAlign.center, style: style),
        ),
        SizedBox(width: 2.w),
        Expanded(
          child: Text(
            // Dumbbells: one hand's weight, as the plan's start weights are
            // (workout_plan_engine/weights.dart) — never the pair's total.
            _perHand()
                ? '${L.t('Weight', 'الوزن')} · ${_unitWord()} ${L.t('each hand', 'لكل إيد')}'
                : '${L.t('Weight', 'الوزن')} · ${_unitWord()}',
            textAlign: TextAlign.center,
            style: style,
          ),
        ),
        SizedBox(width: 2.w),
        Expanded(
          child: Text(L.t('Reps', 'العدّات'),
              textAlign: TextAlign.center, style: style),
        ),
        SizedBox(width: 2.w),
        SizedBox(width: 10.w),
      ],
    );
  }

  /// The current exercise is done with a pair of dumbbells.
  bool _perHand() {
    if (_currentExerciseIndex >= _exercises.length) return false;
    final eq = ref
            .read(exerciseByNameProvider(_exercises[_currentExerciseIndex].name))
            ?.equipmentRequired ??
        '';
    return eq.trim().toLowerCase() == 'dumbbell';
  }

  String _unitWord() =>
      _unit == WeightUnit.kg ? L.t('kg', 'كغ') : 'lb';

  /// The screen's start edge as a fixed side, for text whose own direction
  /// may differ from the screen's.
  TextAlign _startAlign() => Directionality.of(context) == TextDirection.rtl
      ? TextAlign.right
      : TextAlign.left;

  Widget _restDivider(int idx, int rest) {
    final live = _isResting &&
        _pendingExerciseIndex == _currentExerciseIndex &&
        _pendingSetIndex == idx;
    final canTap = !widget.isViewOnly && !widget.practice;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 0.2.h),
      child: Row(
        children: [
          const Expanded(child: Divider(height: 1, color: Hp.line)),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: !canTap
                ? null
                : live
                ? () => _rebuild(() => _restMinimized = false)
                : () => _showRestDurationPicker(context),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: EdgeInsets.symmetric(horizontal: 2.w, vertical: 8),
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.4.h),
              decoration: BoxDecoration(
                color: live ? Hp.ink : Colors.white,
                borderRadius: BorderRadius.circular(2.6.w),
                border: Border.all(
                  color: live ? Hp.ink : Hp.line,
                  width: 1.5,
                ),
              ),
              child: Text(
                _fmtRest(live ? _restSeconds : rest),
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w900,
                  color: live ? Colors.white : Hp.inkSoft,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const Expanded(child: Divider(height: 1, color: Hp.line)),
        ],
      ),
    );
  }

  Widget _cardFooterButton(
    DuoIcon icon,
    String label,
    Color color,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.7.h, horizontal: 2.w),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppGlyph(icon, size: 15.sp, color: color),
            SizedBox(width: 1.4.w),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The bottom, after Bevel: a floating "now" pill. Pause and «إنهاء»
  /// moved up to the top bar.
  Widget _buildFinishBar(BuildContext context) {
    final total = _totalSets;
    final completed = _completedSets;
    final progress = total == 0 ? 0.0 : completed / total;

    return Container(
      // The page fades into the ground behind the pill instead of being cut
      // off by a sheet.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.4, 1.0],
          colors: [
            Hp.ground.withValues(alpha: 0),
            Hp.ground.withValues(alpha: 0.94),
            Hp.ground,
          ],
        ),
      ),
      // SafeArea keeps the bar above the phone's gesture / navigation bar so
      // the log button is never tucked under the system bar.
      child: SafeArea(
        top: false,
        minimum: EdgeInsets.only(bottom: 1.5.h),
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: 4.4.w,
            end: 4.4.w,
            top: 3.h,
          ),
          // The pill alone: the open row's orange button is the one way
          // to log a set. A second orange ✓ here made two primaries on one
          // screen and hid the last row behind it.
          child: _buildNowPill(context, completed, total, progress),
        ),
      ),
    );
  }

  /// Bevel's "now playing" pill. Outside a rest: the exercise up next —
  /// routine.exercises[current + 1], tap to go there with _nextExercise —
  /// or, on the last one, this one. With the rest sheet pulled down: navy,
  /// the countdown, tap to raise the sheet again. The session's progress
  /// runs along the bottom either way.
  Widget _buildNowPill(
    BuildContext context,
    int completed,
    int total,
    double progress,
  ) {
    final resting = _isResting && _restMinimized;
    final next = _currentExerciseIndex + 1;
    final showNext = !_isResting && next < _exercises.length;
    final pct = (progress * 100).round();

    final String kicker;
    final String title;
    final String? tag;
    final VoidCallback? onTap;
    if (resting) {
      kicker = 'rest_time'.tr(context);
      title = _fmtRest(_restSeconds);
      tag = L.t('Show', 'افتح');
      onTap = () => _rebuild(() => _restMinimized = false);
    } else if (showNext) {
      final ex = _exercises[next];
      kicker = L.t('Up next', 'التالي');
      title = ex.shownName;
      tag = '${ex.sets} × ${ex.reps}';
      onTap = _nextExercise;
    } else {
      kicker = L.t('Now', 'هلّق');
      title = _exercises[_currentExerciseIndex].shownName;
      tag = null;
      onTap = null;
    }

    final muted = resting ? Hp.onHeroMuted : Hp.muted;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: EdgeInsetsDirectional.fromSTEB(4.4.w, 1.2.h, 4.4.w, 1.3.h),
        decoration: BoxDecoration(
          color: resting ? Hp.ink : Colors.white,
          borderRadius: BorderRadius.circular(8.w),
          boxShadow: [
            BoxShadow(
              color: Hp.ink.withValues(alpha: 0.14),
              blurRadius: 26,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (resting) ...[
                  AppGlyph(PhosphorIconsDuotone.timer, color: Hp.orange, size: 15.sp),
                  SizedBox(width: 1.4.w),
                ],
                Text(
                  kicker,
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w800,
                    color: muted,
                  ),
                ),
                SizedBox(width: 2.w),
                Expanded(
                  child: Text(
                    title,
                    textDirection: resting ? null : _dirOf(title),
                    textAlign: _startAlign(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: resting ? 17.sp : 14.sp,
                      fontWeight: FontWeight.w900,
                      color: resting ? Colors.white : Hp.ink,
                      fontFeatures: resting
                          ? const [FontFeature.tabularFigures()]
                          : null,
                    ),
                  ),
                ),
                if (tag != null) ...[
                  SizedBox(width: 2.w),
                  Text(
                    tag,
                    textDirection: resting ? null : TextDirection.ltr,
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w900,
                      color: resting ? Hp.orange : Hp.orangeText,
                    ),
                  ),
                ],
                if (resting)
                  AppGlyph(PhosphorIconsDuotone.caretUp,
                      color: Hp.orange, size: 17.sp)
                else if (showNext) ...[
                  SizedBox(width: 1.4.w),
                  // Mirrors itself under an RTL Directionality.
                  AppGlyph(PhosphorIconsDuotone.arrowRight, matchTextDirection: true, color: muted, size: 14.sp),
                ],
              ],
            ),
            SizedBox(height: 0.9.h),
            Row(
              children: [
                Text(
                  // Isolated, or "1 / 6" reads "6 / 1" in Arabic.
                  '\u2066$completed / $total\u2069',
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w900,
                    color: muted,
                  ),
                ),
                SizedBox(width: 2.4.w),
                Expanded(
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      color: resting
                          ? Colors.white.withValues(alpha: 0.12)
                          : Hp.fill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    alignment: AlignmentDirectional.centerStart,
                    child: AnimatedFractionallySizedBox(
                      duration: const Duration(milliseconds: 350),
                      curve: Curves.easeOutCubic,
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: progress,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF8B85F0), Hp.orange],
                          ),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 2.4.w),
                Text(
                  '\u2066$pct%\u2069',
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w900,
                    color: resting ? Hp.orange : Hp.orangeText,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
