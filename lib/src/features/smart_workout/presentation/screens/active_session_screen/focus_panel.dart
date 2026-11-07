part of '../active_session_screen.dart';

extension _FocusPanel on _ActiveSessionScreenState {
  /// The open row: the set being done (or edited) where it sits in the
  /// table — big weight and reps with − and +, the button that logs it and
  /// starts the rest, and the plate calculator and «احذف» under it. With
  /// every set in, the same row offers the next exercise.
  Widget _buildFocusPanel(
    RoutineExercise ex,
    List<Map<String, dynamic>> sets,
    int? focusIdx,
  ) {
    final equipment =
        ref.read(exerciseByNameProvider(ex.name))?.equipmentRequired ?? '';

    final set = focusIdx == null ? null : sets[focusIdx];
    final isDone = set?['done'] == true;
    final canDelete = set != null &&
        !isDone &&
        sets.length > 1 &&
        !widget.practice;

    final title = set == null
        ? L.t('All sets logged', 'خلصت جولات هالتمرين')
        : '${L.t('Set', 'جولة')} ${focusIdx! + 1} ${L.t('of', 'من')} ${sets.length}';
    final state = set == null
        ? null
        : isDone
        ? L.t('editing', 'بتعدّلها')
        : set['skipped'] == true
        ? L.t('again', 'من جديد')
        : L.t('now', 'هلّق');

    final prevKg = (set?['prevKg'] as num?)?.toDouble() ?? 0;
    final prevReps = (set?['prevReps'] as num?)?.toInt() ?? 0;

    final hasNext = _currentExerciseIndex < _exercises.length - 1;
    final buttonText = set == null
        ? (hasNext
              ? L.t('Next exercise', 'التمرين التالي')
              : L.t('Finish workout', 'إنهاء التمرين'))
        : isDone
        ? L.t('Done editing', 'خلص التعديل')
        : widget.practice
        ? L.t('Log the set', 'سجّل الجولة')
        : L.t(
            'Log set ${focusIdx! + 1} & rest',
            'سجّل جولة ${focusIdx + 1} وابدأ الراحة',
          );
    final accent = isDone ? Hp.good : Hp.orange;

    return AnimatedContainer(
      key: widget.practice ? _practiceRow : null,
      duration: const Duration(milliseconds: 220),
      margin: EdgeInsets.only(top: set == null ? 0.4.h : 0),
      padding: EdgeInsets.all(2.8.w),
      decoration: BoxDecoration(
        color: isDone ? Hp.goodBg : Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        border: Border.all(color: accent, width: 1.5),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 8.w,
                height: 8.w,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: set == null
                    ? AppGlyph(PhosphorIconsDuotone.check,
                        size: 15.sp, color: Hp.onOrange)
                    : Text(
                        '${focusIdx! + 1}',
                        strutStyle: _numStrut(13.sp),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w900,
                          height: 1.0,
                          leadingDistribution: TextLeadingDistribution.even,
                          color: isDone ? Colors.white : Hp.onOrange,
                        ),
                      ),
              ),
              SizedBox(width: 2.4.w),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: title,
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                        ),
                      ),
                      if (state != null)
                        TextSpan(
                          text: '  ·  $state',
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w800,
                            color: isDone ? Hp.goodText : Hp.orangeText,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (set != null) ...[
            SizedBox(height: 1.2.h),
            // Weight, then reps — the table's own order.
            Row(
              children: [
                Expanded(
                  child: _panelStepper(
                    label: '${L.t('Weight', 'الوزن')} · ${_unitWord()}',
                    ctrl: set['kgCtrl'] as TextEditingController,
                    prev: prevKg > 0 ? _unit.show(prevKg) : null,
                    decimal: true,
                    onStep: (dir) {
                      final c = set['kgCtrl'] as TextEditingController;
                      final kg = _unit.parseToKg(c.text) +
                          dir * _unit.stepKgFor(equipment);
                      c.text = _unit.show(kg < 0 ? 0 : kg);
                    },
                  ),
                ),
                SizedBox(width: 2.w),
                Expanded(
                  child: _panelStepper(
                    label: L.t('Reps', 'العدّات'),
                    ctrl: set['repsCtrl'] as TextEditingController,
                    prev: prevReps > 0 ? '$prevReps' : null,
                    onStep: (dir) {
                      final c = set['repsCtrl'] as TextEditingController;
                      final v = (int.tryParse(c.text.trim()) ?? 0) + dir;
                      c.text = '${v < 0 ? 0 : v}';
                    },
                  ),
                ),
              ],
            ),
          ],
          SizedBox(height: 1.2.h),
          GestureDetector(
            onTap: () {
              if (set == null) {
                _logNextSet();
              } else if (isDone) {
                _rebuild(() => _editing = null);
              } else {
                _beginSetRest(focusIdx!);
              }
            },
            child: Container(
              height: 6.2.h,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(4.w),
                boxShadow: isDone ? null : Hp.orangeShadow,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppGlyph(
                    set == null
                        ? PhosphorIconsDuotone.arrowLeft
                        : PhosphorIconsDuotone.check,
                    matchTextDirection: set == null,
                    color: isDone ? Colors.white : Hp.onOrange,
                    size: 18.sp,
                  ),
                  SizedBox(width: 2.w),
                  Flexible(
                    child: Text(
                      buttonText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: isDone ? Colors.white : Hp.onOrange,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (set != null && !widget.practice) ...[
            SizedBox(height: 1.h),
            Row(
              children: [
                Expanded(
                  child: _panelTool(
                    PhosphorIconsDuotone.calculator,
                    L.t('Plates', 'حاسبة الأوزان'),
                    () => PlateCalculatorSheet.show(context),
                  ),
                ),
                if (canDelete) ...[
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _panelTool(
                      PhosphorIconsDuotone.trash,
                      L.t('Delete set', 'احذف الجولة'),
                      () => _deleteSet(sets, focusIdx!),
                      color: Hp.danger,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// A big number with − and + either side; it can still be typed. Last
  /// time's value under it.
  Widget _panelStepper({
    required String label,
    required TextEditingController ctrl,
    required String? prev,
    required void Function(int dir) onStep,
    bool decimal = false,
  }) {
    Widget btn(DuoIcon icon, int dir) => GestureDetector(
      onTap: () => _rebuild(() => onStep(dir)),
      child: Container(
        width: 8.4.w,
        height: 8.4.w,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.w),
          boxShadow: Hp.cardShadow,
        ),
        child: AppGlyph(icon, size: 17.sp, color: Hp.ink),
      ),
    );
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 1.6.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: Hp.ground,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w800,
              color: Hp.muted,
            ),
          ),
          SizedBox(height: 0.4.h),
          Row(
            children: [
              btn(PhosphorIconsDuotone.minus, -1),
              SizedBox(width: 1.w),
              Expanded(
                child: TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: decimal,
                  ),
                  textAlign: TextAlign.center,
                  cursorColor: Hp.orange,
                  style: TextStyle(
                    fontSize: 22.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  // Every border and the fill spelled out: the app theme's
                  // inputDecorationTheme is a filled outlined box, which
                  // would draw a second box inside this one.
                  decoration: const InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 6),
                  ),
                ),
              ),
              SizedBox(width: 1.w),
              btn(PhosphorIconsDuotone.plus, 1),
            ],
          ),
          SizedBox(height: 0.3.h),
          Text(
            prev == null
                ? L.t('first time', 'أول مرة')
                : '${L.t('last', 'الماضي')} \u2066$prev\u2069',
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: FontWeight.w700,
              color: Hp.muted,
            ),
          ),
        ],
      ),
    );
  }

  /// Plates · delete, under the open row's button.
  Widget _panelTool(
    DuoIcon icon,
    String label,
    VoidCallback onTap, {
    Color color = Hp.inkSoft,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: EdgeInsets.symmetric(horizontal: 1.w),
        decoration: BoxDecoration(
          color: Hp.ground,
          borderRadius: BorderRadius.circular(3.4.w),
        ),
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
                  fontSize: 12.sp,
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

  /// One set in the table (Bevel): its number, the weight and the reps, and
  /// a round button at the end — ▶ to open it, ✓ once done. Done turns the
  /// row green, a skipped set red, the set resting now orange. Tap a row to
  /// open it (what «عدّل» did); «احذف» lives in the open row.
  Widget _buildSetRow(List<Map<String, dynamic>> sets, int idx) {
    final set = sets[idx];
    final isDone = set['done'] == true;
    final isSkipped = set['skipped'] == true;
    final isPending =
        _pendingExerciseIndex == _currentExerciseIndex &&
        _pendingSetIndex == idx;
    final canAct = !widget.isViewOnly && !widget.practice;
    final kg = (set['kgCtrl'] as TextEditingController).text.trim();
    final reps = (set['repsCtrl'] as TextEditingController).text.trim();

    final Color? tint = isDone
        ? Hp.goodBg
        : isSkipped
        ? Hp.dangerBg
        : isPending
        ? Hp.orangeBg
        : null;
    final fg = isDone
        ? Hp.goodText
        : isSkipped
        ? Hp.danger
        : isPending
        ? Hp.orangeText
        : Hp.ink;

    Widget cell(String value, String unit) => Expanded(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        height: 5.2.h,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tint ?? Colors.white,
          borderRadius: BorderRadius.circular(3.6.w),
          border: Border.all(color: tint ?? Hp.line, width: 1.5),
        ),
        child: Text.rich(
          TextSpan(
            text: '\u2066${value.isEmpty ? '0' : value}\u2069',
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            children: [
              TextSpan(
                text: ' $unit',
                style: TextStyle(
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w700,
                  color: tint == null ? Hp.muted : fg,
                ),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );

    final solid = isDone || isSkipped;
    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: canAct && !isPending
              ? () => _rebuild(
                  () => _editing = (ex: _currentExerciseIndex, set: idx),
                )
              : null,
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(
                  color: tint ?? Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: tint ?? Hp.line, width: 1.5),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${idx + 1}',
                  strutStyle: _numStrut(13.sp),
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                    leadingDistribution: TextLeadingDistribution.even,
                    color: fg,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              cell(kg, _unitWord()),
              SizedBox(width: 2.w),
              cell(reps, L.t('reps', 'عدّة')),
              SizedBox(width: 2.w),
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 10.w,
                height: 10.w,
                decoration: BoxDecoration(
                  color: isDone
                      ? Hp.good
                      : isSkipped
                      ? Hp.danger
                      : Colors.white,
                  shape: BoxShape.circle,
                  border: solid
                      ? null
                      : Border.all(
                          color: isPending ? Hp.orange : Hp.line,
                          width: 1.5,
                        ),
                ),
                child: AppGlyph(
                  isDone
                      ? PhosphorIconsDuotone.check
                      : isSkipped
                      ? PhosphorIconsDuotone.x
                      : isPending
                      ? PhosphorIconsDuotone.timer
                      : PhosphorIconsDuotone.play,
                  size: 17.sp,
                  color: solid
                      ? Colors.white
                      : isPending
                      ? Hp.orangeText
                      : Hp.ink,
                ),
              ),
            ],
          ),
        ),
        // How many more clean reps were left: asked on the rest screen,
        // and right here for as long as the player wants to change it.
        if ((isDone || isPending) && !widget.isViewOnly) ...[
          SizedBox(height: 0.9.h),
          _rirInline(
            set,
            target: _targetRir(_currentExerciseIndex),
            onUndo: canAct && isDone
                ? () => _rebuild(() => set['done'] = false)
                : null,
          ),
        ],
      ],
    );
  }

  /// «خلّيت كم عدّة؟» under a done set: the question, «تراجع» when the set
  /// can be taken back, and the answers on their own full-width line so each
  /// is a real tap size. The coach's target is a soft orange fill; only the
  /// chosen answer is solid orange, so the hint never reads as a choice.
  Widget _rirInline(
    Map<String, dynamic> set, {
    required int target,
    VoidCallback? onUndo,
  }) {
    const values = [0, 1, 2, 3, 4, -1];
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                L.t('Reps left?', 'خلّيت كم عدّة؟'),
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.muted,
                ),
              ),
            ),
            // In words: the mirrored undo arrow read as "redo" in Arabic.
            if (onUndo != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onUndo,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: EdgeInsets.symmetric(horizontal: 2.w),
                  alignment: Alignment.center,
                  child: Text(
                    L.t('Undo', 'تراجع'),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.blueText,
                    ),
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: 0.5.h),
        Row(
          children: [
            for (final v in values) ...[
              Expanded(
                child: Semantics(
                  button: true,
                  selected: set['rir'] == v,
                  child: GestureDetector(
                    onTap: () => _rebuild(() => set['rir'] = v),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: set['rir'] == v
                            ? Hp.orange
                            : v == target
                            ? Hp.orangeBg
                            : Colors.white,
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(
                          color: set['rir'] == v
                              ? Hp.orange
                              : v == target
                              ? Hp.orangeBg
                              : Hp.line,
                        ),
                      ),
                      child: Text(
                        v == -1 ? L.t('?', '؟') : _rirLabel(v),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w900,
                          color: set['rir'] == v
                              ? Hp.onOrange
                              : v == target
                              ? Hp.orangeText
                              : Hp.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (v != values.last) SizedBox(width: 1.4.w),
            ],
          ],
        ),
      ],
    );
  }
}
