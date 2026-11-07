part of '../admin_finance_view.dart';

// ─── Add Expense Sheet ────────────────────────────────────────────────────────

class _AddExpenseSheet extends StatefulWidget {
  final String gymId;
  final String adminUid;
  final AdminRepository repo;
  final VoidCallback onAdded;

  const _AddExpenseSheet({
    required this.gymId,
    required this.adminUid,
    required this.repo,
    required this.onAdded,
  });

  @override
  State<_AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<_AddExpenseSheet> {
  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String _category = 'Salary';
  DateTime _date = DateTime.now();
  bool _saving = false;

  final _categories = [
    'Salary', 'Rent', 'Electricity', 'Maintenance', 'Equipment', 'Other'
  ];

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim());
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.t('Enter a valid amount', 'أدخل مبلغًا صحيحًا'))));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.repo.addExpense(
        gymId: widget.gymId,
        category: _category,
        description: _descCtrl.text.trim(),
        amount: amount,
        date: _date,
        addedByUid: widget.adminUid,
      );
      widget.onAdded();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Expense added')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (ctx, child) => Theme(data: ThemeData.light(), child: child!),
    );
    if (picked != null) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      // Bottom = keyboard height + Android nav-bar height + margin, so the
      // submit button always sits above the system buttons.
      padding: EdgeInsets.fromLTRB(
          5.w,
          2.h,
          5.w,
          MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.of(context).viewPadding.bottom +
              3.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 4,
                margin: EdgeInsets.only(bottom: 2.h),
                decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            Text(L.t('Add Expense', 'إضافة مصروف'),
                style: TextStyle(
                    color: Hp.ink,
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w800)),
            SizedBox(height: 3.h),
            Text(L.t('CATEGORY', 'الفئة'),
                style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.muted,
                    letterSpacing: 0.4)),
            SizedBox(height: 1.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: _categories.map((c) {
                final sel = _category == c;
                return GestureDetector(
                  onTap: () => setState(() => _category = c),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 4.5.w, vertical: 1.5.h),
                    decoration: BoxDecoration(
                      color: sel
                          ? Hp.orange
                          : Hp.fill,
                      borderRadius: BorderRadius.circular(5.w),
                      border: Border.all(
                          color: sel
                              ? Hp.orange
                              : Hp.line),
                    ),
                    child: Text(_AdminFinanceViewState._catLabel(c),
                        style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w700,
                            color: sel ? Hp.ink : Hp.muted)),
                  ),
                );
              }).toList(),
            ),
            SizedBox(height: 2.h),
            _field(_amountCtrl, L.t('Amount (JD)', 'المبلغ (دينار)'),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true)),
            SizedBox(height: 2.h),
            _field(_descCtrl, L.t('Description (optional)', 'الوصف (اختياري)')),
            SizedBox(height: 2.h),
            GestureDetector(
              onTap: _pickDate,
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(
                    horizontal: 4.w, vertical: 2.h),
                decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(2.5.w),
                ),
                child: Row(
                  children: [
                    AppGlyph(PhosphorIconsDuotone.calendarBlank,
                        color: Hp.muted, size: 18.sp),
                    SizedBox(width: 2.w),
                    Text(
                      DateFormat('MMM d, yyyy').format(_date),
                      style: TextStyle(
                          color: Hp.ink, fontSize: 16.sp),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: 4.h),
            SizedBox(
              width: double.infinity,
              height: 7.h,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.orange,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3.w)),
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const CircularProgressIndicator(color: Hp.ink)
                    : Text(L.t('Add Expense', 'إضافة مصروف'),
                        style: TextStyle(
                            color: Hp.ink,
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController ctrl, String label,
      {TextInputType keyboardType = TextInputType.text}) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      style: TextStyle(color: Hp.ink, fontSize: 16.sp),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Hp.muted, fontSize: 13.sp),
        filled: true,
        fillColor: Hp.fill,
        contentPadding:
            EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2.5.w),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

// ─── Add Payment Sheet ────────────────────────────────────────────────────────

class _AddPaymentSheet extends StatefulWidget {
  final UserModel player;
  final String gymId;
  final String adminUid;
  final AdminRepository repo;
  final VoidCallback onAdded;

  const _AddPaymentSheet({
    required this.player,
    required this.gymId,
    required this.adminUid,
    required this.repo,
    required this.onAdded,
  });

  @override
  State<_AddPaymentSheet> createState() => _AddPaymentSheetState();
}

