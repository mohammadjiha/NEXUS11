part of '../admin_players_view.dart';

// ─── Player Detail Sheet ──────────────────────────────────────────────────────

class _PlayerDetailSheet extends ConsumerStatefulWidget {
  final UserModel player;
  final String gymId;
  final AdminRepository adminRepo;
  final VoidCallback onRefresh;

  const _PlayerDetailSheet({
    required this.player,
    required this.gymId,
    required this.adminRepo,
    required this.onRefresh,
  });

  @override
  ConsumerState<_PlayerDetailSheet> createState() => _PlayerDetailSheetState();
}

class _PlayerDetailSheetState extends ConsumerState<_PlayerDetailSheet> {
  bool _loading = false;
  final _resetPwCtrl = TextEditingController();
  bool _savingPw = false;
  // Cached credentials fetch — created ONCE (not on every build). Recreating
  // the future inside build() reset the FutureBuilder to "waiting" on every
  // keystroke, rebuilding the password TextField from scratch and stealing its
  // focus, so nothing could be typed. Set to null to force a fresh fetch.
  Future<DocumentSnapshot<Map<String, dynamic>>>? _pwFuture;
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

  Future<void> _showFreezeDialog() async {
    final p = widget.player;
    if (p.isFrozen) {
      // Unfreeze
      final confirm = await _confirm(
        L.t('Unfreeze Subscription?', 'إلغاء تجميد الاشتراك؟'),
        L.t(
          'The player can use the app again. Freeze days not used come back off the end date (the freeze added them all when it started).',
          'اللاعب رح يرجع يقدر يستعمل التطبيق. أيام التجميد اللي ما استعملها بتنشال من نهاية الاشتراك (التجميد كان زادها كلها لما بلّش).',
        ),
      );
      if (!confirm) return;
      setState(() => _loading = true);
      try {
        await widget.adminRepo.unfreezePlayerSubscription(
          gymId: widget.gymId,
          playerUid: p.uid,
        );
        widget.onRefresh();
        if (mounted) Navigator.pop(context);
        _snack(L.t('Subscription unfrozen', 'تم إلغاء تجميد الاشتراك'));
      } catch (e) {
        _snack(e is StateError ? e.message : 'Error: $e');
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    } else {
      // Show freeze dialog
      int days = 7;
      String reason = 'travel';
      await showDialog(
        context: context,
        builder: (ctx) {
          return StatefulBuilder(
            builder: (ctx, setDlg) => AlertDialog(
              backgroundColor: Colors.white,
              title: Text(
                L.t('Freeze Subscription', 'تجميد الاشتراك'),
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L.t('Freeze duration (days):', 'مدة التجميد (أيام):'),
                    style: TextStyle(color: Hp.inkSoft, fontSize: 14.sp),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed: () =>
                            setDlg(() => days = (days - 1).clamp(1, 180)),
                        icon: AppGlyph(
                          PhosphorIconsDuotone.minusCircle,
                          color: Hp.inkSoft,
                          size: 28.sp,
                        ),
                      ),
                      Text(
                        '$days',
                        style: TextStyle(
                          color: Hp.ink,
                          fontSize: 40.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            setDlg(() => days = (days + 1).clamp(1, 180)),
                        icon: AppGlyph(
                          PhosphorIconsDuotone.plusCircle,
                          color: Hp.inkSoft,
                          size: 28.sp,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    L.t('Reason:', 'السبب:'),
                    style: TextStyle(color: Hp.inkSoft, fontSize: 14.sp),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: ['travel', 'injury', 'personal', 'other'].map((
                      r,
                    ) {
                      final labels = {
                        'travel': L.t('Travel', 'سفر'),
                        'injury': L.t('Injury', 'إصابة'),
                        'personal': L.t('Personal', 'ظرف شخصي'),
                        'other': L.t('Other', 'غير هيك'),
                      };
                      return GestureDetector(
                        onTap: () => setDlg(() => reason = r),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: reason == r
                                ? Hp.blue
                                : Hp.fill,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            L.t(r, labels[r] ?? r),
                            style: TextStyle(
                              color: reason == r ? Colors.white : Hp.ink,
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(
                    L.t('Cancel', 'إلغاء'),
                    style: TextStyle(color: Hp.muted, fontSize: 15.sp),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(
                    L.t('Freeze', 'تجميد'),
                    style: TextStyle(
                      color: Hp.blueText,
                      fontSize: 15.sp,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ).then((confirmed) async {
        if (confirmed != true) return;
        setState(() => _loading = true);
        try {
          await widget.adminRepo.freezePlayerSubscription(
            gymId: widget.gymId,
            playerUid: p.uid,
            freezeDays: days,
            reason: reason,
            currentSubscriptionEnd: p.subscriptionEnd ?? DateTime.now(),
          );
          widget.onRefresh();
          if (mounted) Navigator.pop(context);
          _snack(
            L.t(
              'Subscription frozen for $days day(s); end date extended',
              'تم تجميد الاشتراك لمدة $days يوم وتم تمديد تاريخ الانتهاء',
            ),
          );
        } catch (e) {
          _snack(e is StateError ? e.message : 'Error: $e');
        } finally {
          if (mounted) setState(() => _loading = false);
        }
      });
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          title,
          style: TextStyle(
            color: Hp.ink,
            fontSize: 15.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          body,
          style: TextStyle(color: Hp.inkSoft, fontSize: 12.5.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: const TextStyle(color: Hp.muted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              L.t('Confirm', 'تأكيد'),
              style: const TextStyle(color: Hp.orangeText),
            ),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  // ── Suspend / Reactivate ──────────────────────────────────────────────────────

  Future<void> _toggleStatus() async {
    final suspending = widget.player.isActive;
    final newActive = !suspending;
    setState(() => _loading = true);
    try {
      await widget.adminRepo.updatePlayerStatus(
        gymId: widget.gymId,
        uid: widget.player.uid,
        isActive: newActive,
      );

      // ── إشعار للاعب ──────────────────────────────────────────────────────
      final adminUid = FirebaseAuth.instance.currentUser?.uid ?? '';
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.player.uid)
          .collection('notifications')
          .add({
            'type': suspending ? 'account_suspended' : 'account_reactivated',
            'title': suspending
                ? L.t('Account Suspended', 'تم إيقاف الحساب')
                : L.t('Account Reactivated', 'تمت إعادة تفعيل الحساب'),
            'body': suspending
                ? L.t(
                    'Your gym account has been temporarily suspended. Please contact your gym admin for more information.',
                    'تم إيقاف حسابك بالنادي مؤقتًا. يرجى التواصل مع إدارة النادي لمزيد من المعلومات.',
                  )
                : L.t(
                    'Your gym account has been reactivated. Welcome back! 🎉',
                    'تمت إعادة تفعيل حسابك بالنادي. أهلاً بعودتك! 🎉',
                  ),
            'senderId': adminUid,
            'isRead': false,
            'createdAt': FieldValue.serverTimestamp(),
          });

      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _snack(
        newActive
            ? L.t('Player reactivated', 'تمت إعادة تفعيل اللاعب')
            : L.t('Player suspended', 'تم إيقاف اللاعب'),
      );
    } catch (e) {
      _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Assign Coach ──────────────────────────────────────────────────────────────

  Future<void> _showAssignCoach() async {
    final coachesAsync = ref.watch(adminCoachesProvider(widget.gymId));
    final coaches = coachesAsync.asData?.value ?? [];

    if (coaches.isEmpty) {
      _snack(L.t('No coaches found in this gym', 'لا يوجد كوتشات بهذا النادي'));
      return;
    }

    final selected = await showDialog<UserModel>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          L.t('Assign Coach', 'تعيين كوتش'),
          style: TextStyle(
            color: Hp.ink,
            fontSize: 18.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: coaches.length,
            itemBuilder: (_, i) {
              final c = coaches[i];
              final name = '${c.firstName ?? ''} ${c.lastName ?? ''}'.trim();
              return ListTile(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 2.w,
                  vertical: 0.5.h,
                ),
                leading: CircleAvatar(
                  radius: 5.w,
                  backgroundColor: Hp.fill,
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : '?',
                    style: TextStyle(
                      color: Hp.ink,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                title: Text(
                  name.isEmpty ? c.email : name,
                  style: TextStyle(color: Hp.ink, fontSize: 14.sp),
                ),
                subtitle: Text(
                  c.email,
                  style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
                ),
                onTap: () => Navigator.pop(ctx, c),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: const TextStyle(color: Hp.muted),
            ),
          ),
          if (widget.player.assignedCoachUid != null)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await widget.adminRepo.removeCoachFromPlayer(
                  playerUid: widget.player.uid,
                  gymId: widget.gymId,
                );
                widget.onRefresh();
                _snack(L.t('Coach removed', 'تمت إزالة الكوتش'));
              },
              child: Text(
                L.t('Remove Coach', 'إزالة الكوتش'),
                style: const TextStyle(color: Hp.danger),
              ),
            ),
        ],
      ),
    );

    if (selected == null) return;
    setState(() => _loading = true);
    try {
      final coachName = '${selected.firstName ?? ''} ${selected.lastName ?? ''}'
          .trim();
      await widget.adminRepo.assignCoachToPlayer(
        playerUid: widget.player.uid,
        coachUid: selected.uid,
        coachName: coachName,
        gymId: widget.gymId,
      );
      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _snack(L.t('Coach assigned', 'تم تعيين الكوتش'));
    } catch (e) {
      _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Edit Player (all fields) ──────────────────────────────────────────────────

  void _showEditPlayer(BuildContext context) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).viewPadding.bottom),
        child: AddPlayerForm(player: widget.player),
      ),
    );
  }

  // ── Renew Subscription ────────────────────────────────────────────────────────

  /// A NEW period: starts when the current one ends (or today, if it already
  /// has), with its own price and a 'renewal' payment for what is paid now.
  /// "Edit subscription" below changes the CURRENT period — renewing through
  /// it used to count the new money against the old total and record no
  /// payment, and a plan chip there started from the old start date.
  /// The same sheet the coach uses, so a renewal is the same from both.
  void _showRenewSubscription() {
    showModalBottomSheet(
      useSafeArea: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RenewSubscriptionSheet(player: widget.player),
    );
  }

  // ── Update Subscription ───────────────────────────────────────────────────────

  void _showUpdateSubscription() {
    final adminUid =
        ref.read(currentUserModelProvider).asData?.value?.uid ?? '';
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _UpdateSubscriptionSheet(
        player: widget.player,
        adminRepo: widget.adminRepo,
        gymId: widget.gymId,
        adminUid: adminUid,
        onUpdated: () {
          widget.onRefresh();
          Navigator.pop(context);
        },
      ),
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    _sheetMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(msg, style: TextStyle(fontSize: 15.sp)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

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
    return ScaffoldMessenger(
      key: _sheetMessengerKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.95,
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

  Widget _buildAdminPaymentHistory(UserModel player) {
    return _AdminPaymentHistorySection(
      player: player,
      adminRepo: widget.adminRepo,
    );
  }

  Future<void> _deletePlayer() async {
    final p = widget.player;
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          L.t('Delete User', 'حذف المستخدم'),
          style: TextStyle(
            color: Hp.danger,
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          L.t(
            'Permanently delete "${name.isEmpty ? p.email : name}"?\n\nThe player\'s data will be removed from the system and this cannot be undone.',
            'هل أنت متأكد من حذف "${name.isEmpty ? p.email : name}" نهائياً؟\n\nسيتم حذف بيانات اللاعب من النظام ولا يمكن التراجع عن هذا الإجراء.',
          ),
          style: TextStyle(color: Hp.inkSoft, fontSize: 12.5.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: const TextStyle(color: Hp.muted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              L.t('Delete permanently', 'حذف نهائياً'),
              style: const TextStyle(
                color: Hp.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _loading = true);
    try {
      // ── Credit refund calculation ─────────────────────────────────────
      final commissionPaid = (p.commissionPaid ?? 0.0);
      if (commissionPaid > 0 &&
          p.subscriptionStart != null &&
          p.subscriptionEnd != null) {
        final credit = CommissionService.calcDeleteCredit(
          commissionPaid: commissionPaid,
          subscriptionStart: p.subscriptionStart!,
          subscriptionEnd: p.subscriptionEnd!,
          deleteDate: DateTime.now(),
        );
        if (credit > 0) {
          await CommissionService.addCredit(
            amount: credit,
            reason: 'player_deleted:${p.uid}',
          );
        }
      }
      // ─────────────────────────────────────────────────────────────────
      await widget.adminRepo.deletePlayer(
        gymId: widget.gymId,
        playerUid: p.uid,
        playerEmail: p.email,
      );
      widget.onRefresh();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(L.t('${name.isEmpty ? p.email : name} deleted', 'تم حذف ${name.isEmpty ? p.email : name} بنجاح')),
            backgroundColor: Hp.danger,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(L.t('Error: $e', 'خطأ: $e'))));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _buildInfoGrid(
    UserModel p,
    bool isExpired,
    double realPaid,
    double realRemaining,
  ) {
    final rows = <MapEntry<String, String>>[
      MapEntry(
        L.t('Coach', 'الكوتش'),
        p.assignedCoachName?.trim().isNotEmpty ?? false
            ? p.assignedCoachName!
            : L.t('Unassigned', 'غير معيّن'),
      ),
      MapEntry(
        L.t('Plan', 'الخطة'),
        p.subscriptionPlan ?? L.t('None', 'لا يوجد'),
      ),
      MapEntry(
        L.t('Expires', 'ينتهي'),
        p.subscriptionEnd != null
            ? DateFormat('MMM d, yyyy').format(p.subscriptionEnd!)
            : '—',
      ),
      MapEntry(L.t('Paid', 'المدفوع'), '${realPaid.toStringAsFixed(0)} JD'),
      MapEntry(
        L.t('Remaining', 'المتبقي'),
        '${realRemaining.toStringAsFixed(0)} JD',
      ),
    ];
    return Column(
      children: rows
          .map(
            (e) => Padding(
              padding: EdgeInsets.symmetric(vertical: 0.8.h),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    e.key,
                    style: TextStyle(
                      color: Hp.muted,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    e.value,
                    style: TextStyle(
                      color: Hp.ink,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }

  // ── WhatsApp helper ─────────────────────────────────────────────────────────
  Future<void> _sendViaWhatsApp(
    BuildContext context,
    String phone,
    String message,
  ) async {
    try {
      final digits = phone.replaceAll(RegExp(r'\D'), '');
      final normalized = digits.startsWith('962')
          ? digits
          : '962${digits.replaceAll(RegExp(r'^0+'), '')}';
      final url = Uri(
        scheme: 'https',
        host: 'wa.me',
        path: '/$normalized',
        queryParameters: {'text': message},
      );
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      if (context.mounted) {
        _sheetMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              L.t("Couldn't open WhatsApp: $e", 'تعذّر فتح واتساب: $e'),
              style: TextStyle(fontSize: 15.sp),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ── Reset an existing player's password (and repair a bad login email) ───────
  Future<void> _resetPlayerPassword(BuildContext context, UserModel p) async {
    setState(() => _savingPw = true);
    // Fresh 8-char password.
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final seed = DateTime.now().microsecondsSinceEpoch;
    final newPw = List.generate(
      8,
      (i) => chars[(seed + i * 7919) % chars.length],
    ).join();
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('updatePlayerPassword')
          .call({
            'targetUid': p.uid,
            'newPassword': newPw,
            // Auto-generated placeholder — player must still set their own on
            // first login.
            'temporary': true,
          });
      final authEmail =
          (result.data as Map?)?['authEmail'] as String? ?? p.email;
      if (context.mounted) {
        _sheetMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              L.t('Reset done\nPassword: $newPw\nEmail: $authEmail', 'تم إعادة التعيين\nكلمة المرور: $newPw\nالإيميل: $authEmail'),
              style: TextStyle(fontSize: 15.sp, height: 1.5),
            ),
            duration: const Duration(seconds: 8),
            backgroundColor: Hp.good,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      widget.onRefresh();
      if (mounted) setState(() => _pwFuture = null); // refetch new password
    } catch (e) {
      if (context.mounted) {
        _sheetMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              L.t('Reset failed: $e', 'فشل إعادة التعيين: $e'),
              style: TextStyle(fontSize: 15.sp),
            ),
            backgroundColor: Hp.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingPw = false);
    }
  }

  // ── Password section — fetches users/{uid}/credentials/current on demand ──
  Widget _buildPasswordSection(BuildContext context, UserModel p) {
    // Create the fetch once and reuse it across rebuilds (see _pwFuture note).
    _pwFuture ??= FirebaseFirestore.instance
        .collection('users')
        .doc(p.uid)
        .collection('credentials')
        .doc('current')
        .get();
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: _pwFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final pw = snap.data?.data()?['password'] as String?;
        if (pw == null || pw.isEmpty) {
          return _buildNoPasswordCard(context, p);
        }
        return _buildPasswordCard(context, p, pw);
      },
    );
  }

  // ── Password card (has temporaryPassword) ────────────────────────────────────
  Widget _buildPasswordCard(BuildContext context, UserModel p, String pw) {
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    // authEmail = the real Firebase Auth email used for login
    // Falls back to p.email only if authEmail hasn't been saved yet
    final loginEmail = (p.authEmail != null && p.authEmail!.isNotEmpty)
        ? p.authEmail!
        : p.email;
    final msg =
        L.t('Hi $name 👋\nYour NEXUS app account details:\n📧 Email: $loginEmail\n🔑 Password: $pw', 'مرحباً $name 👋\n'
        'بيانات حسابك في تطبيق NEXUS:\n'
        '📧 الإيميل: $loginEmail\n'
        '🔑 كلمة المرور: $pw');

    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Hp.orange.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: Hp.orange.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppGlyph(
                PhosphorIconsDuotone.lock,
                color: Hp.orangeText,
                size: 16,
              ),
              SizedBox(width: 2.w),
              Text(
                L.t('Sign-in details', 'بيانات الدخول'),
                style: TextStyle(
                  color: Hp.orangeText,
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          // Email row — shows actual Firebase Auth login email
          Row(
            children: [
              AppGlyph(PhosphorIconsDuotone.envelope, color: Hp.muted, size: 16.sp),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  loginEmail,
                  style: TextStyle(color: Hp.inkSoft, fontSize: 15.sp),
                ),
              ),
            ],
          ),
          SizedBox(height: 0.8.h),
          // Password row
          Row(
            children: [
              AppGlyph(PhosphorIconsDuotone.key, color: Hp.muted, size: 16.sp),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  pw,
                  style: TextStyle(
                    color: Hp.ink,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          // ── Message preview ────────────────────────────────────────────
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(3.w),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(2.w),
              border: Border.all(color: Hp.line),
            ),
            child: Text(
              msg,
              style: TextStyle(
                color: Hp.inkSoft,
                fontSize: 14.sp,
                height: 1.6,
              ),
            ),
          ),
          SizedBox(height: 1.5.h),
          // Action buttons row
          Row(
            children: [
              // Copy button
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: msg));
                    _sheetMessengerKey.currentState?.showSnackBar(
                      SnackBar(
                        content: Text(
                          L.t('Message copied', 'تم نسخ الرسالة'),
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        duration: const Duration(seconds: 2),
                        backgroundColor: Colors.blueGrey[800],
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.2.h),
                    decoration: BoxDecoration(
                      color: Hp.fill,
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.copy,
                          color: Hp.inkSoft,
                          size: 16.sp,
                        ),
                        SizedBox(width: 1.5.w),
                        Text(
                          L.t('Copy', 'نسخ'),
                          style: TextStyle(
                            color: Hp.inkSoft,
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              // WhatsApp button
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    final phone = p.phone ?? '';
                    if (phone.isEmpty) {
                      _sheetMessengerKey.currentState?.showSnackBar(
                        SnackBar(
                          content: Text(
                            L.t('This player has no phone number', 'لا يوجد رقم هاتف لهذا اللاعب'),
                            style: TextStyle(fontSize: 15.sp),
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      return;
                    }
                    _sendViaWhatsApp(context, phone, msg);
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.2.h),
                    decoration: BoxDecoration(
                      color: const Color(0xFF25D366).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                      border: Border.all(
                        color: const Color(0xFF25D366).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.paperPlaneRight,
                          color: const Color(0xFF25D366),
                          size: 16.sp,
                        ),
                        SizedBox(width: 1.5.w),
                        Text(
                          L.t('WhatsApp', 'واتساب'),
                          style: TextStyle(
                            color: const Color(0xFF25D366),
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              // Reset password again (regenerates + repairs a bad login email).
              Expanded(
                child: GestureDetector(
                  onTap: _savingPw
                      ? null
                      : () => _resetPlayerPassword(context, p),
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.2.h),
                    decoration: BoxDecoration(
                      color: Hp.orange.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                      border: Border.all(
                        color: Hp.orange.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.lockOpen,
                          color: Hp.orangeText,
                          size: 16.sp,
                        ),
                        SizedBox(width: 1.5.w),
                        Text(
                          L.t('Reset', 'إعادة تعيين'),
                          style: TextStyle(
                            color: Hp.orangeText,
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── No password card (old data / no temporaryPassword saved) ─────────────────
  Widget _buildNoPasswordCard(BuildContext context, UserModel p) {
    return StatefulBuilder(
      builder: (ctx, setSt) {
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
              // Header
              Row(
                children: [
                  AppGlyph(
                    PhosphorIconsDuotone.lockOpen,
                    color: Hp.muted,
                    size: 20.sp,
                  ),
                  SizedBox(width: 2.w),
                  Text(
                    L.t('Password not saved', 'كلمة المرور غير محفوظة'),
                    style: TextStyle(
                      color: Hp.muted,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.5.h),
              // Option 1: Send reset email
              GestureDetector(
                onTap: () async {
                  try {
                    await FirebaseAuth.instance.sendPasswordResetEmail(
                      email: p.email,
                    );
                    if (ctx.mounted) {
                      _sheetMessengerKey.currentState?.showSnackBar(
                        SnackBar(
                          content: Text(
                            L.t('Reset link sent to ${p.email}', 'تم إرسال رابط إعادة التعيين إلى ${p.email}'),
                            style: TextStyle(fontSize: 15.sp),
                          ),
                          backgroundColor: Hp.good,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      _sheetMessengerKey.currentState?.showSnackBar(
                        SnackBar(
                          content: Text(
                            L.t('Error: $e', 'خطأ: $e'),
                            style: TextStyle(fontSize: 15.sp),
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  }
                },
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(vertical: 1.6.h),
                  decoration: BoxDecoration(
                    color: Hp.blue.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(2.w),
                    border: Border.all(
                      color: Hp.blue.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppGlyph(
                        PhosphorIconsDuotone.envelope,
                        color: Hp.blueText,
                        size: 18.sp,
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        L.t('Email a reset link', 'إرسال رابط إعادة تعيين للإيميل'),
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
              SizedBox(height: 1.5.h),
              // Divider with OR
              Row(
                children: [
                  const Expanded(child: Divider(color: Hp.line)),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 3.w),
                    child: Text(
                      L.t('or', 'أو'),
                      style: TextStyle(color: Hp.muted, fontSize: 14.sp),
                    ),
                  ),
                  const Expanded(child: Divider(color: Hp.line)),
                ],
              ),
              SizedBox(height: 1.5.h),
              // Option 2: Set manual password
              TextField(
                controller: _resetPwCtrl,
                style: TextStyle(color: Hp.ink, fontSize: 14.sp),
                decoration: InputDecoration(
                  hintText: L.t('Type a new password (it becomes the real password)', 'اكتب كلمة مرور جديدة (تصير كلمة المرور الفعلية)'),
                  hintStyle: TextStyle(color: Hp.muted, fontSize: 13.sp),
                  filled: true,
                  fillColor: Hp.fill,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 1.2.h,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2.w),
                    borderSide: const BorderSide(color: Hp.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2.w),
                    borderSide: const BorderSide(color: Hp.line),
                  ),
                ),
              ),
              SizedBox(height: 1.h),
              GestureDetector(
                onTap: _savingPw
                    ? null
                    : () async {
                        final newPw = _resetPwCtrl.text.trim();
                        if (newPw.length < 6) {
                          _sheetMessengerKey.currentState?.showSnackBar(
                            SnackBar(
                              content: Text(
                                L.t('The password must be at least 6 characters', 'كلمة المرور يجب أن تكون 6 أحرف على الأقل'),
                                style: TextStyle(fontSize: 15.sp),
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          return;
                        }
                        setSt(() => _savingPw = true);
                        try {
                          // Call Cloud Function — only Admin SDK can change
                          // another user's Firebase Auth password.
                          // The function also saves authEmail to Firestore.
                          final result =
                              await FirebaseFunctions.instanceFor(
                                region: 'us-central1',
                              ).httpsCallable('updatePlayerPassword').call({
                                'targetUid': p.uid,
                                'newPassword': newPw,
                                // Admin deliberately chose this exact password — it
                                // should just work at login, no forced follow-up
                                // change that would silently overwrite it.
                                'temporary': false,
                              });

                          // authEmail returned from function = the real login email
                          final returnedAuthEmail =
                              (result.data
                                      as Map<String, dynamic>?)?['authEmail']
                                  as String?;

                          if (ctx.mounted) {
                            final displayEmail = returnedAuthEmail ?? p.email;
                            _sheetMessengerKey.currentState?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  L.t('Password changed\nSign-in email: $displayEmail', 'تم تغيير كلمة المرور\nالإيميل للدخول: $displayEmail'),
                                  style: TextStyle(
                                    fontSize: 15.sp,
                                    height: 1.5,
                                  ),
                                ),
                                duration: const Duration(seconds: 6),
                                backgroundColor: Hp.good,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                          // Trigger list refresh so password card shows updated authEmail
                          widget.onRefresh();
                          _resetPwCtrl.clear();
                          if (mounted) {
                            setState(() => _pwFuture = null); // show new password
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            _sheetMessengerKey.currentState?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  L.t("Couldn't change the password: $e", 'فشل تغيير كلمة المرور: $e'),
                                  style: TextStyle(fontSize: 15.sp),
                                ),
                                backgroundColor: Hp.danger,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        } finally {
                          setSt(() => _savingPw = false);
                        }
                      },
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(vertical: 1.3.h),
                  decoration: BoxDecoration(
                    color: Hp.good.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.w),
                    border: Border.all(
                      color: Hp.good.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_savingPw)
                        SizedBox(
                          width: 18.sp,
                          height: 18.sp,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Hp.goodText,
                          ),
                        )
                      else
                        AppGlyph(
                          PhosphorIconsDuotone.floppyDisk,
                          color: Hp.goodText,
                          size: 18.sp,
                        ),
                      SizedBox(width: 2.w),
                      Text(
                        _savingPw ? L.t('Saving...', 'جار الحفظ...') : L.t('Save and show on the card', 'حفظ وعرض في البطاقة'),
                        style: TextStyle(
                          color: Hp.goodText,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _actionBtn({
    required DuoIcon icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 2.h),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            AppGlyph(icon, color: color, size: 18.sp),
            SizedBox(height: 0.6.h),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
