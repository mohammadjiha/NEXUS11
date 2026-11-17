part of '../steps_detail_screen.dart';

extension _StepsDetailScreenStateStatsCard on _StepsDetailScreenState {
  Widget _statsCard(int liveSteps, int goal) {
    final historyAsync = ref.watch(stepsHistoryProvider(_days));

    return Container(
      padding: EdgeInsets.fromLTRB(4.w, 2.4.h, 4.w, 2.4.h),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppGlyph(
                PhosphorIconsDuotone.chartBar,
                size: 15.sp,
                color: Hp.orange,
              ),
              SizedBox(width: 2.w),
              Text(
                L.t('Steps Stats', 'إحصاءات الخطوات'),
                style: TextStyle(
                  fontSize: _StepsDetailScreenState._kSection.sp,
                  fontWeight: FontWeight.w800,
                  color: _kInk,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.8.h),
          _rangeTabs(),
          SizedBox(height: 2.4.h),
          historyAsync.when(
            loading: () => SizedBox(
              height: 18.h,
              child: const Center(child: CircularProgressIndicator()),
            ),
            error: (err, stack) => SizedBox(
              height: 18.h,
              child: Center(
                child: Text(
                  L.t('Could not read your history.', 'تعذّر قراءة سجلّك.'),
                  style: TextStyle(fontSize: 12.5.sp, color: _kMuted),
                ),
              ),
            ),
            data: (history) => _chart(history, liveSteps, goal),
          ),
        ],
      ),
    );
  }

  /// Two tabs, not the shared MetricRangeTabs strip: that one offers 1y and
  /// All, and this data does not go back that far.
  Widget _rangeTabs() {
    Widget tab(int days, String label) {
      final selected = _days == days;
      return Expanded(
        child: Pressable(
          onTap: () => _rebuild(() => _days = days),
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 1.1.h),
            decoration: BoxDecoration(
              color: selected ? Hp.orange : Colors.transparent,
              borderRadius: BorderRadius.circular(3.w),
              boxShadow: selected ? Hp.orangeShadow : const [],
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w800,
                color: selected ? Hp.onOrange : _kMuted,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(1.2.w),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(4.w),
      ),
      // Pinned LTR: these are a left-to-right time axis in Latin script, and
      // under the app's RTL Directionality the row came out reversed.
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: [tab(7, '1w'), tab(30, '1m')]),
      ),
    );
  }

  Widget _chart(Map<String, int> rawHistory, int liveSteps, int goal) {
    final now = DateTime.now();

    // Today's bar comes from the LIVE count, not from the stored history.
    //
    // The store is written every 20 seconds at most (see StepTracker), so
    // without this the chart's last bar would visibly lag the big number
    // above it — two figures for the same day, disagreeing on screen.
    final history = Map<String, int>.from(rawHistory);
    if (liveSteps > 0) {
      final todayKey =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final stored = history[todayKey] ?? 0;
      if (liveSteps > stored) history[todayKey] = liveSteps;
    }

    if (history.isEmpty) {
      return _emptyHistory();
    }

    final bars = <_DayBar>[];
    for (int i = _days - 1; i >= 0; i--) {
      final day = DateTime(now.year, now.month, now.day - i);
      final key =
          '${day.year}-${day.month.toString().padLeft(2, '0')}-'
          '${day.day.toString().padLeft(2, '0')}';
      // Absent, not zero — see stepsHistoryProvider.
      bars.add(_DayBar(day: day, steps: history[key]));
    }

    final measured = bars.where((b) => b.steps != null).toList();
    final total = measured.fold<int>(0, (s, b) => s + b.steps!);
    final average = measured.isEmpty ? 0 : (total / measured.length).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 18.h,
          child: _StepBars(bars: bars, goal: goal),
        ),
        SizedBox(height: 2.h),
        Row(
          children: [
            Expanded(
              child: _summary(L.t('Total', 'الإجمالي'), _StepsDetailScreenState._grouped(total)),
            ),
            SizedBox(width: 2.w),
            Expanded(
              child: _summary(
                L.t('Daily average', 'المعدّل اليومي'),
                _StepsDetailScreenState._grouped(average),
              ),
            ),
            SizedBox(width: 2.w),
            Expanded(
              child: _summary(
                L.t('Days tracked', 'أيام مسجّلة'),
                '${measured.length}',
              ),
            ),
          ],
        ),
        if (measured.length < _days) ...[
          SizedBox(height: 1.4.h),
          Text(
            L.t(
              'Days with no bar were not tracked. Nexus started keeping a '
                  'daily record from the day you updated the app.',
              'الأيام بلا عمود لم تُسجَّل. بدأ نكسس بحفظ سجلٍّ يومي من يوم '
                  'تحديثك للتطبيق.',
            ),
            style: TextStyle(
              fontSize: _StepsDetailScreenState._kNote.sp,
              fontWeight: FontWeight.w500,
              color: _kMuted,
              height: 1.5,
            ),
          ),
        ],
      ],
    );
  }

  Widget _summary(String label, String value) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.2.h),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: _kInk,
                height: 1.1,
              ),
            ),
          ),
          SizedBox(height: 0.3.h),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _StepsDetailScreenState._kTileLabel.sp,
              fontWeight: FontWeight.w600,
              color: _kMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyHistory() {
    return SizedBox(
      height: 18.h,
      child: Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppGlyph(
                PhosphorIconsDuotone.chartBar,
                size: 24.sp,
                color: Hp.orange,
              ),
              SizedBox(height: 1.2.h),
              Text(
                L.t('No history yet', 'لا يوجد سجلّ بعد'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: _kInk,
                ),
              ),
              SizedBox(height: 0.6.h),
              Text(
                L.t(
                  'Your steps are recorded once a day. Come back tomorrow to '
                      'see the chart fill in.',
                  'تُسجَّل خطواتك مرّةً كل يوم. عُد غداً لترى الرسم يمتلئ.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w500,
                  color: _kMuted,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
