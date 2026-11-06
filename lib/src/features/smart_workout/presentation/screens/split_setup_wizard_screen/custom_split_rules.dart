part of '../split_setup_wizard_screen.dart';

extension _CustomSplitRules on _SplitSetupWizardScreenState {
  String _muscleLabel(String mg) {
    if (!_isAr) return mg;
    const ar = {
      'Chest': 'صدر',
      'Back': 'ظهر',
      'Shoulders': 'أكتاف',
      'Legs': 'أرجل',
      'Biceps': 'بايسبس',
      'Triceps': 'ترايسبس',
      'Abs': 'بطن',
      'Traps': 'ترابس',
      'Forearms': 'سواعد',
    };
    return ar[mg] ?? mg;
  }

  bool _isLargeMuscle(String mg) => _SplitSetupWizardScreenState._largeMuscles.contains(mg);

  int _weeklyCap(String mg) => _isLargeMuscle(mg) ? 2 : 3;

  /// True if two weekdays are calendar-adjacent (incl. SUN↔MON wrap).
  bool _daysAdjacent(String a, String b) {
    final i = _SplitSetupWizardScreenState._weekOrder.indexOf(a);
    final j = _SplitSetupWizardScreenState._weekOrder.indexOf(b);
    if (i < 0 || j < 0) return false;
    final diff = (i - j).abs();
    return diff == 1 || diff == 6;
  }