class _AddPaymentSheetState extends State<_AddPaymentSheet> {
  final _amountCtrl = TextEditingController();
  String _paymentMethod = 'Cash';
  bool _saving = false;

  final _methods = ['Cash', 'Card', 'Transfer'];

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim());
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.t('Enter a valid amount', 'أدخل مبلغاً صحيحاً'))));
      return;
    }
    setState(() => _saving = true);
    try {
      final p = widget.player;
      await widget.repo.addPaymentRecord(
        playerUid: p.uid,
        gymId: widget.gymId,
        playerName: '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim(),
        amount: amount,
        planName: p.subscriptionPlan ?? 'Subscription',
        paymentMethod: _paymentMethod,
        registeredByUid: widget.adminUid,
        currentAmountPaid: p.amountPaid ?? 0.0,
        totalAmount: p.totalAmount ?? 0.0,
      );
      widget.onAdded();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(L.t('Payment recorded', 'تم تسجيل الدفعة'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(L.t('Error: $e', 'خطأ: $e'))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    final total = p.totalAmount ?? 0.0;
    final paid = p.amountPaid ?? 0.0;
    final remaining = p.amountRemaining ?? 0.0;

    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
      // Bottom = keyboard height + Android nav-bar height + margin, so the
      // submit button always sits above the system buttons.
      padding: EdgeInsets.fromLTRB(
          5.w,
          2.h,
          5.w,
          MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.of(context).viewPadding.bottom +
              3.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 4,
                margin: EdgeInsets.only(bottom: 2.h),
                decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            Text(L.t('Record a payment', 'تسجيل دفعة'),
                style: TextStyle(
                    color: Hp.ink,
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w800)),
            SizedBox(height: 0.5.h),
            Text(name.isEmpty ? p.email : name,
                style: TextStyle(color: Hp.muted, fontSize: 14.sp)),
            SizedBox(height: 2.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(2.5.w),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _statChip(L.t('Total', 'الإجمالي'), '${_money(total)} JD',
                      Hp.muted),
                  _statChip(L.t('Paid', 'المدفوع'), '${_money(paid)} JD',
                      Hp.good),
                  _statChip(L.t('Remaining', 'الباقي'), '${_money(remaining)} JD',
                      Hp.danger),
                ],
              ),
            ),
            SizedBox(height: 2.h),
            Text(L.t('Payment method', 'طريقة الدفع'),
                style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.muted,
                    letterSpacing: 0.4)),
            SizedBox(height: 1.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: _methods.map((m) {
                final sel = _paymentMethod == m;
                return GestureDetector(
                  onTap: () => setState(() => _paymentMethod = m),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 3.5.w, vertical: 1.h),
                    decoration: BoxDecoration(
                      color: sel
                          ? Hp.good
                          : Hp.fill,
                      borderRadius: BorderRadius.circular(5.w),
                      border: Border.all(
                          color: sel
                              ? Hp.good
                              : Hp.line),
                    ),
                    child: Text(
                        {
                          'Cash': L.t('Cash', 'كاش'),
                          'Card': L.t('Card', 'بطاقة'),
                          'Transfer': L.t('Transfer', 'حوالة'),
                        }[m] ?? m,
                        style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w700,
                            color: sel ? Hp.ink : Hp.muted)),
                  ),
                );
              }).toList(),
            ),
            SizedBox(height: 2.h),
            TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(color: Hp.ink, fontSize: 16.sp),
              decoration: InputDecoration(
                labelText: L.t('Amount (JD)', 'المبلغ (JD)'),
                labelStyle: TextStyle(color: Hp.muted, fontSize: 13.sp),
                filled: true,
                fillColor: Hp.fill,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2.5.w),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 3.h),
            SizedBox(
              width: double.infinity,
              height: 6.h,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.good,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3.w)),
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const CircularProgressIndicator(color: Hp.ink)
                    : Text(L.t('Record payment', 'تسجيل الدفعة'),
                        style: TextStyle(
                            color: Hp.ink,
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statChip(String label, String value, Color color) {
    return Column(
      children: [
        Text(value,
            style: TextStyle(
                color: color, fontSize: 16.sp, fontWeight: FontWeight.w800)),
        SizedBox(height: 0.3.h),
        Text(label,
            style: TextStyle(color: Hp.muted, fontSize: 13.sp)),
      ],
    );
  }
}

// ─── Data helpers ─────────────────────────────────────────────────────────────

class _MonthStat {
  final DateTime month;
  final double amount;
  const _MonthStat({required this.month, required this.amount});
}
