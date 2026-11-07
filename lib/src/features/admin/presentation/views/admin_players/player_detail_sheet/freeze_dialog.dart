part of '../../admin_players_view.dart';

extension _PlayerDetailSheetStateFreezeDialog on _PlayerDetailSheetState {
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
      _rebuild(() => _loading = true);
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
        if (mounted) _rebuild(() => _loading = false);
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
        _rebuild(() => _loading = true);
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
          if (mounted) _rebuild(() => _loading = false);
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
    _rebuild(() => _loading = true);
    try {
      await widget.adminRepo.updatePlayerStatus(
        gymId: widget.gymId,
        uid: widget.player.uid,
        isActive: newActive,
      );

      // ── إشعار للاعب ──────────────────────────────────────────────────────
      final adminUid = ref.read(authRepositoryProvider).currentUser?.uid ?? '';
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
      if (mounted) _rebuild(() => _loading = false);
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
    _rebuild(() => _loading = true);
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
      if (mounted) _rebuild(() => _loading = false);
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
    _rebuild(() => _loading = true);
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
      if (mounted) _rebuild(() => _loading = false);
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
}
