part of '../admin_finance_view.dart';

extension _PlayersTab on _AdminFinanceViewState {
  Widget _buildPlayersTab(List<UserModel> players, String gymId, String adminUid) {
    final sorted = [...players]
      ..sort((a, b) =>
          (b.amountRemaining ?? 0).compareTo(a.amountRemaining ?? 0));

    final q = _playerQuery.trim().toLowerCase();
    final displayed = q.isEmpty
        ? sorted
        : sorted.where((p) {
            final name =
                '${p.firstName ?? ''} ${p.lastName ?? ''}'.toLowerCase();
            final phone = (p.phone ?? '').toLowerCase();
            return name.contains(q) || phone.contains(q);
          }).toList();
    _playersTotal = displayed.length;

    return _paged(2, ListView(
      padding: EdgeInsets.only(bottom: 12.h, top: 1.h),
      children: [
        // ── Search bar ──────────────────────────────────────────────────────
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
          child: TextField(
            controller: _playerSearchCtrl,
            style: TextStyle(fontSize: 13.sp, color: Hp.ink),
            onChanged: (v) => _rebuild(() {
              _playerQuery = v;
              _playersShown = _AdminFinanceViewState._step; // a new search starts from the top
            }),
            decoration: InputDecoration(
              hintText: L.t('Search player...', 'ابحث عن لاعب...'),
              hintStyle: TextStyle(color: Hp.muted, fontSize: 13.sp),
              prefixIcon:
                  AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted, size: 18.sp),
              suffixIcon: _playerQuery.isNotEmpty
                  ? GestureDetector(
                      onTap: () {
                        _playerSearchCtrl.clear();
                        _rebuild(() {
                          _playerQuery = '';
                          _playersShown = _AdminFinanceViewState._step;
                        });
                      },
                      child: AppGlyph(PhosphorIconsDuotone.x,
                          color: Hp.muted, size: 16.sp),
                    )
                  : null,
              filled: true,
              fillColor: Hp.fill,
              contentPadding:
                  EdgeInsets.symmetric(vertical: 1.2.h, horizontal: 3.w),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(3.w),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),

        _sectionCard(
          icon: '👥',
          title: L.t('Player payments (${displayed.length}/${players.length})',
              'دفعات اللاعبين (${displayed.length}/${players.length})'),
          child: displayed.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(4.w),
                  child: Text(
                    q.isEmpty ? L.t('No players.', 'لا يوجد لاعبون.') : L.t('No results for "$q"', 'لا يوجد نتائج لـ "$q"'),
                    style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
                  ),
                )
              : Column(
                  children: [
                    ...displayed.take(_playersShown).map((p) => _buildPlayerFinanceRow(p, gymId, adminUid)),
                    _moreRow(_playersShown, displayed.length, () => _rebuild(() => _playersShown += _AdminFinanceViewState._step)),
                  ],
                ),
        ),
      ],
    ));
  }

  Widget _buildPlayerFinanceRow(UserModel p, String gymId, String adminUid) {
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    final total = p.totalAmount ?? 0.0;
    final paid = p.amountPaid ?? 0.0;
    final remaining = p.amountRemaining ?? 0.0;

    // Color logic: gray = no data, red = nothing paid, orange = partial, green = full
    final bool noData = total <= 0;
    final double pct = noData ? 0.0 : (paid / total).clamp(0.0, 1.0);
    final bool isFullyPaid = !noData && remaining <= 0;
    final bool isUnpaid = !noData && paid <= 0;

    final Color barColor = noData
        ? Hp.fill
        : isFullyPaid
            ? Hp.good   // green
            : isUnpaid
                ? Hp.danger // red
                : Hp.orange; // orange

    final String statusLabel = noData
        ? L.t('No subscription', 'لا يوجد اشتراك')
        : isFullyPaid
            ? L.t('✅ Fully paid', '✅ مدفوع بالكامل')
            : isUnpaid
                ? L.t('🔴 Unpaid', '🔴 لم يدفع')
                : L.t('🟠 ${_money(remaining)} JD left', '🟠 باقي ${_money(remaining)} JD');

    return GestureDetector(
      onTap: noData ? null : () => _showAddPaymentSheet(p, gymId, adminUid),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
        decoration: const BoxDecoration(
          border: Border(
              top: BorderSide(
                  color: Hp.line, width: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name.isEmpty ? p.email : name,
                          style: TextStyle(
                              fontSize: 17.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.ink)),
                      SizedBox(height: 0.2.h),
                      Text(p.subscriptionPlan ?? L.t('No plan', 'بدون خطة'),
                          style: TextStyle(
                              fontSize: 13.sp, color: Hp.muted)),
                      SizedBox(height: 0.3.h),
                      // Email row
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: p.email));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(L.t('Email copied', 'تم نسخ الإيميل'),
                                  style: TextStyle(fontSize: 12.sp)),
                              duration: const Duration(seconds: 1),
                              backgroundColor: Colors.blueGrey[800],
                            ),
                          );
                        },
                        child: Row(
                          children: [
                            AppGlyph(PhosphorIconsDuotone.envelope,
                                size: 13.sp, color: Colors.blueAccent.withValues(alpha: 0.7)),
                            SizedBox(width: 1.w),
                            Flexible(
                              child: Text(p.email,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12.sp,
                                      color: Colors.blueAccent.withValues(alpha: 0.8))),
                            ),
                          ],
                        ),
                      ),
                      // Password row — the plaintext temp password now lives
                      // in users/{uid}/credentials/current (see
                      // firestore.rules), not on the bulk-loaded UserModel,
                      // so it's fetched on demand instead of read off `p`.
                      FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                        future: FirebaseFirestore.instance
                            .collection('users').doc(p.uid)
                            .collection('credentials').doc('current')
                            .get(),
                        builder: (context, snap) {
                          final pw = snap.data?.data()?['password'] as String?;
                          if (pw == null || pw.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return GestureDetector(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: pw));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(L.t('Password copied', 'تم نسخ كلمة المرور'),
                                      style: TextStyle(fontSize: 12.sp)),
                                  duration: const Duration(seconds: 1),
                                  backgroundColor: Colors.blueGrey[800],
                                ),
                              );
                            },
                            child: Row(
                              children: [
                                AppGlyph(PhosphorIconsDuotone.lock,
                                    size: 13.sp, color: Colors.amber.withValues(alpha: 0.7)),
                                SizedBox(width: 1.w),
                                Text(pw,
                                    style: TextStyle(
                                        fontSize: 12.sp,
                                        color: Colors.amber.withValues(alpha: 0.8),
                                        fontFamily: 'monospace')),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    EmojiLabel(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w800,
                        color: barColor,
                      ),
                    ),
                    SizedBox(height: 0.2.h),
                    Text(
                      'دفع ${_money(paid)} JD · إجمالي ${_money(total)} JD',
                      style: TextStyle(
                          fontSize: 12.sp,
                          color: Hp.muted),
                    ),
                  ],
                ),
              ],
            ),
            SizedBox(height: 1.h),
            ClipRRect(
              borderRadius: BorderRadius.circular(1.w),
              child: LinearProgressIndicator(
                value: pct,
                backgroundColor: Hp.fill,
                valueColor: AlwaysStoppedAnimation(barColor),
                minHeight: 6,
              ),
            ),
            if (!noData && !isFullyPaid)
              Padding(
                padding: EdgeInsets.only(top: 0.5.h),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AppGlyph(PhosphorIconsDuotone.plusCircle,
                        size: 14.sp, color: Hp.muted),
                    SizedBox(width: 1.w),
                    Text(L.t('Tap to record a payment', 'اضغط لتسجيل دفعة'),
                        style: TextStyle(
                            fontSize: 12.sp, color: Hp.muted)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ── Section card ──────────────────────────────────────────────────────────

  Widget _sectionCard({
    required String icon,
    required String title,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
            color: Hp.line, width: 0.5),
        borderRadius: BorderRadius.circular(4.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?trailing,
          Padding(
            padding: EdgeInsets.fromLTRB(
                4.w, trailing != null ? 0 : 3.h, 4.w, 2.h),
            child: Row(
              children: [
                AppGlyph.emoji(icon, size: 18.sp),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Hp.line, height: 1),
          child,
          SizedBox(height: 0.5.h),
        ],
      ),
    );
  }

  // ── Add expense ───────────────────────────────────────────────────────────

  void _showAddExpenseSheet(String gymId, String adminUid) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddExpenseSheet(
        gymId: gymId,
        adminUid: adminUid,
        repo: ref.read(adminRepositoryProvider),
        onAdded: () => ref.invalidate(adminExpensesProvider(gymId)),
      ),
    );
  }

  void _showAddPaymentSheet(UserModel player, String gymId, String adminUid) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddPaymentSheet(
        player: player,
        gymId: gymId,
        adminUid: adminUid,
        repo: ref.read(adminRepositoryProvider),
        onAdded: () => ref.invalidate(adminPlayersProvider(gymId)),
      ),
    );
  }

  Future<void> _deleteExpense(String gymId, String id) async {
    if (id.isEmpty) return;
    try {
      await ref
          .read(adminRepositoryProvider)
          .deleteExpense(gymId: gymId, expenseId: id);
      ref.invalidate(adminExpensesProvider(gymId));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  // ── PDF Export ────────────────────────────────────────────────────────────

  // ── Export: show format picker ─────────────────────────────────────────────
}
