part of '../active_session_screen.dart';

extension _RestOverlay on _ActiveSessionScreenState {
  Widget _buildRestOverlay(BuildContext context) {
    final duration = (_restDurations[_currentExerciseIndex] ?? 90);
    final total = duration > _restSeconds ? duration : _restSeconds;
    final progress = total > 0 ? (_restSeconds / total).clamp(0.0, 1.0) : 0.0;
    // Red under 10s is a warning, not an accent — it must stay distinct from
    // the brand colour, or "almost out of rest" stops reading as urgent.
    final ringColor = _restSeconds <= 10
        ? Hp.danger
        : Hp.orange;

    // Next set / next exercise (same logic as before).
    final currentSets = _exerciseSets[_currentExerciseIndex]!;
    final nextIdx = currentSets.indexWhere((s) => s['done'] != true);
    String nextTitle;
    String nextBadge;
    if (nextIdx != -1) {
      final ns = currentSets[nextIdx];
      final reps = (ns['repsCtrl'] as TextEditingController).text;
      final kg = (ns['kgCtrl'] as TextEditingController).text;
      nextTitle = _exercises[_currentExerciseIndex].shownName;
      // The "reps × kg" run is isolated: Latin digits and "×" inside an
      // Arabic line are otherwise reordered by bidi.
      nextBadge =
          '${L.t('Set ', 'جولة ')}${nextIdx + 1} · \u2066$reps × $kg\u2069 ${_unit.label}';
    } else if (_currentExerciseIndex < _exercises.length - 1) {
      nextTitle = _exercises[_currentExerciseIndex + 1].shownName;
      nextBadge = L.t('Next exercise', 'التمرين التالي');
    } else {
      nextTitle = 'workout_complete_exclamation'.tr(context);
      nextBadge = '';
    }

    // "Set 2 of 4 done · Bench Press" — which set this rest belongs to.
    String restSubtitle = '';
    final pExIdx = _pendingExerciseIndex;
    final pSetIdx = _pendingSetIndex;
    if (_pendingSet != null && pExIdx != null && pSetIdx != null) {
      final n = _exerciseSets[pExIdx]?.length ?? 0;
      restSubtitle = '${L.t('Set ${pSetIdx + 1} of $n done', 'جولة ${pSetIdx + 1} من $n خلصت')}'
          ' · ${_exercises[pExIdx].shownName}';
    }

    return Positioned.fill(
      child: Stack(
        children: [
          // Dim + blur over the workout behind. Tapping it lowers the sheet,
          // like any bottom sheet.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _minimizeRest,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                child: Container(
                  color: Hp.ink.withValues(alpha: 0.5),
                ),
              ),
            ),
          ),
          // Close (X) — dismisses rest (set counts as done).
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                padding: EdgeInsetsDirectional.only(top: 1.h, end: 5.w),
                child: GestureDetector(
                  onTap: _closeRestTimer,
                  child: Container(
                    width: 10.w,
                    height: 10.w,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      color: Colors.white,
                      size: 16.sp,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Bottom sheet.
          Align(
            alignment: Alignment.bottomCenter,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 1, end: 0),
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Transform.translate(
                offset: Offset(0, 400 * t + _restDrag),
                child: child,
              ),
              // Pull it down to lower it (the timer keeps running in the
              // strip above the finish bar); let go early and it springs back.
              child: GestureDetector(
                onVerticalDragUpdate: (d) => _rebuild(() {
                  _restDrag = (_restDrag + d.delta.dy).clamp(0.0, 600.0);
                }),
                onVerticalDragEnd: (d) {
                  if (_restDrag > 90 || (d.primaryVelocity ?? 0) > 700) {
                    _minimizeRest();
                  } else {
                    _rebuild(() => _restDrag = 0);
                  }
                },
                child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Hp.ink,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(32),
                  ),
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(6.w, 1.2.h, 6.w, 2.5.h),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 11.w,
                          height: 0.6.h,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        SizedBox(height: 1.6.h),
                        // Header: what this rest is for, and the duration
                        // picker as one round icon button.
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'rest_time'.tr(context),
                                    style: TextStyle(
                                      fontSize: 17.sp,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                  if (restSubtitle.isNotEmpty) ...[
                                    SizedBox(height: 0.2.h),
                                    Text(
                                      restSubtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.sp,
                                        fontWeight: FontWeight.w700,
                                        color: Hp.onHeroMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            SizedBox(width: 3.w),
                            Semantics(
                              button: true,
                              label: 'rest_duration_for_exercise'.tr(context),
                              child: GestureDetector(
                                onTap: () => _showRestDurationPicker(context),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.10),
                                    shape: BoxShape.circle,
                                  ),
                                  child: AppGlyph(
                                    PhosphorIconsDuotone.timer,
                                    size: 17.sp,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 2.h),
                        // Ring, with −15 / +15 on either side of it. The row
                        // is always laid out left-to-right so minus sits on
                        // the left and plus on the right, like a number line.
                        Row(
                          textDirection: TextDirection.ltr,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _restRoundBtn(
                              '−15',
                              L.t('Remove 15 seconds', 'نقّص 15 ثانية'),
                              () => _adjustRestSeconds(-15),
                            ),
                            SizedBox(
                              width: 48.w,
                              height: 48.w,
                              child: CustomPaint(
                                painter: _RestRingPainter(
                                  progress: progress,
                                  color: ringColor,
                                  track: Colors.white.withValues(alpha: 0.10),
                                ),
                                // The numeral stays dead centre in the ring;
                                // the "of 2:00" caption hangs below it on its
                                // own, so it never pushes the number up.
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Center(
                                      child: Text(
                                        _fmtRest(_restSeconds),
                                        style: TextStyle(
                                          fontSize: 30.sp,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -1,
                                          height: 1,
                                          color: Colors.white,
                                          // Tabular figures: the number does
                                          // not shift sideways as it ticks.
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                        // Forced strut: Tajawal ships no
                                        // Latin digits, so the fallback face's
                                        // own metrics must not place it.
                                        strutStyle: StrutStyle(
                                          fontSize: 30.sp,
                                          height: 1,
                                          forceStrutHeight: true,
                                          leadingDistribution:
                                              TextLeadingDistribution.even,
                                        ),
                                      ),
                                    ),
                                    Align(
                                      alignment: const Alignment(0, 0.42),
                                      child: Text(
                                        L.t('of ${_fmtRest(total)}',
                                            'من ${_fmtRest(total)}'),
                                        style: TextStyle(
                                          fontSize: 11.5.sp,
                                          fontWeight: FontWeight.w700,
                                          color: Hp.onHeroMuted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            _restRoundBtn(
                              '+15',
                              L.t('Add 15 seconds', 'زيد 15 ثانية'),
                              () => _adjustRestSeconds(15),
                            ),
                          ],
                        ),
                        SizedBox(height: 2.h),
                        if (_pendingSet != null) ...[
                          _restRirQuestion(_pendingSet!),
                          // Form slipped / it hurt — and what the next
                          // sets should do after this one.
                          _setCheck(_pendingSet!),
                          ?_adviceCard(),
                        ] else
                        Text.rich(
                          TextSpan(
                            text: L.t('Great set — ', 'جولة ممتازة — '),
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                            children: [
                              TextSpan(
                                text: L.t('rest & get ready', 'استرِح واستعد'),
                                style: const TextStyle(
                                  color: Hp.goodOnHero,
                                ),
                              ),
                              TextSpan(
                                text: L.t(' for the next.', ' للتالية.'),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 1.6.h),
                        // Next-set card — outlined, so the answer card above
                        // stays the one filled block on the sheet.
                        Container(
                          padding: EdgeInsets.all(3.w),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(5.w),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.10),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 11.w,
                                height: 11.w,
                                decoration: BoxDecoration(
                                  color: Hp.orange.withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(3.5.w),
                                ),
                                child: AppGlyph(
                                  PhosphorIconsDuotone.barbell,
                                  color: const Color(0xFFC7C9FF),
                                  size: 17.sp,
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      L.t('Next', 'التالية'),
                                      style: TextStyle(
                                        fontSize: 11.sp,
                                        fontWeight: FontWeight.w800,
                                        color: Hp.onHeroMuted,
                                      ),
                                    ),
                                    SizedBox(height: 0.2.h),
                                    Text(
                                      nextTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14.sp,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (nextBadge.isNotEmpty) ...[
                                SizedBox(width: 2.w),
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 2.6.w,
                                    vertical: 0.7.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    nextBadge,
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        SizedBox(height: 2.h),
                        // Primary CTA
                        GestureDetector(
                          onTap: _closeRestTimer,
                          child: Container(
                            width: double.infinity,
                            padding: EdgeInsets.symmetric(vertical: 2.h),
                            decoration: BoxDecoration(
                              color: Hp.orange,
                              borderRadius: BorderRadius.circular(99),
                              boxShadow: Hp.orangeShadow,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AppGlyph(
                                  PhosphorIconsDuotone.play,
                                  color: Hp.onOrange,
                                  size: 20.sp,
                                ),
                                SizedBox(width: 1.5.w),
                                Text(
                                  L.t('Start next set', 'ابدأ الجولة التالية'),
                                  style: TextStyle(
                                    fontSize: 16.5.sp,
                                    fontWeight: FontWeight.w900,
                                    color: Hp.onOrange,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Skip — a quiet text button: it marks the set red,
                        // so it should not look as inviting as the CTA.
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _skipCurrentSet,
                          child: Container(
                            height: 44,
                            alignment: Alignment.center,
                            child: Text(
                              L.t('Skip this set', 'تخطّي هالجولة'),
                              style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.onHeroMuted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _fmtRest(int s) {
    final m = s ~/ 60;
    final x = s % 60;
    return '$m:${x.toString().padLeft(2, '0')}';
  }

  /// A round ±15 s button beside the rest ring.
  Widget _restRoundBtn(String text, String label, VoidCallback onTap) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 16.w,
          height: 16.w,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          alignment: Alignment.center,
          // Always left-to-right, so the sign stays in front of the
          // number ("−15", not "15−") in Arabic too.
          child: Text(
            text,
            maxLines: 1,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
