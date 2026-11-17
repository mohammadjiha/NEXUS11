part of '../coach_player_detail_screen.dart';

class RenewSubscriptionSheet extends ConsumerStatefulWidget {
  final UserModel player;

  /// true  → Edit mode: pre-fills current start/end, uses editSubscription()
  /// false → Renew mode: starts after current end, uses renewSubscription()
  final bool isEditMode;

  /// The super admin renews without the gym's commission step (that payment
  /// is the gym's, not the platform's).
  final bool skipCommission;
  const RenewSubscriptionSheet({
    super.key,
    required this.player,
    this.isEditMode = false,
    this.skipCommission = false,
  });

  @override
  ConsumerState<RenewSubscriptionSheet> createState() =>
      _RenewSubscriptionSheetState();
}

class _RenewSubscriptionSheetState
    extends ConsumerState<RenewSubscriptionSheet> {
  late DateTime _startDate;
  late DateTime _endDate;

  // Plan chips state
  Map<String, dynamic>? _selectedPlan;
  bool _useCustomPlan = true; // default to custom so dates stay editable
  String _planName = '';

  String _paymentMethod = 'cash';
  double _totalAmount = 0.0;
  double _amount = 0.0;
  final TextEditingController _totalController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final p = widget.player;

    if (widget.isEditMode) {
      // Edit mode: show the CURRENT subscription period
      _startDate = p.subscriptionStart ?? DateTime.now();
      _endDate =
          p.subscriptionEnd ??
          DateTime(_startDate.year, _startDate.month + 1, _startDate.day);
    } else {
      // Renew mode: start a NEW period from when current one ends
      _startDate =
          (p.subscriptionEnd != null &&
              p.subscriptionEnd!.isAfter(DateTime.now()))
          ? p.subscriptionEnd!
          : DateTime.now();
      _endDate = DateTime(
        _startDate.year,
        _startDate.month + 1,
        _startDate.day,
      );
    }

    // Pre-fill amounts from player data
    _totalAmount = p.totalAmount ?? 0.0;
    _amount = p.amountPaid ?? 0.0;
    if (_totalAmount > 0) {
      _totalController.text = _totalAmount.toStringAsFixed(0);
    }
    if (_amount > 0) _amountController.text = _amount.toStringAsFixed(0);
    // Pre-fill plan name
    _planName = p.subscriptionPlan ?? '';
    // Pre-fill payment method
    const validMethods = ['cash', 'visa', 'bank_transfer', 'wallet', 'cliq'];
    _paymentMethod = validMethods.contains(p.paymentMethod)
        ? p.paymentMethod!
        : 'cash';
  }

  @override
  void dispose() {
    _totalController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  /// A renewal carries what the old period still owes (renewSubscription).
  double get _carriedBalance => widget.isEditMode
      ? 0.0
      : (widget.player.amountRemaining ?? 0).clamp(0.0, double.infinity);

  double get _remainingAmount =>
      (_totalAmount + _carriedBalance - _amount).clamp(0.0, double.infinity);

  void _recalcEnd() {
    if (_selectedPlan != null && !_useCustomPlan) {
      final days = _selectedPlan!['durationDays'] as int? ?? 30;
      setState(() => _endDate = _startDate.add(Duration(days: days)));
    }
  }

  Future<void> _pickStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        _startDate = picked;
        _recalcEnd();
      });
    }
  }

  Future<void> _pickEndDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _endDate,
      firstDate: _startDate,
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _endDate = picked);
  }

  Widget _buildPlanChips() {
    final gymId = widget.player.gymId ?? '';
    final plansAsync = ref.watch(subscriptionPlansProvider(gymId));
    final plans = plansAsync.asData?.value ?? [];

    if (gymId.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'the_plan_label'.tr(context),
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w700,
            color: Hp.ink,
          ),
        ),
        SizedBox(height: 1.h),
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
                  _planName = name;
                  _totalAmount = price;
                  _totalController.text = price.toStringAsFixed(0);
                  _endDate = _startDate.add(Duration(days: days));
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Hp.blueText
                        : Hp.fill,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected
                          ? Hp.blueText
                          : Hp.line,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          color: isSelected
                              ? Colors.white
                              : Hp.ink,
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '$days ${'day_unit'.tr(context)} · ${price.toStringAsFixed(0)} JD',
                        style: TextStyle(
                          color: isSelected ? Colors.white70 : Colors.grey,
                          fontSize: 9.sp,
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
                _planName = '';
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                decoration: BoxDecoration(
                  color: _useCustomPlan
                      ? Hp.line
                      : Hp.fill,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _useCustomPlan
                        ? Hp.muted
                        : Hp.line,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppGlyph(
                      PhosphorIconsDuotone.pencilSimple,
                      color: _useCustomPlan
                          ? Hp.ink
                          : Colors.grey,
                      size: 12.sp,
                    ),
                    SizedBox(width: 1.w),
                    Text(
                      'custom_label'.tr(context),
                      style: TextStyle(
                        color: _useCustomPlan
                            ? Hp.ink
                            : Colors.grey,
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w600,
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
                color: Hp.blueText,
                strokeWidth: 2,
              ),
            ),
          ),
        ],
        SizedBox(height: 2.h),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      padding: EdgeInsets.fromLTRB(
        6.w,
        2.w,
        6.w,
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            14.w,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag Handle
          Container(
            width: 12.w,
            height: 5,
            margin: EdgeInsets.only(bottom: 2.h),
            decoration: BoxDecoration(
              color: Colors.grey[300],
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        widget.isEditMode
                            ? 'edit_subscription'.tr(context)
                            : 'coach_renew_subscription'.tr(context),
                        style: TextStyle(
                          fontSize: 18.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                      IconButton(
                        icon: const AppGlyph(PhosphorIconsDuotone.x, color: Hp.ink),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    widget.player.firstName ?? '',
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey[700],
                    ),
                  ),
                  SizedBox(height: 2.h),

                  // ── Plan chips ──────────────────────────────────────
                  _buildPlanChips(),

                  // ── Start Date ──────────────────────────────────────
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'coach_start_date'.tr(context),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.ink,
                      ),
                    ),
                    subtitle: Text(
                      DateFormat('MMM dd, yyyy').format(_startDate),
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: Hp.blueText,
                      ),
                    ),
                    trailing: const AppGlyph(
                      PhosphorIconsDuotone.calendarBlank,
                      color: Hp.blueText,
                    ),
                    onTap: _pickStartDate,
                  ),
                  Divider(color: Colors.grey[200]),

                  // ── End Date (auto when plan selected; manual when custom) ──
                  if (_useCustomPlan || _selectedPlan == null) ...[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'coach_end_date'.tr(context),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w600,
                          color: Hp.ink,
                        ),
                      ),
                      subtitle: Text(
                        DateFormat('MMM dd, yyyy').format(_endDate),
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: Hp.blueText,
                        ),
                      ),
                      trailing: const AppGlyph(
                        PhosphorIconsDuotone.calendarPlus,
                        color: Hp.blueText,
                      ),
                      onTap: _pickEndDate,
                    ),
                    Divider(color: Colors.grey[200]),
                  ] else ...[
                    // Auto-calculated end date pill (read-only)
                    Container(
                      margin: EdgeInsets.only(bottom: 1.5.h),
                      padding: EdgeInsets.symmetric(
                        horizontal: 4.w,
                        vertical: 1.2.h,
                      ),
                      decoration: BoxDecoration(
                        color: Hp.good.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(
                          color: Hp.good.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          const AppGlyph(
                            PhosphorIconsDuotone.calendarCheck,
                            color: Hp.good,
                            size: 20,
                          ),
                          SizedBox(width: 3.w),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'expiry_date_label'.tr(context),
                                style: TextStyle(
                                  fontSize: 10.sp,
                                  color: Colors.grey[500],
                                ),
                              ),
                              Text(
                                DateFormat('MMM dd, yyyy').format(_endDate),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w800,
                                  color: Hp.good,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],

                  // ── Payment Method ──────────────────────────────────
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'coach_payment_method'.tr(context),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w600,
                          color: Hp.ink,
                        ),
                      ),
                      DropdownButton<String>(
                        value: _paymentMethod,
                        dropdownColor: Colors.white,
                        items: ['cash', 'visa', 'bank_transfer', 'wallet']
                            .map(
                              (m) => DropdownMenuItem(
                                value: m,
                                child: Text(
                                  'coach_$m'.tr(context),
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    color: Hp.ink,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _paymentMethod = v);
                        },
                      ),
                    ],
                  ),
                  Divider(color: Colors.grey[200]),

                  SizedBox(height: 2.h),

                  // ── Total Amount ────────────────────────────────────
                  TextField(
                    controller: _totalController,
                    keyboardType: TextInputType.number,
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: Hp.ink,
                    ),
                    decoration: InputDecoration(
                      labelText: 'coach_total_amount'.tr(context),
                      labelStyle: const TextStyle(color: Hp.muted),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(3.w),
                        borderSide: const BorderSide(color: Hp.line),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(3.w),
                        borderSide: const BorderSide(color: Hp.line),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(3.w),
                        borderSide: const BorderSide(
                          color: Hp.blueText,
                          width: 1.5,
                        ),
                      ),
                      prefixIcon: const AppGlyph(
                        PhosphorIconsDuotone.currencyDollar,
                        color: Hp.muted,
                      ),
                    ),
                    onChanged: (v) {
                      setState(() => _totalAmount = double.tryParse(v) ?? 0.0);
                    },
                  ),

                  SizedBox(height: 1.5.h),

                  // ── Amount Paid ─────────────────────────────────────
                  TextField(
                    controller: _amountController,
                    keyboardType: TextInputType.number,
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: Hp.ink,
                    ),
                    decoration: InputDecoration(
                      labelText: 'coach_amount_paid_usd'.tr(context),
                      labelStyle: const TextStyle(color: Hp.muted),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(3.w),
                        borderSide: const BorderSide(color: Hp.line),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(3.w),
                        borderSide: const BorderSide(color: Hp.line),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(3.w),
                        borderSide: const BorderSide(
                          color: Hp.blueText,
                          width: 1.5,
                        ),
                      ),
                      prefixIcon: const AppGlyph(
                        PhosphorIconsDuotone.currencyDollar,
                        color: Hp.muted,
                      ),
                    ),
                    onChanged: (v) {
                      setState(() => _amount = double.tryParse(v) ?? 0.0);
                    },
                  ),

                  if (_carriedBalance > 0) ...[
                    SizedBox(height: 1.5.h),
                    Text(
                      L.t(
                        'Includes ${_carriedBalance.toStringAsFixed(0)} JD still owed from the last period',
                        'يشمل ${_carriedBalance.toStringAsFixed(0)} JD باقية من الاشتراك السابق',
                      ),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w700,
                        color: Hp.orange,
                      ),
                    ),
                  ],
                  SizedBox(height: 1.5.h),
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.all(4.w),
                    decoration: BoxDecoration(
                      color: Hp.fill,
                      borderRadius: BorderRadius.circular(3.w),
                      border: Border.all(color: Hp.line),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'coach_remaining'.tr(context),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w700,
                            color: Hp.inkSoft,
                          ),
                        ),
                        Text(
                          '${_remainingAmount.toStringAsFixed(0)} JD',
                          style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w900,
                            color: _remainingAmount > 0
                                ? Hp.orange
                                : Hp.good,
                          ),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 4.h),
                  SizedBox(
                    width: double.infinity,
                    height: 6.5.h,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.orange,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: NxRadius.mdAll,
                        ),
                      ),
                      onPressed: () async {
                        if (_totalAmount <= 0 ||
                            _amount < 0 ||
                            _amount > _totalAmount) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'coach_please_fill_required'.tr(context),
                              ),
                            ),
                          );
                          return;
                        }
                        // Derive plan name
                        final planName = _useCustomPlan || _selectedPlan == null
                            ? (_planName.isNotEmpty
                                  ? _planName
                                  : L.t('${_endDate.difference(_startDate).inDays} days', '${_endDate.difference(_startDate).inDays} يوم'))
                            : (_selectedPlan!['name'] as String? ?? '');

                        final navigator = Navigator.of(context);
                        final messenger = ScaffoldMessenger.of(context);
                        final coachRepo = ref.read(coachRepositoryProvider);
                        final gymId = widget.player.gymId ?? '';
                        final coachUid =
                            ref
                                .read(currentUserModelProvider)
                                .asData
                                ?.value
                                ?.uid ??
                            '';

                        final playerName = [
                          widget.player.firstName,
                          widget.player.lastName,
                        ].where((s) => s != null && s.isNotEmpty).join(' ');

                        // ── Commission payment ────────────────────────
                        final months =
                            (_endDate.difference(_startDate).inDays / 30)
                                .round()
                                .clamp(1, 120);
                        final monthlyPrice = months > 0
                            ? _totalAmount / months
                            : _totalAmount;
                        if (!context.mounted) return;
                        final commissionPaid = widget.skipCommission ||
                            await showCommissionPaymentDialog(
                              context: context,
                              monthlyPrice: monthlyPrice,
                              months: months,
                              gymId: gymId,
                              playerName: playerName,
                              operationType: widget.isEditMode
                                  ? 'edit_subscription'
                                  : 'renew_subscription',
                            );
                        if (!commissionPaid) return;
                        // ─────────────────────────────────────────────

                        // A refused or failed write used to escape as an
                        // uncaught error: the sheet just sat there and the
                        // player stayed locked out with nobody told why.
                        try {
                        if (widget.isEditMode) {
                          // Edit mode: SET-based update, only records payment if new money paid
                          await coachRepo.editSubscription(
                            uid: widget.player.uid,
                            startDate: _startDate,
                            endDate: _endDate,
                            totalAmount: _totalAmount,
                            amountPaid: _amount,
                            planName: planName,
                            paymentMethod: _paymentMethod,
                            gymId: gymId,
                            coachUid: coachUid,
                            playerName: playerName,
                          );
                        } else {
                          // Renew mode: SET-based, always records payment
                          await coachRepo.renewSubscription(
                            uid: widget.player.uid,
                            startDate: _startDate,
                            endDate: _endDate,
                            totalAmount: _totalAmount,
                            amountPaid: _amount,
                            amountRemaining: _remainingAmount,
                            planName: planName,
                            paymentMethod: _paymentMethod,
                            gymId: gymId,
                            coachUid: coachUid,
                            playerName: playerName,
                          );
                        }
                        } catch (e) {
                          messenger.showSnackBar(SnackBar(
                            content: Text(L.t(
                              'Could not save: $e',
                              'ما انحفظ: $e',
                            )),
                          ));
                          return;
                        }
                        if (!mounted || !context.mounted) return;
                        navigator.pop();
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text(
                              widget.isEditMode
                                  ? 'subscription_updated_success'.tr(context)
                                  : 'coach_subscription_renewed'.tr(context),
                            ),
                          ),
                        );
                      },
                      child: Text(
                        widget.isEditMode
                            ? 'save_changes'.tr(context)
                            : 'coach_confirm_renewal'.tr(context),
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.onOrange,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Coach Plan Tab ───────────────────────────────────────────────────────────