  void _coachWarn(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        backgroundColor: Hp.ink,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  void _onCustomMuscleTap(
    String dayLabel,
    String mg,
    bool isSelected,
    SplitSetupData setupData,
  ) {
    // Removing a muscle is always allowed.
    if (isSelected) {
      ref.read(splitSetupDataProvider.notifier).toggleCustomMuscle(dayLabel, mg);
      return;
    }

    final selected = setupData.customDayMuscles[dayLabel] ?? const <String>[];

    // 1) Per-day cap.
    if (selected.length >= _SplitSetupWizardScreenState._maxMusclesPerDay) {
      _coachWarn(_isAr
          ? 'الأفضل ما تتجاوز $_SplitSetupWizardScreenState._maxMusclesPerDay عضلات باليوم الواحد عشان تمرين مركّز واستشفاء أفضل.'
          : 'Best to keep it to $_SplitSetupWizardScreenState._maxMusclesPerDay muscles per day for a focused, recoverable session.');
      return;
    }

    // Other training days that already include this muscle.
    final otherDays = <String>[];
    setupData.customDayMuscles.forEach((d, list) {
      if (d != dayLabel &&
          setupData.trainingDays.contains(d) &&
          list.contains(mg)) {
        otherDays.add(d);
      }
    });

    // 2) Weekly frequency cap (2x large / 3x small).
    final cap = _weeklyCap(mg);
    if (otherDays.length + 1 > cap) {
      _coachWarn(_isAr
          ? '${_muscleLabel(mg)} $cap مرات بالأسبوع تكفي — أكثر من هيك يضرّ التعافي. اختر عضلة ثانية لهذا اليوم.'
          : '${_muscleLabel(mg)} $cap×/week is enough — more than that hurts recovery. Pick a different muscle for this day.');
      return;
    }

    // 3) Recovery spacing for large muscles: no consecutive days.
    if (_isLargeMuscle(mg)) {
      for (final d in otherDays) {
        if (_daysAdjacent(dayLabel, d)) {
          _coachWarn(_isAr
              ? 'ما تتمرّن ${_muscleLabel(mg)} بيومين متتاليين — العضلات الكبيرة بدها ~٤٨ ساعة تعافي. خلّي يوم فاصل.'
              : 'Don\'t train ${_muscleLabel(mg)} on back-to-back days — big muscles need ~48h to recover. Leave a day between.');
          return;
        }
      }
    }

    ref.read(splitSetupDataProvider.notifier).toggleCustomMuscle(dayLabel, mg);
  }

  /// Training days of a custom plan with no muscle picked. The plan used to
  /// fill such a day with a stock list without saying so; now it is asked.
  List<String> _emptyCustomDays(SplitSetupData s) => [
        for (final d in _SplitSetupWizardScreenState._weekOrder)
          if (s.trainingDays.contains(d) &&
              (s.customDayMuscles[d] ?? const <String>[]).isEmpty)
            d,
      ];

  /// How many training days include each muscle (custom plan).
  Map<String, int> _customHits(SplitSetupData s) {
    final hits = {for (final m in _SplitSetupWizardScreenState._customMuscleOptions) m: 0};
    s.customDayMuscles.forEach((day, list) {
      if (!s.trainingDays.contains(day)) return;
      for (final mg in list) {
        if (hits.containsKey(mg)) hits[mg] = hits[mg]! + 1;
      }
    });
    return hits;
  }

  /// «أسبوعك» above the day editors of a custom plan: how often each muscle
  /// comes round, coloured — never (red), once for a main muscle (amber), or
  /// fine — and what is still wrong, live, before «متابعة» is pressed. The
  /// hard rules (recovery, coverage) still block on «متابعة»; the notes here
  /// say the same thing earlier, plus the softer ones (arms never trained).
  Widget _buildCustomWeekSummary(SplitSetupData s) {
    final hits = _customHits(s);
    final empty = _emptyCustomDays(s);
    final blocking = _firstCustomViolation(s);
    final notes = <String>[
      if (empty.isNotEmpty)
        _isAr
            ? 'أيام بلا عضلات: ${empty.map(_dayName).join('، ')} — اختر لكل يوم.'
            : 'Days with no muscles: ${empty.map(_dayName).join(', ')} — pick for each.',
      if (blocking != null && empty.isEmpty) blocking,
      if ((hits['Biceps'] ?? 0) == 0 || (hits['Triceps'] ?? 0) == 0)
        _isAr
            ? 'الذراعين ما إلهم يوم: السحب بيشغّل البايسبس والدفع بيشغّل الترايسبس، بس تمرين مباشر إلهم بيفرق.'
            : 'Arms have no day: pulling works the biceps and pressing the triceps, but direct work helps.',
    ];
    Color fg(String mg, int n) {
      if (n == 0) {
        return _SplitSetupWizardScreenState._majorMuscles.contains(mg) ? Hp.danger : Hp.muted;
      }
      if (n == 1 && _SplitSetupWizardScreenState._majorMuscles.contains(mg) && s.trainingDays.length > 2) {
        return Hp.warn;
      }
      return Hp.goodText;
    }

    Color bg(String mg, int n) {
      if (n == 0) {
        return _SplitSetupWizardScreenState._majorMuscles.contains(mg) ? Hp.dangerBg : Hp.fill;
      }
      if (n == 1 && _SplitSetupWizardScreenState._majorMuscles.contains(mg) && s.trainingDays.length > 2) {
        return Hp.warnBg;
      }
      return Hp.goodBg;
    }

    return Container(
      margin: EdgeInsets.fromLTRB(4.8.w, 0, 4.8.w, 1.5.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isAr ? 'أسبوعك' : 'Your week',
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.4.h),
          Text(
            _isAr
                ? 'كم مرة كل عضلة بالأسبوع — العضلات الكبيرة أحسن مرتين.'
                : 'How often each muscle comes round — big muscles do best twice.',
            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted, height: 1.4),
          ),
          SizedBox(height: 1.h),
          Wrap(
            spacing: 1.6.w,
            runSpacing: 0.8.h,
            children: [
              for (final mg in _SplitSetupWizardScreenState._customMuscleOptions)
                Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: 2.4.w, vertical: 0.5.h),
                  decoration: BoxDecoration(
                    color: bg(mg, hits[mg] ?? 0),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    (hits[mg] ?? 0) == 0
                        ? '${_muscleLabel(mg)} · ${_isAr ? 'ولا مرة' : 'none'}'
                        : '${_muscleLabel(mg)} ×${hits[mg]}',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w800,
                      color: fg(mg, hits[mg] ?? 0),
                    ),
                  ),
                ),
            ],
          ),
          for (final n in notes) ...[
            SizedBox(height: 1.h),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: 0.2.h),
                  child: AppGlyph(PhosphorIconsDuotone.info,
                      size: 13.sp, color: Hp.warn),
                ),
                SizedBox(width: 1.6.w),
                Expanded(
                  child: Text(
                    n,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.warn,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Returns a warning message for the first recovery/frequency rule the custom
  /// plan violates, or null if it's valid. Used to block progression.
  String? _firstCustomViolation(SplitSetupData s) {
    // A training day with nothing picked: asked for, not filled in silently.
    final empty = _emptyCustomDays(s);
    if (empty.isNotEmpty) {
      return _isAr
          ? 'يوم ${_dayName(empty.first)} ما فيه عضلات — اختر عضلات لكل يوم تمرين.'
          : '${_dayName(empty.first)} has no muscles — pick muscles for every training day.';
    }
    final muscleDays = <String, List<String>>{};
    s.customDayMuscles.forEach((day, list) {
      if (!s.trainingDays.contains(day)) return;
      for (final mg in list) {
        muscleDays.putIfAbsent(mg, () => []).add(day);
      }
    });

    // Recovery: per-muscle frequency cap + no consecutive days for large muscles.
    for (final entry in muscleDays.entries) {
      final mg = entry.key;
      final days = entry.value;
      if (days.length > _weeklyCap(mg)) {
        return _isAr
            ? '${_muscleLabel(mg)} متكررة أكثر من ${_weeklyCap(mg)} مرات بالأسبوع — قلّلها عشان التعافي.'
            : '${_muscleLabel(mg)} appears more than ${_weeklyCap(mg)}×/week — reduce it for recovery.';
      }
      if (_isLargeMuscle(mg)) {
        for (int a = 0; a < days.length; a++) {
          for (int b = a + 1; b < days.length; b++) {
            if (_daysAdjacent(days[a], days[b])) {
              return _isAr
                  ? '${_muscleLabel(mg)} في يومين متتاليين — خلّي يوم فاصل بينهن.'
                  : '${_muscleLabel(mg)} is on back-to-back days — leave a rest day between them.';
            }
          }
        }
      }
    }

    // Balance: every major muscle must be trained at least once this week.
    for (final mg in _SplitSetupWizardScreenState._majorMuscles) {
      if ((muscleDays[mg]?.length ?? 0) == 0) {
        return _isAr
            ? 'ما تتمرّن ${_muscleLabel(mg)} هالأسبوع — العضلات الأساسية لازم تتغطّى. أضِفها ليوم.'
            : 'You\'re not training ${_muscleLabel(mg)} this week — core muscles must be covered. Add it to a day.';
      }
    }

    // With 5+ training days, each major muscle should be hit at least twice.
    if (s.trainingDays.length > 4) {
      for (final mg in _SplitSetupWizardScreenState._majorMuscles) {
        if ((muscleDays[mg]?.length ?? 0) < 2) {
          return _isAr
              ? 'عندك ${s.trainingDays.length} أيام تمرين — درّب ${_muscleLabel(mg)} مرتين بالأسبوع على الأقل لأفضل نتيجة.'
              : 'You train ${s.trainingDays.length} days — hit ${_muscleLabel(mg)} at least twice a week for best results.';
        }
      }
    }

    return null;
  }

  /// Continue handler: blocks progression (with a message) if the custom plan
  /// breaks a recovery/frequency rule.
  void _onContinuePressed() {
    if (_currentPage == 1) {
      // The questionnaire is done: that is its "last updated".
      final uid = ref.read(authStateProvider).asData?.value?.uid;
      if (uid != null) markBodyDataConfirmed(uid).catchError((Object _) {});
    }
    if (_currentPage == 4) {
      final setup = ref.read(splitSetupDataProvider).value;
      if (setup != null && setup.splitType == 'custom') {
        final violation = _firstCustomViolation(setup);
        if (violation != null) {
          _coachWarn(violation);
          return;
        }
      }
    }
    _nextPage();
  }
}
