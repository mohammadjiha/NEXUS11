part of '../coach_player_detail_screen.dart';

extension _CoachPlayerDetailScreenStateBodyTab on _CoachPlayerDetailScreenState {
  Widget _buildBodyTab(UserModel player, BuildContext context) {
    final metricsAsync = ref.watch(
      playerHealthMetricsStreamProvider(player.uid),
    );

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      child: metricsAsync.when(
        data: (data) {
          if (data == null) {
            return Container(
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4.w),
                border: Border.all(color: Hp.line, width: 0.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const AppGlyph(
                        PhosphorIconsDuotone.watch,
                        color: Hp.muted,
                        size: 18,
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        L.t('Heart rate and sleep', 'ضربات القلب والنوم'),
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 1.5.h),
                  Text(
                    L.t("The player hasn't linked their watch yet, or hasn't opened the app since — the data shows here as soon as it syncs.", 'اللاعب لسا ما ربط ساعته أو ما فتح تطبيقه بعد لآخر مرة — رح تظهر البيانات هون أول ما يزامن.'),
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.muted,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            );
          }

          final heartRate = data['heartRateBpm'] as num?;
          final sleepMinutes = data['sleepMinutes'] as num?;
          final sleepQuality = data['sleepQuality'] as String?;
          final updatedAt = data['updatedAt'];
          final bedtime = data['bedtime'];
          final wakeTime = data['wakeTime'];
          // Today's running totals, stamped with the day they belong to.
          final steps = (data['stepsToday'] as num?)?.toInt() ?? 0;
          final activeKcal = (data['activeKcalToday'] as num?)?.toInt() ?? 0;
          final activityDay = data['activityDay'] as String?;
          final now = DateTime.now();
          final todayKey =
              '${now.year}-${now.month.toString().padLeft(2, '0')}-'
              '${now.day.toString().padLeft(2, '0')}';
          // A count from an earlier day is labelled with that day, never
          // passed off as today's.
          String activityLabel(String what) {
            if (activityDay == null || activityDay == todayKey) {
              return L.t('$what today', '$what اليوم');
            }
            final d = DateTime.tryParse(activityDay);
            return d == null ? what : '$what ${DateFormat('d MMM').format(d)}';
          }

          String? lastSynced;
          if (updatedAt != null) {
            final dt = (updatedAt as dynamic).toDate() as DateTime;
            lastSynced = DateFormat('d MMM, h:mm a').format(dt);
          }

          final qualityLabel =
              {
                'excellent': L.t('Excellent', 'ممتاز'),
                'good': L.t('Good', 'جيد'),
                'poor': L.t('Short', 'قليل'),
              }[sleepQuality] ??
              sleepQuality;
          final qualityColor =
              {
                'excellent': Hp.good,
                'good': Hp.orange,
                'poor': Hp.danger,
              }[sleepQuality] ??
              Hp.muted;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (lastSynced != null)
                Padding(
                  padding: EdgeInsets.only(bottom: 1.5.h),
                  child: Text(
                    L.t('Last sync: $lastSynced', 'آخر مزامنة: $lastSynced'),
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      color: Hp.muted,
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: EdgeInsets.all(3.5.w),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: AlignmentDirectional.topStart,
                          end: AlignmentDirectional.bottomEnd,
                          colors: [Hp.danger, Hp.danger],
                        ),
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const AppGlyph(
                            PhosphorIconsDuotone.heart,
                            color: Colors.white,
                            size: 16,
                          ),
                          SizedBox(height: 1.h),
                          Text(
                            heartRate != null ? '${heartRate.toInt()}' : '--',
                            style: TextStyle(
                              fontSize: 24.sp,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: -1,
                            ),
                          ),
                          Text(
                            'bpm',
                            style: TextStyle(
                              fontSize: 10.sp,
                              color: Colors.white.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Container(
                      padding: EdgeInsets.all(3.5.w),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                        border: Border.all(
                          color: Hp.line,
                          width: 0.5,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const AppGlyph(
                            PhosphorIconsDuotone.moon,
                            color: Hp.orange,
                            size: 16,
                          ),
                          SizedBox(height: 1.h),
                          Text(
                            sleepMinutes != null
                                ? '${sleepMinutes.toInt() ~/ 60}h ${sleepMinutes.toInt() % 60}m'
                                : '--',
                            style: TextStyle(
                              fontSize: 20.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.ink,
                              letterSpacing: -0.5,
                            ),
                          ),
                          if (qualityLabel != null)
                            Text(
                              qualityLabel,
                              style: TextStyle(
                                fontSize: 11.sp,
                                fontWeight: FontWeight.w700,
                                color: qualityColor,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (bedtime != null && wakeTime != null) ...[
                SizedBox(height: 1.5.h),
                Builder(
                  builder: (context) {
                    final bed = (bedtime as dynamic).toDate() as DateTime;
                    final wake = (wakeTime as dynamic).toDate() as DateTime;
                    return Text(
                      L.t("Bed ${DateFormat('h:mm a').format(bed)} — Wake ${DateFormat('h:mm a').format(wake)}", 'النوم ${DateFormat('h:mm a').format(bed)} — الاستيقاظ ${DateFormat('h:mm a').format(wake)}'),
                      style: TextStyle(
                        fontSize: 12.sp,
                        color: Hp.muted,
                      ),
                    );
                  },
                ),
              ],
              if (steps > 0 || activeKcal > 0) ...[
                SizedBox(height: 1.5.h),
                Row(
                  children: [
                    Expanded(
                      child: _healthStat(
                        icon: PhosphorIconsDuotone.personSimpleWalk,
                        color: Hp.blueText,
                        label: activityLabel(L.t('Steps', 'خطوات')),
                        value: steps > 0
                            ? NumberFormat.decimalPattern().format(steps)
                            : '--',
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: _healthStat(
                        icon: PhosphorIconsDuotone.fire,
                        color: Hp.orangeText,
                        label: activityLabel(L.t('Active calories', 'سعرات الحركة')),
                        value: activeKcal > 0 ? '$activeKcal kcal' : '--',
                      ),
                    ),
                  ],
                ),
              ],
            ],
          );
        },
        loading: () => const SkeletonListPage(count: 5),
        error: (_, _) => Center(
          child: Text(
            L.t("Couldn't load health data", 'تعذر تحميل بيانات الصحة'),
            style: TextStyle(fontSize: 14.sp, color: Colors.grey),
          ),
        ),
      ),
    );
  }

  Widget _healthStat({
    required DuoIcon icon,
    required Color color,
    required String label,
    required String value,
  }) {
    return Container(
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppGlyph(icon, color: color, size: 16),
          SizedBox(height: 1.h),
          Text(
            value,
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
              letterSpacing: -0.5,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: FontWeight.w600,
              color: Hp.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryTab(UserModel player, BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      child: Center(
        child: Text(
          'coach_activity_history_area'.tr(context),
          style: TextStyle(fontSize: 16.sp, color: Colors.grey),
        ),
      ),
    );
  }

  Widget _buildFinanceTab(UserModel player, BuildContext context) {
    final isExpired =
        player.subscriptionEnd != null &&
        player.subscriptionEnd!.isBefore(DateTime.now());

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 2.h),
          _buildSubscriptionCard(player, isExpired, context),
          if (isExpired) _buildRenewalAlert(player, context),
          SizedBox(height: 3.h),
          _buildFinancialSummary(player),
          SizedBox(height: 3.h),
          Text(
            'coach_payment_history'.tr(context),
            style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800),
          ),
          SizedBox(height: 2.h),
          _buildPaymentHistoryList(player, context),
          SizedBox(height: 10.h),
        ],
      ),
    );
  }

  Widget _buildSubscriptionCard(
    UserModel player,
    bool isExpired,
    BuildContext context,
  ) {
    return Container(
      padding: EdgeInsets.all(5.w),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          // Navy like every hero; red only when it has actually run out.
          colors: isExpired
              ? [Hp.danger, Hp.danger]
              : [Hp.hero, Hp.heroRaised],
        ),
        borderRadius: NxRadius.lgAll,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'coach_current_subscription'.tr(context),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: 13.sp,
                ),
              ),
              AppGlyph(
                isExpired ? PhosphorIconsDuotone.warning : PhosphorIconsDuotone.checkCircle,
                color: Colors.white,
                size: 20.sp,
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          Text(
            player.subscriptionPlan ?? 'coach_custom_plan'.tr(context),
            style: TextStyle(
              color: Colors.white,
              fontSize: 22.sp,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 2.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'coach_expires_on'.tr(context),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 11.sp,
                    ),
                  ),
                  Text(
                    player.subscriptionEnd != null
                        ? DateFormat(
                            'MMM dd, yyyy',
                          ).format(player.subscriptionEnd!)
                        : 'never_label'.tr(context),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'coach_status'.tr(context),
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 11.sp,
                    ),
                  ),
                  Text(
                    isExpired
                        ? 'expired_label'.tr(context)
                        : 'active_label'.tr(context),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRenewalAlert(UserModel player, BuildContext context) {
    return Container(
      margin: EdgeInsets.only(top: 2.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          AppGlyph(PhosphorIconsDuotone.info, color: Colors.red, size: 22.sp),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(
              'coach_subscription_expired_suspended'.tr(context),
              style: TextStyle(
                color: Colors.red[800],
                fontSize: 13.sp,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFinancialSummary(UserModel player) {
    final paymentsAsync = ref.watch(coachPaymentsProvider(player.uid));
    final payments = paymentsAsync.asData?.value ?? [];

    // Prefer the LIVE member record (coachMembersProvider is a realtime stream)
    // over the snapshot passed into this screen, so edits/deletions made from
    // the coach, admin, OR super-admin reflect here immediately.
    final members = ref.watch(coachMembersProvider).asData?.value ?? const [];
    final live = members.firstWhere(
      (m) => m.uid == player.uid,
      orElse: () => player,
    );

    // Totals come from the STORED fields — kept current by every add/delete/
    // edit — falling back to summing records only when a stored value is
    // missing (legacy docs).
    final double recordSum = payments.fold<double>(
      0.0,
      (total, p) => total + p.amount,
    );
    final double totalPaid = live.amountPaid ?? recordSum;
    final double totalAmount = (live.totalAmount ?? 0.0) > 0
        ? live.totalAmount!
        : totalPaid;
    final double remaining = (live.amountRemaining ?? (totalAmount - totalPaid))
        .clamp(0.0, double.infinity);

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildSummaryBox(
                'total_amount_label'.tr(context),
                '${totalAmount.toStringAsFixed(0)} JD',
                Hp.ink,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: _buildSummaryBox(
                'total_paid_label'.tr(context),
                '${totalPaid.toStringAsFixed(0)} JD',
                Colors.green,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: _buildSummaryBox(
                'remaining_label'.tr(context),
                '${remaining.toStringAsFixed(0)} JD',
                remaining > 0 ? Hp.orange : Colors.green,
              ),
            ),
          ],
        ),
        if (payments.isNotEmpty) ...[
          SizedBox(height: 1.h),
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: Text(
              'records_total_paid'.trP(context, {
                'count': payments.length,
                'total': totalPaid.toStringAsFixed(0),
              }),
              style: TextStyle(
                fontSize: 14.sp,
                color: Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSummaryBox(String label, String amount, Color color) {
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Hp.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12.sp,
              color: Colors.grey[600],
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            amount,
            style: TextStyle(
              fontSize: 18.sp,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentHistoryList(UserModel player, BuildContext context) {
    final paymentsAsync = ref.watch(coachPaymentsProvider(player.uid));
    return paymentsAsync.when(
      data: (payments) {
        final visiblePayments = payments.isEmpty
            ? _fallbackPaymentRecords(player, context)
            : payments;
        if (visiblePayments.isEmpty) {
          return Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 4.h),
              child: Text(
                'coach_no_payment_history'.tr(context),
                style: TextStyle(color: Colors.grey, fontSize: 14.sp),
              ),
            ),
          );
        }
        return ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: visiblePayments.length,
          itemBuilder: (context, index) {
            return _buildPaymentRecordCard(visiblePayments[index], player);
          },
        );
      },
      loading: () => const SkeletonListPage(count: 5),
      error: (e, st) => Center(child: Text('${'error_prefix'.tr(context)} $e')),
    );
  }

  List<PaymentRecord> _fallbackPaymentRecords(
    UserModel player,
    BuildContext context,
  ) {
    if (!player.isActive) return const [];

    final total = player.totalAmount ?? 0.0;
    final paid = player.amountPaid ?? 0.0;
    final remaining = player.amountRemaining ?? 0.0;

    final start = player.subscriptionStart ?? player.createdAt;
    final end = player.subscriptionEnd ?? start;
    return [
      PaymentRecord(
        id: 'current-finance',
        planName: player.subscriptionPlan ?? 'coach_custom_plan'.tr(context),
        amount: paid,
        totalAmount: total,
        discountAmount: player.discountAmount ?? 0.0,
        amountRemaining: remaining,
        paymentMethod: player.paymentMethod ?? 'pending_label'.tr(context),
        paymentDate: start,
        durationDays: end.difference(start).inDays,
        type: 'current_balance',
      ),
    ];
  }
}
