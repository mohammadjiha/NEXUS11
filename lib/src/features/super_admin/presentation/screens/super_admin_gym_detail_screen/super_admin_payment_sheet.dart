part of '../super_admin_gym_detail_screen.dart';

class _SuperAdminPaymentSheet extends ConsumerWidget {
  final String uid;
  final String displayName;
  final double totalAmount;

  const _SuperAdminPaymentSheet({
    required this.uid,
    required this.displayName,
    this.totalAmount = 0.0,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paymentsAsync = ref.watch(_saPlayerPaymentsProvider(uid));
    final adminRepo = ref.watch(adminRepositoryProvider);
    // Live stored totals — kept current by every add/delete/edit from any role.
    final liveDoc = ref.watch(_saPlayerDocProvider(uid)).asData?.value ??
        const <String, dynamic>{};
    final storedPaid = (liveDoc['amountPaid'] as num?)?.toDouble();
    final storedRemaining = (liveDoc['amountRemaining'] as num?)?.toDouble();
    final storedTotal = (liveDoc['totalAmount'] as num?)?.toDouble();

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      builder: (_, scrollCtrl) => Container(
        decoration: BoxDecoration(
          color: Hp.ink,
          borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
        ),
        child: Column(
          children: [
            // Handle
            Container(
              width: 12.w,
              height: 4,
              margin: EdgeInsets.symmetric(vertical: 2.h),
              decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(10)),
            ),
            // Title + Edit Sub button
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 5.w),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long_rounded,
                      color: Hp.warn, size: 20),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(L.t("$displayName's payment history", 'سجل مدفوعات $displayName'),
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w800)),
                  ),
                  GestureDetector(
                    onTap: () => showModalBottomSheet<void>(useSafeArea: true, 
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (_) => _SuperAdminEditSubSheet(
                        uid: uid,
                        displayName: displayName,
                      ),
                    ),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: 3.w, vertical: 0.8.h),
                      decoration: BoxDecoration(
                        color: const Color(0xFF5BA8FF).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(2.w),
                        border: Border.all(
                            color: const Color(0xFF5BA8FF).withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit_rounded,
                              color: const Color(0xFF5BA8FF), size: 12.sp),
                          SizedBox(width: 1.w),
                          Text(L.t('Edit', 'تعديل'),
                              style: TextStyle(
                                  color: const Color(0xFF5BA8FF),
                                  fontSize: 10.sp,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 1.5.h),
            Divider(color: Colors.white.withValues(alpha: 0.08)),
            // List
            Expanded(
              child: paymentsAsync.when(
                loading: () => const SkeletonListPage(),
                error: (e, _) => Center(
                    child: Text('error_with_detail'.trP(context, {'e': e}),
                        style: const TextStyle(color: Colors.red))),
                data: (payments) {
                  if (payments.isEmpty) {
                    return Center(
                      child: Text(L.t('No payment history', 'لا يوجد سجل مدفوعات'),
                          style: TextStyle(
                              color: Colors.white38, fontSize: 12.sp)),
                    );
                  }

                  // Totals from the player's STORED fields (live) so edits and
                  // deletions from any role reflect here; fall back to summing
                  // records only if the stored value is missing.
                  final double recordSum =
                      payments.fold<double>(0.0, (s, p) => s + p.amount);
                  final double totalPaid = storedPaid ?? recordSum;
                  final double effectiveTotal =
                      (storedTotal ?? totalAmount) > 0
                          ? (storedTotal ?? totalAmount)
                          : totalPaid;
                  final double remaining =
                      (storedRemaining ?? (effectiveTotal - totalPaid))
                          .clamp(0.0, double.infinity);

                  return Column(
                    children: [
                      // ── Summary banner ────────────────────────────────
                      Padding(
                        padding: EdgeInsets.fromLTRB(5.w, 0, 5.w, 1.5.h),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: 4.w, vertical: 1.5.h),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(3.w),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: 0.1)),
                          ),
                          child: Row(
                            children: [
                              Expanded(child: _chip(L.t('Total', 'الإجمالي'), effectiveTotal, Colors.white70)),
                              _vLine(),
                              Expanded(child: _chip(L.t('Paid', 'المدفوع'), totalPaid, Hp.good)),
                              _vLine(),
                              Expanded(child: _chip(L.t('Remaining', 'المتبقي'), remaining,
                                  remaining > 0 ? Hp.warn : Hp.good)),
                            ],
                          ),
                        ),
                      ),
                      // ── Records ───────────────────────────────────────
                      Expanded(
                        child: ListView.builder(
                          controller: scrollCtrl,
                          padding: EdgeInsets.symmetric(
                              horizontal: 5.w, vertical: 1.h),
                          itemCount: payments.length,
                          itemBuilder: (_, i) {
                            final p = payments[i];
                            return Container(
                        margin: EdgeInsets.only(bottom: 1.5.h),
                        padding: EdgeInsets.symmetric(
                            horizontal: 4.w, vertical: 2.h),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(3.w),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.credit_card_rounded,
                                color: Hp.warn, size: 18),
                            SizedBox(width: 3.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p.planName,
                                      style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 12.sp,
                                          fontWeight: FontWeight.w700)),
                                  SizedBox(height: 0.3.h),
                                  Text(
                                    '${DateFormat('MMM dd, yyyy').format(p.date)}  •  ${p.paymentMethod}',
                                    style: TextStyle(
                                        color: Colors.white54,
                                        fontSize: 9.sp),
                                  ),
                                ],
                              ),
                            ),
                            Text('+${p.amount.toStringAsFixed(0)} JD',
                                style: TextStyle(
                                    color: Hp.good,
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w800)),
                            SizedBox(width: 2.w),
                            GestureDetector(
                              onTap: () async {
                                final confirmed =
                                    await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    backgroundColor:
                                        Hp.ink,
                                    title: Text(L.t('Delete record', 'حذف السجل'),
                                        style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 14.sp)),
                                    content: Text(L.t('Delete this record?', 'هل تريد حذف هذا السجل؟'),
                                        style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12.sp)),
                                    actions: [
                                      TextButton(
                                          onPressed: () => Navigator.pop(
                                              ctx, false),
                                          child: Text(L.t('Cancel', 'إلغاء'),
                                              style: const TextStyle(
                                                  color: Colors.white54))),
                                      TextButton(
                                          onPressed: () => Navigator.pop(
                                              ctx, true),
                                          child: Text(L.t('Delete', 'حذف'),
                                              style: const TextStyle(
                                                  color:
                                                      Hp.danger))),
                                    ],
                                  ),
                                );
                                if (confirmed ?? false) {
                                  await adminRepo.deletePaymentRecord(
                                      uid, p.id);
                                }
                              },
                              child: Icon(Icons.delete_outline_rounded,
                                  color: Colors.red.shade400, size: 18.sp),
                            ),
                          ],
                        ),
                      );
                    },
                  ),    // ListView.builder
                  ),    // Expanded
                ],
              );        // Column
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, double value, Color valueColor) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: TextStyle(color: Colors.white54, fontSize: 9.sp)),
        SizedBox(height: 0.4.h),
        Text('${value.toStringAsFixed(0)} JD',
            style: TextStyle(
                color: valueColor,
                fontSize: 13.sp,
                fontWeight: FontWeight.w800)),
      ],
    );
  }

  Widget _vLine() => Container(
        width: 1,
        height: 4.h,
        color: Colors.white.withValues(alpha: 0.12),
      );
}

