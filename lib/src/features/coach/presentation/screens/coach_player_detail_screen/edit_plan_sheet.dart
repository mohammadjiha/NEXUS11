part of '../coach_player_detail_screen.dart';

class _EditPlanSheet extends ConsumerStatefulWidget {
  final UserModel player;
  final SplitSetupData current;
  final VoidCallback onSaved;

  const _EditPlanSheet({
    required this.player,
    required this.current,
    required this.onSaved,
  });

  @override
  ConsumerState<_EditPlanSheet> createState() => _EditPlanSheetState();
}

class _EditPlanSheetState extends ConsumerState<_EditPlanSheet> {
  static const _dayOrder = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  static const _splitTypes = [
    'Push/Pull/Legs',
    'Upper/Lower',
    'Full Body',
    'Bro Split',
    'Arnold Split',
    'Custom',
  ];

  late int _daysPerWeek;
  late String _splitType;
  late List<String> _trainingDays;
  late DateTime _startDate;
  bool _saving = false;

  String _splitTypeLabel(BuildContext context, String s) =>
      splitTypeDisplayLabel(context, s);

  @override
  void initState() {
    super.initState();
    _daysPerWeek = widget.current.daysPerWeek;
    _splitType = widget.current.splitType.isNotEmpty
        ? widget.current.splitType
        : _splitTypes.first;
    _trainingDays = List<String>.from(widget.current.trainingDays);
    _startDate = widget.current.planStartDate ?? DateTime.now();
  }

