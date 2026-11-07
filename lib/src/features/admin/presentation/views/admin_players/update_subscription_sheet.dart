part of '../admin_players_view.dart';

// ─── Update Subscription Sheet ────────────────────────────────────────────────

class _UpdateSubscriptionSheet extends ConsumerStatefulWidget {
  final UserModel player;
  final AdminRepository adminRepo;
  final VoidCallback onUpdated;
  final String gymId;
  final String adminUid;

  const _UpdateSubscriptionSheet({
    required this.player,
    required this.adminRepo,
    required this.onUpdated,
    required this.gymId,
    required this.adminUid,
  });

  @override
  ConsumerState<_UpdateSubscriptionSheet> createState() =>
      _UpdateSubscriptionSheetState();
}

class _UpdateSubscriptionSheetState
    extends ConsumerState<_UpdateSubscriptionSheet> {
  late DateTime _startDate;
  DateTime? _endDate;

  // Plan state — chips loaded from Firestore
  Map<String, dynamic>? _selectedPlan;
  bool _useCustomPlan = false;
  String _initialPlanName = ''; // stored plan name from player
  bool _autoSelectDone = false; // so we only auto-select once

  String _paymentMethod = 'cash';
  final _totalCtrl = TextEditingController();
  final _paidCtrl = TextEditingController();
  final _customPlanCtrl = TextEditingController();
  bool _saving = false;
  String _errorText = ''; // inline error — shown inside the sheet

  static const _methodOptions = [
    'cash',
    'visa',
    'bank_transfer',
    'cliq',
    'wallet',
  ];

  @override
  void initState() {
    super.initState();
    final p = widget.player;
    // Edit mode: pre-fill CURRENT start/end dates (not next period)
    _startDate = p.subscriptionStart ?? DateTime.now();
    _endDate = p.subscriptionEnd;
    _initialPlanName = p.subscriptionPlan ?? '';
    final storedMethod = p.paymentMethod ?? '';
    _paymentMethod = _methodOptions.contains(storedMethod)
        ? storedMethod
        : 'cash';
    // Only show non-zero values; leave blank so user can type fresh if 0
    if ((p.totalAmount ?? 0) > 0) {
      _totalCtrl.text = p.totalAmount!.toStringAsFixed(0);
    }
    if ((p.amountPaid ?? 0) > 0) {
      _paidCtrl.text = p.amountPaid!.toStringAsFixed(0);
    }
  }

  @override
  void dispose() {
    _totalCtrl.dispose();
    _paidCtrl.dispose();
    _customPlanCtrl.dispose();
    super.dispose();
  }

  // Same sum the save uses (amountDue): the player's discount comes off.
  double get _remaining =>
      ((double.tryParse(_totalCtrl.text) ?? 0) -
              (widget.player.discountAmount ?? 0) -
              (double.tryParse(_paidCtrl.text) ?? 0))
          .clamp(0.0, double.infinity);

  void _recalcEndDate() {
    if (_selectedPlan != null && !_useCustomPlan) {
      final days = _selectedPlan!['durationDays'] as int? ?? 30;
      setState(() => _endDate = _startDate.add(Duration(days: days)));
    }
  }

  Future<void> _save() async {
    // Resolve plan name:
    // 1. Custom chip → text field value
    // 2. Chip selected → chip's name
    // 3. Neither → fall back to whatever was stored on the player (_initialPlanName)
    // 4. Still empty → default to "مخصص" so save is never blocked by plan
    final planName = _useCustomPlan
        ? (_customPlanCtrl.text.trim().isNotEmpty
              ? _customPlanCtrl.text.trim()
              : _initialPlanName)
        : (_selectedPlan?['name'] as String? ??
              (_initialPlanName.isNotEmpty ? _initialPlanName : 'مخصص'));

    final effectiveEnd =
        _endDate ??
        DateTime(
          DateTime.now().year,
          DateTime.now().month + 1,
          DateTime.now().day,
        );
    final total = double.tryParse(_totalCtrl.text) ?? 0;
    final paid = double.tryParse(_paidCtrl.text) ?? 0;
    if (total < 0 || paid < 0) {
      setState(() => _errorText = L.t("The amount can't be negative", 'المبلغ لا يمكن أن يكون سالباً'));
      return;
    }
    setState(() {
      _saving = true;
      _errorText = '';
    });

    // ── Commission payment ────────────────────────────────────────────────
    final months = (effectiveEnd.difference(_startDate).inDays / 30)
        .round()
        .clamp(1, 120);
    final monthlyPrice = months > 0 ? total / months : total;
    final playerNameForCommission =
        '${widget.player.firstName ?? ''} ${widget.player.lastName ?? ''}'
            .trim();
    if (!mounted) return;
    final commissionPaid = await showCommissionPaymentDialog(
      context: context,
      monthlyPrice: monthlyPrice,
      months: months,
      gymId: widget.gymId,
      playerName: playerNameForCommission,
      operationType: 'edit_subscription',
    );
    if (!commissionPaid) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    // ─────────────────────────────────────────────────────────────────────

    try {
      final playerName =
          '${widget.player.firstName ?? ''} ${widget.player.lastName ?? ''}'
              .trim();
      await widget.adminRepo.updatePlayerSubscription(
        playerUid: widget.player.uid,
        plan: planName,
        startDate: _startDate,
        endDate: effectiveEnd,
        totalAmount: total,
        amountPaid: paid,
        paymentMethod: _paymentMethod,
        gymId: widget.gymId,
        playerName: playerName.isEmpty ? widget.player.email : playerName,
        registeredByUid: widget.adminUid,
      );
      widget.onUpdated();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = '$e'.replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ── Plan chip picker ───────────────────────────────────────────────────────
  Widget _buildPlanPicker() {
    final plansAsync = ref.watch(subscriptionPlansProvider(widget.gymId));
    final plans = plansAsync.asData?.value ?? [];

    // Once plans load, auto-select the chip matching the player's existing plan
    if (!_autoSelectDone && plans.isNotEmpty) {
      _autoSelectDone = true;
      if (_initialPlanName.isNotEmpty) {
        Map<String, dynamic>? match;
        for (final p in plans) {
          if ((p['name'] as String?) == _initialPlanName) {
            match = p;
            break;
          }
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (match != null) {
            final days = match['durationDays'] as int? ?? 30;
            final price = (match['price'] as num?)?.toDouble() ?? 0.0;
            setState(() {
              _selectedPlan = match;
              _useCustomPlan = false;
              _endDate = _startDate.add(Duration(days: days));
              if (price > 0 && _totalCtrl.text.isEmpty) {
                _totalCtrl.text = price.toStringAsFixed(0);
              }
            });
          } else {
            // Stored plan name not found in gym's plans → fall to custom
            setState(() {
              _useCustomPlan = true;
              _customPlanCtrl.text = _initialPlanName;
            });
          }
        });
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Plan chips
        Wrap(
          spacing: 2.w,
          runSpacing: 1.h,
          children: [
            ...plans.map((plan) {
              final isSelected =
                  !_useCustomPlan &&
                  _selectedPlan != null &&
                  _selectedPlan!['id'] == plan['id'];
              final name = plan['name'] as String? ?? '';
              final days = plan['durationDays'] as int? ?? 30;
              final price = (plan['price'] as num?)?.toDouble() ?? 0.0;
              return GestureDetector(
                onTap: () => setState(() {
                  _selectedPlan = plan;
                  _useCustomPlan = false;
                  _totalCtrl.text = price.toStringAsFixed(0);
                  _endDate = _startDate.add(Duration(days: days));
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Hp.orange
                        : Hp.fill,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected
                          ? Hp.orange
                          : Hp.line,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          color: Hp.ink,
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        L.t('$days days · ${price.toStringAsFixed(0)} JD', '$days يوم · ${price.toStringAsFixed(0)} JD'),
                        style: TextStyle(
                          color: isSelected ? Hp.inkSoft : Hp.muted,
                          fontSize: 11.5.sp,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
            // Custom chip
            GestureDetector(
              onTap: () => setState(() {
                _useCustomPlan = true;
                _selectedPlan = null;
                if (_customPlanCtrl.text.isEmpty) {
                  _customPlanCtrl.text = _initialPlanName;
                }
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                decoration: BoxDecoration(
                  color: _useCustomPlan
                      ? Hp.line
                      : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _useCustomPlan
                        ? Hp.line
                        : Hp.line,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppGlyph(
                      PhosphorIconsDuotone.pencilSimple,
                      color: _useCustomPlan ? Hp.ink : Hp.muted,
                      size: 12.sp,
                    ),
                    SizedBox(width: 1.w),
                    Text(
                      L.t('Custom', 'مخصص'),
                      style: TextStyle(
                        color: _useCustomPlan ? Hp.ink : Hp.muted,
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        if (plansAsync.isLoading) ...[
          SizedBox(height: 1.h),
          const Center(
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                color: Hp.orangeText,
                strokeWidth: 2,
              ),
            ),
          ),
        ],

        // Custom plan name text field
        if (_useCustomPlan) ...[
          SizedBox(height: 1.5.h),
          TextField(
            controller: _customPlanCtrl,
            style: TextStyle(color: Hp.ink, fontSize: 14.sp),
            decoration: _inputDeco(label: L.t('Plan name', 'اسم الخطة')),
          ),
        ],

        // Auto-fill summary row
        if (_selectedPlan != null && !_useCustomPlan) ...[
          SizedBox(height: 1.5.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
            decoration: BoxDecoration(
              color: Hp.blue.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(
                color: Hp.blue.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                AppGlyph(
                  PhosphorIconsDuotone.sparkle,
                  color: Hp.blueText,
                  size: 14.sp,
                ),
                SizedBox(width: 2.w),
                Text(
                  L.t("Auto-fill · ${((_selectedPlan!['price'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)} JD · ${_selectedPlan!['durationDays'] ?? 0} days", 'تعبئة تلقائية · ${((_selectedPlan!['price'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)} JD · ${_selectedPlan!['durationDays'] ?? 0} يوم'),
                  style: TextStyle(
                    color: Hp.blueText,
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],

        // Auto-calculated end date pill
        if (_selectedPlan != null && !_useCustomPlan && _endDate != null) ...[
          SizedBox(height: 1.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
            decoration: BoxDecoration(
              color: Hp.good.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(
                color: Hp.good.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                AppGlyph(
                  PhosphorIconsDuotone.calendarCheck,
                  color: Hp.goodText,
                  size: 18.sp,
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Subscription end date', 'تاريخ انتهاء الاشتراك'),
                        style: TextStyle(fontSize: 11.5.sp, color: Hp.muted),
                      ),
                      Text(
                        DateFormat('dd MMM yyyy').format(_endDate!),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.goodText,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 2.w,
                    vertical: 0.4.h,
                  ),
                  decoration: BoxDecoration(
                    color: Hp.good.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(1.5.w),
                  ),
                  child: Text(
                    L.t('Automatic', 'تلقائي'),
                    style: TextStyle(
                      color: Hp.goodText,
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final effectiveEnd =
        _endDate ??
        DateTime(
          DateTime.now().year,
          DateTime.now().month + 1,
          DateTime.now().day,
        );

    // showModalBottomSheet's own route already shifts this whole sheet up by
    // the keyboard height (MediaQuery.viewInsets.bottom) automatically — that
    // happens once, outside this widget. Also subtracting/adding it here
    // double-compensates and was starving the content area to nothing when
    // the keyboard was open. Plain fixed sizing/padding is correct.
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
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
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            Text(
              L.t('Edit Subscription', 'تعديل الاشتراك'),
              style: TextStyle(
                color: Hp.ink,
                fontSize: 18.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              '${widget.player.firstName ?? ''} ${widget.player.lastName ?? ''}'
                  .trim(),
              style: TextStyle(color: Hp.muted, fontSize: 13.sp),
            ),
            SizedBox(height: 3.h),

            // Plan chips (from Firestore, pre-selects existing plan)
            _label(L.t('Plan', 'الخطة')),
            SizedBox(height: 1.h),
            _buildPlanPicker(),

            SizedBox(height: 2.h),

            // Dates — end date is manual only when using custom plan / no auto date
            Row(
              children: [
                Expanded(
                  child: _datePicker(L.t('Start', 'البداية'), _startDate, (d) {
                    setState(() {
                      _startDate = d;
                      _recalcEndDate();
                    });
                  }),
                ),
                if (_useCustomPlan || _selectedPlan == null) ...[
                  SizedBox(width: 3.w),
                  Expanded(
                    child: _datePicker(L.t('End', 'النهاية'), effectiveEnd, (
                      d,
                    ) {
                      setState(() => _endDate = d);
                    }),
                  ),
                ],
              ],
            ),

            SizedBox(height: 2.h),

            // Payment method
            _label(L.t('Payment Method', 'طريقة الدفع')),
            SizedBox(height: 1.h),
            DropdownButtonFormField<String>(
              initialValue: _paymentMethod,
              dropdownColor: Hp.fill,
              style: TextStyle(color: Hp.ink, fontSize: 14.sp),
              decoration: _inputDeco(),
              items: _methodOptions
                  .map(
                    (v) => DropdownMenuItem(
                      value: v,
                      child: Text(
                        {
                              'cash': L.t('Cash', 'كاش'),
                              'visa': L.t('Visa', 'فيزا'),
                              'bank_transfer': L.t(
                                'Bank Transfer',
                                'حوالة بنكية',
                              ),
                              'cliq': 'CliQ',
                              'wallet': L.t('Wallet', 'محفظة'),
                            }[v] ??
                            v,
                        style: const TextStyle(color: Hp.ink),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) =>
                  setState(() => _paymentMethod = v ?? _paymentMethod),
            ),

            SizedBox(height: 2.h),

            // Amounts
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _totalCtrl,
                    keyboardType: TextInputType.number,
                    style: TextStyle(color: Hp.ink, fontSize: 14.sp),
                    decoration: _inputDeco(
                      label: L.t('Total Amount (JD)', 'المبلغ الكلي (دينار)'),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: TextField(
                    controller: _paidCtrl,
                    keyboardType: TextInputType.number,
                    style: TextStyle(color: Hp.ink, fontSize: 14.sp),
                    decoration: _inputDeco(
                      label: L.t('Amount Paid (JD)', 'المبلغ المدفوع (دينار)'),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),

            SizedBox(height: 1.5.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    L.t('Remaining', 'المتبقي'),
                    style: TextStyle(color: Hp.muted, fontSize: 13.sp),
                  ),
                  Text(
                    '${_remaining.toStringAsFixed(0)} JD',
                    style: TextStyle(
                      color: _remaining > 0
                          ? Hp.orangeText
                          : Hp.goodText,
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 2.h),

            // ── Inline error box (shown inside the sheet, not behind it) ──
            if (_errorText.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
                margin: EdgeInsets.only(bottom: 1.5.h),
                decoration: BoxDecoration(
                  color: Hp.orange.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(3.w),
                  border: Border.all(
                    color: Hp.orange.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    const AppGlyph(
                      PhosphorIconsDuotone.warningCircle,
                      color: Hp.danger,
                      size: 18,
                    ),
                    SizedBox(width: 2.w),
                    Expanded(
                      child: Text(
                        _errorText,
                        style: TextStyle(
                          color: Hp.danger,
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            SizedBox(height: 2.h),
            SizedBox(
              width: double.infinity,
              height: 6.h,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Hp.orange,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const CircularProgressIndicator(color: Hp.ink)
                    : Text(
                        L.t('Save Changes', 'حفظ التغييرات'),
                        style: TextStyle(
                          color: Hp.ink,
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Text(
    text,
    style: TextStyle(
      color: Hp.muted,
      fontSize: 12.sp,
      fontWeight: FontWeight.w600,
    ),
  );

  InputDecoration _inputDeco({String? label}) => InputDecoration(
    labelText: label,
    labelStyle: TextStyle(color: Hp.muted, fontSize: 12.sp),
    filled: true,
    fillColor: Hp.fill,
    contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(2.5.w),
      borderSide: BorderSide.none,
    ),
  );

  Widget _datePicker(
    String label,
    DateTime date,
    void Function(DateTime) onPick,
  ) {
    return GestureDetector(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(2020),
          lastDate: DateTime(2100),
          builder: (ctx, child) => Theme(data: ThemeData.light(), child: child!),
        );
        if (picked != null) onPick(picked);
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
            ),
            SizedBox(height: 0.4.h),
            Text(
              DateFormat('MMM d, yyyy').format(date),
              style: TextStyle(
                color: Hp.blueText,
                fontSize: 13.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
