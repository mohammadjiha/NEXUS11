part of '../admin_players_view.dart';

class _PlayerDetailSheetState extends ConsumerState<_PlayerDetailSheet> {
  bool _loading = false;

  final _resetPwCtrl = TextEditingController();

  bool _savingPw = false;

  // Cached credentials fetch — created ONCE (not on every build). Recreating
  // the future inside build() reset the FutureBuilder to "waiting" on every
  // keystroke, rebuilding the password TextField from scratch and stealing its
  // focus, so nothing could be typed. Set to null to force a fresh fetch.
  Future<String?>? _pwFuture;

  // Local ScaffoldMessenger so SnackBars render ON TOP of this bottom sheet
  // instead of behind it on the page underneath.
  final GlobalKey<ScaffoldMessengerState> _sheetMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  @override
  void dispose() {
    _resetPwCtrl.dispose();
    super.dispose();
  }

  // ── Freeze / Unfreeze Subscription ───────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // Use live stream so any Firestore write (payment add/delete/sub update)
    // reflects immediately without reopening the sheet.
    final playerAsync = ref.watch(_adminPlayerDocProvider(widget.player.uid));
    final p = playerAsync.asData?.value ?? widget.player;
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    final isExpired = p.subscriptionEnd?.isBefore(DateTime.now()) ?? false;

    // Paid / total / remaining are read from the player document's STORED
    // totals — the single source of truth that every mutation keeps current:
    //   • addPayment / deletePayment increment or clear these fields,
    //   • edit-player and subscription-update SET them directly.
    // The document is streamed live (_adminPlayerDocProvider), so a change or
    // deletion made from the admin, coach, OR super-admin screens shows here
    // instantly. (Previously this summed the payment-records stream instead,
    // which meant editing the paid amount — or any change that didn't add/
    // remove an individual record — never updated this sheet.)
    final realPaid = p.amountPaid ?? 0.0;
    final realTotal = (p.totalAmount ?? 0.0) > 0 ? p.totalAmount! : realPaid;
    final realRemaining = (p.amountRemaining ?? (realTotal - realPaid)).clamp(
      0.0,
      double.infinity,
    );