  Future<void> _pickStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      builder: (ctx, child) => Theme(data: ThemeData.dark(), child: child!),
    );
    if (picked != null) setState(() => _startDate = picked);
  }

  Future<void> _save() async {
    if (_trainingDays.length != _daysPerWeek) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Select exactly $_daysPerWeek training days (${_trainingDays.length} selected)',
          ),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    var closedAfterSave = false;
    try {
      await ref
          .read(coachRepositoryProvider)
          .savePlayerSplitSetup(
            playerUid: widget.player.uid,
            daysPerWeek: _daysPerWeek,
            splitType: _splitType,
            trainingDays: _trainingDays,
            planStartDate: _startDate,
          );
      if (!mounted) return;
      widget.onSaved();
      final successMessage = 'training_plan_saved'.tr(context);
      setState(() => _saving = false);
      closedAfterSave = true;
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text(successMessage)),
      );
      return;
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('error_with_detail'.trP(context, {'e': e}))),
        );
      }
    } finally {
      if (mounted && !closedAfterSave) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      padding: EdgeInsets.fromLTRB(
        5.w,
        2.h,
        5.w,
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 12.w,
              height: 4,
              margin: EdgeInsets.only(bottom: 2.h),
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),

          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'set_training_plan_title'.tr(context),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
              IconButton(
                icon: const AppGlyph(PhosphorIconsDuotone.x),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          Text(
            'plan_for_name'.trP(context, {
              'name':
                  '${widget.player.firstName ?? ''} ${widget.player.lastName ?? ''}'
                      .trim(),
            }),
            style: TextStyle(fontSize: 14.sp, color: Colors.grey[600]),
          ),

          SizedBox(height: 2.h),

          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Days per week ────────────────────────────────────────
                  _sectionTitle('days_per_week_label'.tr(context)),
                  SizedBox(height: 1.h),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [3, 4, 5, 6].map((d) {
                      final sel = _daysPerWeek == d;
                      return Expanded(
                        child: GestureDetector(
                          onTap: () {
                            setState(() {
                              _daysPerWeek = d;
                              // Keep only d days
                              if (_trainingDays.length > d) {
                                _trainingDays = _trainingDays.take(d).toList();
                              }
                            });
                          },
                          child: Container(
                            margin: EdgeInsets.only(right: d < 6 ? 2.w : 0),
                            padding: EdgeInsets.symmetric(vertical: 1.5.h),
                            decoration: BoxDecoration(
                              color: sel
                                  ? Hp.ink
                                  : Hp.fill,
                              borderRadius: BorderRadius.circular(2.w),
                            ),
                            alignment: Alignment.center,
                            child: Column(
                              children: [
                                Text(
                                  '$d',
                                  style: TextStyle(
                                    fontSize: 18.sp,
                                    fontWeight: FontWeight.w800,
                                    color: sel
                                        ? Colors.white
                                        : Hp.ink,
                                  ),
                                ),
                                Text(
                                  'days',
                                  style: TextStyle(
                                    fontSize: 11.sp,
                                    color: sel
                                        ? Colors.white70
                                        : Colors.grey[500],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  SizedBox(height: 3.h),

                  // ── Split type ───────────────────────────────────────────
                  _sectionTitle('split_type_label'.tr(context)),
                  SizedBox(height: 1.h),
                  Wrap(
                    spacing: 2.w,
                    runSpacing: 1.h,
                    children: _splitTypes.map((s) {
                      final sel = _splitType == s;
                      return GestureDetector(
                        onTap: () => setState(() => _splitType = s),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 3.5.w,
                            vertical: 1.2.h,
                          ),
                          decoration: BoxDecoration(
                            color: sel
                                ? Hp.ink
                                : Hp.fill,
                            borderRadius: BorderRadius.circular(2.w),
                            border: sel
                                ? null
                                : Border.all(color: Hp.line),
                          ),
                          child: Text(
                            _splitTypeLabel(context, s),
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w700,
                              color: sel
                                  ? Colors.white
                                  : Hp.ink,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  SizedBox(height: 3.h),

                  // ── Training days ────────────────────────────────────────
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _sectionTitle('training_days_label'.tr(context)),
                      Text(
                        'n_of_n_selected'.trP(context, {
                          'sel': _trainingDays.length,
                          'total': _daysPerWeek,
                        }),
                        style: TextStyle(
                          fontSize: 12.sp,
                          color: _trainingDays.length == _daysPerWeek
                              ? Colors.green
                              : Hp.orange,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 1.h),
                  Builder(
                    builder: (_) {
                      // Show the 7 day-chips in chronological order STARTING
                      // at the Start Date's weekday, not fixed Mon-first — so
                      // the dates underneath always read left-to-right in
                      // ascending order instead of jumping backwards mid-row
                      // (e.g. Mon/Tue showing dates from the *next* week after
                      // Wed/Thu/Fri/Sat/Sun of the start week).
                      final normalizedStart = DateTime(
                        _startDate.year,
                        _startDate.month,
                        _startDate.day,
                      );
                      final startIndex = normalizedStart.weekday - 1; // 0=MON
                      final orderedDays = List.generate(
                        7,
                        (i) => _dayOrder[(startIndex + i) % 7],
                      );
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: orderedDays.map((d) {
                          final sel = _trainingDays.contains(d);
                          // Calendar date for this weekday: the FIRST occurrence
                          // of that weekday on or after the Plan Start Date —
                          // never before it.
                          final targetIndex = _dayOrder.indexOf(d);
                          final offset = (targetIndex - startIndex) % 7;
                          final date = normalizedStart.add(
                            Duration(days: offset < 0 ? offset + 7 : offset),
                          );
                          return Expanded(
                            child: GestureDetector(
                              onTap: () {
                                setState(() {
                                  if (sel) {
                                    _trainingDays.remove(d);
                                  } else if (_trainingDays.length <
                                      _daysPerWeek) {
                                    _trainingDays.add(d);
                                    _trainingDays.sort(
                                      (a, b) => _dayOrder
                                          .indexOf(a)
                                          .compareTo(_dayOrder.indexOf(b)),
                                    );
                                  }
                                });
                              },
                              child: Container(
                                margin: EdgeInsets.only(
                                  right: d != 'SUN' ? 1.w : 0,
                                ),
                                padding: EdgeInsets.symmetric(vertical: 1.2.h),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? Hp.ink
                                      : Hp.fill,
                                  borderRadius: BorderRadius.circular(2.w),
                                ),
                                alignment: Alignment.center,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      d.substring(0, 1),
                                      style: TextStyle(
                                        fontSize: 14.sp,
                                        fontWeight: FontWeight.w800,
                                        color: sel
                                            ? Colors.white
                                            : Colors.grey[400],
                                      ),
                                    ),
                                    SizedBox(height: 0.3.h),
                                    Text(
                                      '${date.day}',
                                      style: TextStyle(
                                        fontSize: 10.sp,
                                        fontWeight: FontWeight.w600,
                                        color: sel
                                            ? Colors.white70
                                            : Colors.grey[400],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),

                  SizedBox(height: 3.h),

                  // ── Start date ───────────────────────────────────────────
                  _sectionTitle('plan_start_date_label'.tr(context)),
                  SizedBox(height: 1.h),
                  GestureDetector(
                    onTap: _pickStartDate,
                    child: Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                        horizontal: 4.w,
                        vertical: 1.8.h,
                      ),
                      decoration: BoxDecoration(
                        color: Hp.fill,
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(color: Hp.line),
                      ),
                      child: Row(
                        children: [
                          AppGlyph(
                            PhosphorIconsDuotone.calendarBlank,
                            size: 16.sp,
                            color: Hp.ink,
                          ),
                          SizedBox(width: 3.w),
                          Text(
                            DateFormat('EEEE, MMMM d, yyyy').format(_startDate),
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w700,
                              color: Hp.ink,
                            ),
                          ),
                          const Spacer(),
                          AppGlyph(
                            PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                            color: Colors.grey,
                            size: 16.sp,
                          ),
                        ],
                      ),
                    ),
                  ),

                  SizedBox(height: 4.h),

                  // ── Save ─────────────────────────────────────────────────
                  SizedBox(
                    width: double.infinity,
                    height: 6.5.h,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.orange,
                        disabledBackgroundColor: Hp.fill,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: NxRadius.mdAll,
                        ),
                      ),
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const CircularProgressIndicator(color: Hp.ink)
                          : Text(
                              'save_training_plan_label'.tr(context),
                              style: TextStyle(
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.onOrange,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 14.sp,
        fontWeight: FontWeight.w700,
        color: Hp.ink,
      ),
    );
  }
}
