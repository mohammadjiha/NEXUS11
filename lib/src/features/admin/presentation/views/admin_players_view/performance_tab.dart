part of '../admin_players_view.dart';

extension _AdminPlayersViewStatePerformanceTab on _AdminPlayersViewState {
  Widget _buildPerformanceTab(List<UserModel> players) {
    if (players.isEmpty) {
      return Center(
        child: Text(
          L.t('No player data yet', 'لا توجد بيانات لاعبين بعد'),
          style: TextStyle(color: Hp.muted, fontSize: 12.sp),
        ),
      );
    }

    final now = DateTime.now();
    final total = players.length;
    // "Active" must mean actually-usable: an expired subscription blocks the
    // account automatically (router + rules), so expired players count as
    // inactive here even while their manual isActive flag is still true —
    // previously they inflated the Active number (e.g. "137 active" while
    // dozens had already expired).
    final active = players
        .where((p) => p.isActive && !p.isSubscriptionExpired)
        .length;
    final inactive = total - active;
    final expired = players
        .where(
          (p) => p.subscriptionEnd != null && p.subscriptionEnd!.isBefore(now),
        )
        .length;
    final expiring = players
        .where(
          (p) =>
              p.subscriptionEnd != null &&
              !p.subscriptionEnd!.isBefore(now) &&
              p.subscriptionEnd!.difference(now).inDays <= 7,
        )
        .length;
    final noCoach = players
        .where((p) => p.assignedCoachUid == null || p.assignedCoachUid!.isEmpty)
        .length;
    final totalDebt = players.fold(0.0, (s, p) => s + (p.amountRemaining ?? 0));
    final avgDebt = total > 0 ? totalDebt / total : 0.0;

    // Goal breakdown
    final goalCounts = <String, int>{};
    for (final p in players) {
      // Counted by the one goal list, so 'build_muscle' and 'muscle_gain'
      // are not two different bars.
      final c = canonicalBodyGoal(p.goal);
      final g = c.isEmpty ? 'unknown' : bodyGoalLabel(c);
      goalCounts[g] = (goalCounts[g] ?? 0) + 1;
    }

    // Avg metrics
    final withWeight = players.where((p) => (p.weight ?? 0) > 0).toList();
    final withBMI = players
        .where((p) => (p.weight ?? 0) > 0 && (p.height ?? 0) > 0)
        .toList();
    final avgWeight = withWeight.isEmpty
        ? 0.0
        : withWeight.fold(0.0, (s, p) => s + p.weight!) / withWeight.length;
    final avgBMI = withBMI.isEmpty
        ? 0.0
        : withBMI.fold(
                0.0,
                (s, p) =>
                    s + p.weight! / ((p.height! / 100) * (p.height! / 100)),
              ) /
              withBMI.length;

    return ListView(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 12.h),
      children: [
        // ── Status breakdown ───────────────────────────────────────────────
        _perfSection(L.t('MEMBERSHIP STATUS', 'حالة العضوية')),
        _statBar(L.t('Active', 'نشط'), active, total, Hp.good),
        _statBar(
          L.t('Inactive', 'غير نشط'),
          inactive,
          total,
          Hp.danger,
        ),
        _statBar(
          L.t('Expired', 'منتهي'),
          expired,
          total,
          Hp.orange,
        ),
        _statBar(
          L.t('Expiring ≤7d', 'ينتهي ≤7 أيام'),
          expiring,
          total,
          Hp.warnBg,
        ),
        SizedBox(height: 2.h),

        // ── Financial snapshot ─────────────────────────────────────────────
        _perfSection(L.t('FINANCIAL SNAPSHOT', 'لمحة مالية')),
        Row(
          children: [
            Expanded(
              child: _kpiCard(
                L.t('Total Debt', 'إجمالي الديون'),
                '${totalDebt.toStringAsFixed(0)} JD',
                Hp.orange,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: _kpiCard(
                L.t('Avg / Player', 'متوسط / لاعب'),
                '${avgDebt.toStringAsFixed(0)} JD',
                Hp.blue,
              ),
            ),
          ],
        ),
        SizedBox(height: 2.h),

        // ── Coach coverage ─────────────────────────────────────────────────
        _perfSection(L.t('COACH COVERAGE', 'تغطية الكوتشات')),
        _statBar(
          L.t('Assigned', 'معيّن'),
          total - noCoach,
          total,
          Hp.blue,
        ),
        _statBar(L.t('No coach', 'بدون كوتش'), noCoach, total, Hp.muted),
        SizedBox(height: 2.h),

        // ── Goal distribution ──────────────────────────────────────────────
        if (goalCounts.isNotEmpty) ...[
          _perfSection(L.t('GOAL DISTRIBUTION', 'توزيع الأهداف')),
          ...goalCounts.entries.map((e) {
            final label =
                {
                  'build_muscle': L.t('Build Muscle', 'بناء عضل'),
                  'lose_fat': L.t('Lose Fat', 'خسارة دهون'),
                  'maintain': L.t('Maintain', 'محافظة'),
                  'get_fit': L.t('Get Fit', 'لياقة'),
                }[e.key] ??
                e.key;
            return _statBar(label, e.value, total, Hp.orange);
          }),
          SizedBox(height: 2.h),
        ],

        // ── Avg body metrics ───────────────────────────────────────────────
        if (withWeight.isNotEmpty) ...[
          _perfSection(L.t('AVG BODY METRICS', 'متوسط قياسات الجسم')),
          Row(
            children: [
              Expanded(
                child: _kpiCard(
                  L.t('Avg Weight', 'متوسط الوزن'),
                  '${avgWeight.toStringAsFixed(1)} kg',
                  Hp.muted,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: _kpiCard(
                  L.t('Avg BMI', 'متوسط BMI'),
                  withBMI.isEmpty ? '—' : avgBMI.toStringAsFixed(1),
                  _bmiColor(avgBMI),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Color _bmiColor(double bmi) {
    if (bmi <= 0) return Hp.muted;
    if (bmi < 18.5) return Hp.blue;
    if (bmi < 25) return Hp.good;
    if (bmi < 30) return Hp.orange;
    return Hp.orange;
  }

  Widget _perfSection(String title) => Padding(
    padding: EdgeInsets.only(bottom: 1.h, top: 0.5.h),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 12.sp,
        fontWeight: FontWeight.w700,
        color: Hp.muted,
        letterSpacing: 0.5,
      ),
    ),
  );

  Widget _statBar(String label, int count, int total, Color color) {
    final pct = total == 0 ? 0.0 : count / total;
    return Padding(
      padding: EdgeInsets.only(bottom: 1.5.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '$count / $total',
                style: TextStyle(
                  color: color,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          SizedBox(height: 0.8.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 8,
              backgroundColor: Hp.fill,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiCard(String label, String value, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.5.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: color.withValues(alpha: 0.2), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            // Keep amounts like "-1211 JD" LTR even in Arabic mode.
            textDirection: ui.TextDirection.ltr,
            style: TextStyle(
              color: color,
              fontSize: 22.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 0.6.h),
          Text(
            label,
            style: TextStyle(
              color: Hp.muted,
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ── Issues tab ────────────────────────────────────────────────────────────────

  Widget _buildIssuesTab(List<UserModel> players, String gymId) {
    final now = DateTime.now();

    final expired = players
        .where(
          (p) => p.subscriptionEnd != null && p.subscriptionEnd!.isBefore(now),
        )
        .toList();
    final expiringSoon = players
        .where(
          (p) =>
              p.subscriptionEnd != null &&
              !p.subscriptionEnd!.isBefore(now) &&
              p.subscriptionEnd!.difference(now).inDays <= 7,
        )
        .toList();
    final unpaid = players.where((p) => (p.amountRemaining ?? 0) > 0).toList()
      ..sort(
        (a, b) => (b.amountRemaining ?? 0).compareTo(a.amountRemaining ?? 0),
      );
    final noCoach = players
        .where((p) => p.assignedCoachUid == null || p.assignedCoachUid!.isEmpty)
        .toList();
    final suspended = players.where((p) => !p.isActive).toList();

    final totalIssues =
        expired.length +
        expiringSoon.length +
        unpaid.length +
        noCoach.length +
        suspended.length;

    if (totalIssues == 0) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppGlyph.emoji('✅', size: 48.sp),
            SizedBox(height: 2.h),
            Text(
              L.t('No issues found', 'لا توجد مشاكل'),
              style: TextStyle(
                color: Hp.ink,
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              L.t('All players are in good standing', 'كل اللاعبين وضعهم سليم'),
              style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
            ),
          ],
        ),
      );
    }

    return _paged(['expired', 'expiring', 'unpaid', 'noCoach', 'suspended'], ListView(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 12.h),
      children: [
        // ── Summary chips ──────────────────────────────────────────────────
        Wrap(
          spacing: 2.w,
          runSpacing: 1.h,
          children: [
            if (expired.isNotEmpty)
              _issueChip(
                L.t('${expired.length} Expired', '${expired.length} منتهي'),
                Hp.danger,
              ),
            if (expiringSoon.isNotEmpty)
              _issueChip(
                L.t(
                  '${expiringSoon.length} Expiring',
                  '${expiringSoon.length} ينتهي قريباً',
                ),
                Hp.orangeText,
              ),
            if (unpaid.isNotEmpty)
              _issueChip(
                L.t('${unpaid.length} Unpaid', '${unpaid.length} غير مدفوع'),
                Hp.warn,
              ),
            if (noCoach.isNotEmpty)
              _issueChip(
                L.t(
                  '${noCoach.length} No Coach',
                  '${noCoach.length} بدون كوتش',
                ),
                Hp.blueText,
              ),
            if (suspended.isNotEmpty)
              _issueChip(
                L.t(
                  '${suspended.length} Suspended',
                  '${suspended.length} موقوف',
                ),
                Hp.muted,
              ),
          ],
        ),
        SizedBox(height: 2.h),

        // ── Expired subscriptions ──────────────────────────────────────────
        if (expired.isNotEmpty) ...[
          _issueSection(
            L.t('🔴 EXPIRED SUBSCRIPTIONS', '🔴 اشتراكات منتهية'),
            expired.length,
          ),
          ..._page('expired', expired).map(
            (p) => _issuePlayerRow(
              p,
              L.t(
                '${p.subscriptionEnd!.difference(now).inDays.abs()}d ago',
                'قبل ${p.subscriptionEnd!.difference(now).inDays.abs()} يوم',
              ),
              Hp.danger,
            ),
          ),
          _moreRow('expired'),
          SizedBox(height: 1.5.h),
        ],

        // ── Expiring soon ──────────────────────────────────────────────────
        if (expiringSoon.isNotEmpty) ...[
          _issueSection(
            L.t('🟠 EXPIRING IN ≤ 7 DAYS', '🟠 تنتهي خلال ≤ 7 أيام'),
            expiringSoon.length,
          ),
          ..._page('expiring', expiringSoon).map((p) {
            final days = p.subscriptionEnd!.difference(now).inDays;
            return _issuePlayerRow(
              p,
              days == 0
                  ? L.t('today', 'اليوم')
                  : L.t(
                      'in $days day${days == 1 ? '' : 's'}',
                      'خلال $days يوم',
                    ),
              Hp.orangeText,
            );
          }),
          _moreRow('expiring'),
          SizedBox(height: 1.5.h),
        ],

        // ── Unpaid balances ────────────────────────────────────────────────
        if (unpaid.isNotEmpty) ...[
          _issueSection(
            L.t('💰 UNPAID BALANCES', '💰 مبالغ غير مدفوعة'),
            unpaid.length,
          ),
          ..._page('unpaid', unpaid)
              .map(
                (p) => _issuePlayerRow(
                  p,
                  L.t(
                    '${(p.amountRemaining ?? 0).toStringAsFixed(0)} JD owed',
                    'عليه ${(p.amountRemaining ?? 0).toStringAsFixed(0)} JD',
                  ),
                  Hp.warn,
                ),
              ),
          _moreRow('unpaid'),
          SizedBox(height: 1.5.h),
        ],

        // ── No coach ──────────────────────────────────────────────────────
        if (noCoach.isNotEmpty) ...[
          _issueSection(
            L.t('👤 NO COACH ASSIGNED', '👤 بدون كوتش معيّن'),
            noCoach.length,
          ),
          ..._page('noCoach', noCoach).map(
            (p) => _issuePlayerRow(
              p,
              L.t('Assign +', 'تعيين +'),
              Hp.blueText,
              onTap: () => _showAssignCoachDialog(context, p, gymId),
            ),
          ),
          _moreRow('noCoach'),
          SizedBox(height: 1.5.h),
        ],

        // ── Suspended ─────────────────────────────────────────────────────
        if (suspended.isNotEmpty) ...[
          _issueSection(
            L.t('⛔ SUSPENDED ACCOUNTS', '⛔ حسابات موقوفة'),
            suspended.length,
          ),
          ..._page('suspended', suspended).map(
            (p) =>
                _issuePlayerRow(p, L.t('Suspended', 'موقوف'), Hp.muted),
          ),
          _moreRow('suspended'),
        ],
      ],
    ));
  }

  Widget _issueChip(String label, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(5.w),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 13.sp,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _issueSection(String title, int count) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: EmojiLabel(
        '$title ($count)',
        style: TextStyle(
          fontSize: 13.sp,
          fontWeight: FontWeight.w700,
          color: Hp.muted,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _issuePlayerRow(
    UserModel p,
    String tag,
    Color tagColor, {
    VoidCallback? onTap,
  }) {
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(2.5.w),
          border: Border.all(
            color: onTap != null
                ? tagColor.withValues(alpha: 0.25)
                : Hp.line,
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 12.w,
              height: 12.w,
              decoration: const BoxDecoration(
                color: Hp.fill,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : '?',
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.ink,
                ),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                name.isEmpty ? p.email : name,
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
              decoration: BoxDecoration(
                color: tagColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(1.5.w),
              ),
              child: Text(
                tag,
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                  color: tagColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Assign coach dialog ────────────────────────────────────────────────────────
}