    // Professional bottom-sheet pattern: DraggableScrollableSheet. It opens
    // at a sensible default height, the user can drag the handle to expand
    // it toward the full screen or shrink it back down, and its scroll
    // position and available height are handled by one single mechanism
    // (its own internal ScrollController) instead of manually-guessed fixed
    // percentages fighting with the keyboard. Wrapped in a Scaffold so its
    // SnackBars (via _sheetMessengerKey) render ON TOP of the sheet's own
    // content instead of behind it — keep that part as-is.
    final inPanel = SidePanelScope.isIn(context);
    return ScaffoldMessenger(
      key: _sheetMessengerKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: DraggableScrollableSheet(
          // In the desktop side panel the sheet fills the panel.
          initialChildSize: inPanel ? 1 : 0.6,
          minChildSize: inPanel ? 1 : 0.4,
          maxChildSize: inPanel ? 1 : 0.95,
          builder: (context, scrollController) {
            return Container(
              padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
              ),
              child: SingleChildScrollView(
                controller: scrollController,
                child: Column(
                  children: [
                    // Drag handle
                    if (!inPanel)
                    Container(
                      width: 12.w,
                      height: 4,
                      margin: EdgeInsets.only(bottom: 2.h),
                      decoration: BoxDecoration(
                        color: Hp.fill,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),

                    // Header
                    Row(
                      children: [
                        Container(
                          width: 14.w,
                          height: 14.w,
                          decoration: const BoxDecoration(
                            color: Hp.fill,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: AppGlyph.emoji('🧑', size: 22.sp),
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name.isEmpty ? p.email : name,
                                style: TextStyle(
                                  color: Hp.ink,
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              SizedBox(height: 0.5.h),
                              Text(
                                p.email,
                                style: TextStyle(
                                  color: Hp.muted,
                                  fontSize: 12.sp,
                                ),
                              ),
                              // Goal and level in the shared words, and when
                              // the player last confirmed the numbers.
                              SizedBox(height: 0.6.h),
                              BodyDataSummaryRow(player: p),
                            ],
                          ),
                        ),
                        // Edit button
                        GestureDetector(
                          onTap: () => _showEditPlayer(context),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4.w,
                              vertical: 1.2.h,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF5BA8FF,
                              ).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(2.w),
                              border: Border.all(
                                color: const Color(
                                  0xFF5BA8FF,
                                ).withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppGlyph(
                                  PhosphorIconsDuotone.pencilSimple,
                                  color: Hp.blueText,
                                  size: 15.sp,
                                ),
                                SizedBox(width: 1.w),
                                Text(
                                  L.t('Edit', 'تعديل'),
                                  style: TextStyle(
                                    color: Hp.blueText,
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(width: 2.w),
                        // Status badge
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4.w,
                            vertical: 1.h,
                          ),
                          decoration: BoxDecoration(
                            color: (p.isActive && !isExpired)
                                ? Colors.green.withValues(alpha: 0.15)
                                : Colors.red.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(2.w),
                          ),
                          child: Text(
                            isExpired
                                ? L.t('Expired', 'منتهي')
                                : (p.isActive
                                      ? L.t('Active', 'نشط')
                                      : 'Suspended'),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: (p.isActive && !isExpired)
                                  ? Colors.greenAccent
                                  : Colors.redAccent,
                            ),
                          ),
                        ),
                      ],
                    ),

                    SizedBox(height: 2.h),
                    const Divider(color: Hp.line),
                    SizedBox(height: 2.h),

                    // Info grid
                    _buildInfoGrid(p, isExpired, realPaid, realRemaining),

                    SizedBox(height: 1.5.h),
                    Builder(
                      builder: (_) {
                        final total = realTotal;
                        final paid = realPaid;
                        final remaining = realRemaining;
                        final bool noData = total <= 0;
                        final double pct = noData
                            ? 0.0
                            : (paid / total).clamp(0.0, 1.0);
                        final Color barColor = noData
                            ? Hp.fill
                            : remaining <= 0
                            ? Hp.good
                            : paid <= 0
                            ? Hp.danger
                            : Hp.orange;
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(1.w),
                          child: LinearProgressIndicator(
                            value: pct,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.08,
                            ),
                            valueColor: AlwaysStoppedAnimation(barColor),
                            minHeight: 6,
                          ),
                        );
                      },
                    ),

                    SizedBox(height: 2.h),

                    // ── Password card ────────────────────────────────────────────────
                    // The plaintext temp password now lives in the isolated
                    // users/{uid}/credentials/current subcollection (see
                    // firestore.rules), not on the bulk-loaded UserModel, so it has to
                    // be fetched on demand here rather than read off `p` directly.
                    _buildPasswordSection(context, p),

                    SizedBox(height: 2.h),

                    // Action buttons
                    if (_loading)
                      const CircularProgressIndicator(color: Hp.orangeText)
                    else
                      Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _actionBtn(
                                  icon: PhosphorIconsDuotone.arrowsLeftRight,
                                  label: L.t('Assign Coach', 'تعيين كوتش'),
                                  color: Hp.blue,
                                  onTap: _showAssignCoach,
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _actionBtn(
                                  icon: p.isActive
                                      ? PhosphorIconsDuotone.prohibit
                                      : PhosphorIconsDuotone.checkCircle,
                                  label: p.isActive
                                      ? L.t('Suspend', 'إيقاف')
                                      : L.t('Reactivate', 'إعادة تفعيل'),
                                  color: p.isActive
                                      ? Hp.danger
                                      : Hp.good,
                                  onTap: _toggleStatus,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 2.h),
                          SizedBox(
                            width: double.infinity,
                            height: 6.h,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Hp.orange,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(3.w),
                                ),
                              ),
                              onPressed: _showRenewSubscription,
                              icon: const AppGlyph(
                                PhosphorIconsDuotone.arrowsClockwise,
                                color: Hp.onOrange,
                              ),
                              label: Text(
                                L.t('Renew Subscription', 'تجديد الاشتراك'),
                                style: TextStyle(
                                  color: Hp.onOrange,
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 1.2.h),
                          SizedBox(
                            width: double.infinity,
                            height: 6.h,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Hp.fill,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(3.w),
                                ),
                              ),
                              onPressed: _showUpdateSubscription,
                              icon: const AppGlyph(
                                PhosphorIconsDuotone.creditCard,
                                color: Hp.orangeText,
                              ),
                              label: Text(
                                L.t('Edit Subscription', 'تعديل الاشتراك'),
                                style: TextStyle(
                                  color: Hp.ink,
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 2.h),
                          SizedBox(
                            width: double.infinity,
                            height: 6.h,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: widget.player.isFrozen
                                    ? const Color(
                                        0xFF34C759,
                                      ).withValues(alpha: 0.12)
                                    : const Color(
                                        0xFF5BA8FF,
                                      ).withValues(alpha: 0.12),
                                side: BorderSide(
                                  color: widget.player.isFrozen
                                      ? const Color(
                                          0xFF34C759,
                                        ).withValues(alpha: 0.5)
                                      : const Color(
                                          0xFF5BA8FF,
                                        ).withValues(alpha: 0.5),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(3.w),
                                ),
                              ),
                              onPressed: _showFreezeDialog,
                              icon: AppGlyph(
                                widget.player.isFrozen
                                    ? PhosphorIconsDuotone.playCircle
                                    : PhosphorIconsDuotone.snowflake,
                                color: widget.player.isFrozen
                                    ? Hp.goodText
                                    : Hp.blueText,
                              ),
                              label: Text(
                                widget.player.isFrozen
                                    ? L.t(
                                        'Unfreeze (${widget.player.freezeDays}d frozen)',
                                        'إلغاء التجميد (مجمّد ${widget.player.freezeDays} يوم)',
                                      )
                                    : L.t(
                                        'Freeze Subscription',
                                        'تجميد الاشتراك',
                                      ),
                                style: TextStyle(
                                  color: widget.player.isFrozen
                                      ? Hp.goodText
                                      : Hp.blueText,
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 2.h),
                          SizedBox(
                            width: double.infinity,
                            height: 6.h,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(
                                  0xFFFF3B30,
                                ).withValues(alpha: 0.12),
                                side: BorderSide(
                                  color: const Color(
                                    0xFFFF3B30,
                                  ).withValues(alpha: 0.5),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(3.w),
                                ),
                              ),
                              onPressed: _deletePlayer,
                              icon: const AppGlyph(
                                PhosphorIconsDuotone.trash,
                                color: Hp.danger,
                              ),
                              label: Text(
                                L.t('Delete User', 'حذف المستخدم'),
                                style: TextStyle(
                                  color: Hp.danger,
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                    // ── Payment History ──────────────────────────────────────────
                    SizedBox(height: 2.h),
                    _buildAdminPaymentHistory(p),
                    SizedBox(height: 1.h),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