// ── Super Admin Edit Subscription Sheet ──────────────────────────────────────

class _SuperAdminEditSubSheet extends ConsumerStatefulWidget {
  final String uid;
  final String displayName;

  const _SuperAdminEditSubSheet({
    required this.uid,
    required this.displayName,
  });

  @override
  ConsumerState<_SuperAdminEditSubSheet> createState() =>
      _SuperAdminEditSubSheetState();
}

class _SuperAdminEditSubSheetState
    extends ConsumerState<_SuperAdminEditSubSheet> {
  late DateTime _startDate;
  late DateTime _endDate;
  double _totalAmount = 0;
  double _amountPaid  = 0;
  String _paymentMethod = 'cash';
  String _planName = '';
  bool _saving = false;
  String _error = '';

  final _totalCtrl = TextEditingController();
  final _paidCtrl  = TextEditingController();
  final _planCtrl  = TextEditingController();

  static const _methods = ['cash', 'visa', 'bank_transfer', 'cliq', 'wallet'];

  @override
  void initState() {
    super.initState();
    _startDate = DateTime.now();
    _endDate   = DateTime.now().add(const Duration(days: 30));
    // Load current subscription data from Firestore
    _loadPlayerData();
  }

  Future<void> _loadPlayerData() async {
    try {
      final data = await ProviderScope.containerOf(context, listen: false)
          .read(superAdminRepositoryProvider)
          .getUser(widget.uid);
      if (data == null || !mounted) return;
      setState(() {
        final startTs = data['subscriptionStart'] as Timestamp?;
        final endTs   = data['subscriptionEnd']   as Timestamp?;
        _startDate     = startTs?.toDate() ?? DateTime.now();
        _endDate       = endTs?.toDate()   ?? _startDate.add(const Duration(days: 30));
        _totalAmount   = (data['totalAmount']  as num?)?.toDouble() ?? 0;
        _amountPaid    = (data['amountPaid']   as num?)?.toDouble() ?? 0;
        _planName      = data['subscriptionPlan'] as String? ?? '';
        final method   = data['paymentMethod']  as String? ?? 'cash';
        _paymentMethod = _methods.contains(method) ? method : 'cash';
        if (_totalAmount > 0) _totalCtrl.text = _totalAmount.toStringAsFixed(0);
        if (_amountPaid  > 0) _paidCtrl.text  = _amountPaid.toStringAsFixed(0);
        _planCtrl.text = _planName;
      });
    } catch (e, st) {
      reportSilentError(e, st, 'superAdmin.gymDetail.loadPlayer');
    }
  }

  @override
  void dispose() {
    _totalCtrl.dispose();
    _paidCtrl.dispose();
    _planCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool isStart) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _startDate : _endDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
      } else {
        _endDate = picked;
      }
    });
  }

  Future<void> _save() async {
    final total = double.tryParse(_totalCtrl.text) ?? 0;
    final paid  = double.tryParse(_paidCtrl.text)  ?? 0;
    final plan  = _planCtrl.text.trim().isNotEmpty ? _planCtrl.text.trim() : 'مخصص';
    if (total < 0 || paid < 0) {
      setState(() => _error = L.t("The amount can't be negative", 'المبلغ لا يمكن أن يكون سالباً'));
      return;
    }
    if (!_endDate.isAfter(_startDate)) {
      setState(() => _error = L.t('The end date must be after the start date', 'تاريخ الانتهاء يجب أن يكون بعد تاريخ البداية'));
      return;
    }
    setState(() { _saving = true; _error = ''; });
    try {
      await ref.read(adminRepositoryProvider).updatePlayerSubscription(
        playerUid:       widget.uid,
        plan:            plan,
        startDate:       _startDate,
        endDate:         _endDate,
        totalAmount:     total,
        amountPaid:      paid,
        paymentMethod:   _paymentMethod,
        // No gymId passed → no payment record even if delta > 0
        // To enable payment records from SA, pass gymId here
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.t('Subscription updated ✅', 'تم تعديل الاشتراك ✅'))),
      );
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _dateTile(String label, DateTime date, bool isStart) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label,
          style: TextStyle(color: Colors.white70, fontSize: 12.sp)),
      subtitle: Text(
        '${date.year}/${date.month.toString().padLeft(2,'0')}/${date.day.toString().padLeft(2,'0')}',
        style: TextStyle(color: Colors.white, fontSize: 14.sp, fontWeight: FontWeight.w700),
      ),
      trailing: Icon(Icons.calendar_today_rounded,
          color: Hp.warn, size: 16.sp),
      onTap: () => _pickDate(isStart),
    );
  }

  @override
  Widget build(BuildContext context) {
    final remaining = (_totalAmount - _amountPaid).clamp(0.0, double.infinity);
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.of(context).viewPadding.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        decoration: BoxDecoration(
          color: Hp.ink,
          borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
        ),
        child: Column(
          children: [
            Container(
              width: 12.w, height: 4,
              margin: EdgeInsets.symmetric(vertical: 2.h),
              decoration: BoxDecoration(
                  color: Colors.white24, borderRadius: BorderRadius.circular(10)),
            ),
            Expanded(child: SingleChildScrollView(child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 5.w),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.edit_rounded, color: Color(0xFF5BA8FF), size: 18),
                  SizedBox(width: 2.w),
                  Text(L.t("Edit ${widget.displayName}'s subscription", 'تعديل اشتراك ${widget.displayName}'),
                      style: TextStyle(color: Colors.white, fontSize: 13.sp, fontWeight: FontWeight.w800)),
                ]),
                SizedBox(height: 2.h),
                Divider(color: Colors.white.withValues(alpha: 0.08)),

                // Plan name
                TextField(
                  controller: _planCtrl,
                  style: TextStyle(color: Colors.white, fontSize: 13.sp),
                  decoration: InputDecoration(
                    labelText: L.t('Plan name', 'اسم الخطة'),
                    labelStyle: const TextStyle(color: Colors.white54),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.w),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.w),
                      borderSide: const BorderSide(color: Color(0xFF5BA8FF)),
                    ),
                  ),
                  onChanged: (v) => _planName = v,
                ),
                SizedBox(height: 1.5.h),

                // Dates
                _dateTile(L.t('Start date', 'تاريخ البداية'), _startDate, true),
                Divider(color: Colors.white.withValues(alpha: 0.06)),
                _dateTile(L.t('End date', 'تاريخ الانتهاء'), _endDate, false),
                Divider(color: Colors.white.withValues(alpha: 0.06)),

                SizedBox(height: 1.h),

                // Total
                TextField(
                  controller: _totalCtrl,
                  keyboardType: TextInputType.number,
                  style: TextStyle(color: Colors.white, fontSize: 13.sp),
                  decoration: InputDecoration(
                    labelText: L.t('Total amount (JD)', 'المبلغ الإجمالي (JD)'),
                    labelStyle: const TextStyle(color: Colors.white54),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.w),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.w),
                      borderSide: const BorderSide(color: Color(0xFF5BA8FF)),
                    ),
                  ),
                  onChanged: (v) => setState(() => _totalAmount = double.tryParse(v) ?? 0),
                ),
                SizedBox(height: 1.5.h),

                // Paid
                TextField(
                  controller: _paidCtrl,
                  keyboardType: TextInputType.number,
                  style: TextStyle(color: Colors.white, fontSize: 13.sp),
                  decoration: InputDecoration(
                    labelText: L.t('Amount paid (JD)', 'المبلغ المدفوع (JD)'),
                    labelStyle: const TextStyle(color: Colors.white54),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.w),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.w),
                      borderSide: const BorderSide(color: Color(0xFF5BA8FF)),
                    ),
                  ),
                  onChanged: (v) => setState(() => _amountPaid = double.tryParse(v) ?? 0),
                ),
                SizedBox(height: 1.h),

                // Remaining pill
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(2.w),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(L.t('Remaining', 'المتبقي'), style: TextStyle(color: Colors.white54, fontSize: 12.sp)),
                      Text('${remaining.toStringAsFixed(0)} JD',
                          style: TextStyle(
                              color: remaining > 0 ? Colors.orange : Hp.good,
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                SizedBox(height: 1.5.h),

                // Payment method
                Row(children: [
                  Text(L.t('Payment method:', 'طريقة الدفع:'), style: TextStyle(color: Colors.white70, fontSize: 12.sp)),
                  SizedBox(width: 3.w),
                  DropdownButton<String>(
                    value: _paymentMethod,
                    dropdownColor: const Color(0xFF2C2C2E),
                    style: TextStyle(color: Colors.white, fontSize: 12.sp),
                    items: _methods.map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
                    onChanged: (v) { if (v != null) setState(() => _paymentMethod = v); },
                  ),
                ]),

                if (_error.isNotEmpty) ...[
                  SizedBox(height: 1.h),
                  Text(_error, style: const TextStyle(color: Hp.danger)),
                ],
                SizedBox(height: 3.h),

                SizedBox(
                  width: double.infinity,
                  height: 6.h,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF5BA8FF),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w)),
                    ),
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const CircularProgressIndicator(color: Colors.white, strokeWidth: 2)
                        : Text(L.t('Save changes', 'حفظ التعديلات'),
                            style: TextStyle(color: Colors.white, fontSize: 14.sp, fontWeight: FontWeight.w700)),
                  ),
                ),
                SizedBox(height: 2.h),
              ]),
            ))),
          ],
        ),
      ),
    );
  }
}

// ── Helpers ───────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  final String icon;
  final String message;
  const _EmptyState({required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 2.h),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(icon, style: TextStyle(fontSize: 28.sp)),
            SizedBox(height: 1.h),
            Text(message,
                style:
                    TextStyle(color: Colors.white38, fontSize: 11.sp)),
          ],
        ),
      ),
    );
  }
}

class _ErrorTile extends StatelessWidget {
  final String message;
  const _ErrorTile(this.message);

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(vertical: 1.h),
        child: Text(L.t('Error: $message', 'خطأ: $message'),
            style: TextStyle(color: Colors.red, fontSize: 10.sp)),
      );
}
