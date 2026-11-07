part of '../admin_players_view.dart';

// ─── Add Player Sheet (full form — same fields as coach) ──────────────────────

class _AddPlayerSheet extends ConsumerStatefulWidget {
  final String gymId;
  final VoidCallback onAdded;

  const _AddPlayerSheet({required this.gymId, required this.onAdded});

  @override
  ConsumerState<_AddPlayerSheet> createState() => _AddPlayerSheetState();
}

class _AddPlayerSheetState extends ConsumerState<_AddPlayerSheet> {
  // ── Controllers ──────────────────────────────────────────────────────────────
  final _firstCtrl = TextEditingController();
  final _lastCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _bodyFatCtrl = TextEditingController();
  final _muscleMassCtrl = TextEditingController();
  final _planCtrl = TextEditingController(text: 'Standard');
  final _durationCtrl = TextEditingController(text: '1');
  final _totalCtrl = TextEditingController();
  final _discountCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController();

  // ── State ─────────────────────────────────────────────────────────────────────
  DateTime? _birthDate;
  DateTime _startDate = DateTime.now();
  String _goal = 'build_muscle';
  String _gender = 'male';
  String _fitnessLevel = 'beginner';
  String _trainingMode = 'gym_only';
  String _paymentMethod = 'cash';
  bool _saving = false;
  bool _obscurePassword = true;
  // Coach picker — null means "no coach assigned"
  UserModel? _selectedCoach;

  // ── Phone OTP state ───────────────────────────────────────────────────────────

  // ── Subscription plan picker ──────────────────────────────────────────────────
  Map<String, dynamic>? _selectedPlan; // null = custom
  bool _useCustomPlan = false;
  DateTime? _endDate; // auto-set when plan selected; manual when custom

  @override
  void initState() {
    super.initState();
    _passwordCtrl.text = _generatePassword();
  }

  String _generatePassword() {
    const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const lower = 'abcdefghjkmnpqrstuvwxyz';
    const digits = '23456789';
    const special = '@#!%&*';
    final rng = Random.secure();
    final chars = [
      upper[rng.nextInt(upper.length)],
      upper[rng.nextInt(upper.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      digits[rng.nextInt(digits.length)],
      digits[rng.nextInt(digits.length)],
      special[rng.nextInt(special.length)],
    ]..shuffle(rng);
    return chars.join();
  }

  @override
  void dispose() {
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _phoneCtrl.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _bodyFatCtrl.dispose();
    _muscleMassCtrl.dispose();
    _planCtrl.dispose();
    _durationCtrl.dispose();
    _totalCtrl.dispose();
    _discountCtrl.dispose();
    _paidCtrl.dispose();
    super.dispose();
  }

  // ── Phone OTP helpers ─────────────────────────────────────────────────────────


  /// Plain phone field — no SMS verification.
  ///
  /// The gym owner used to have to receive and type an OTP sent to the
  /// PLAYER's phone before the player could be saved. The player is rarely
  /// standing there, so this blocked routine data entry on someone else's
  /// inbox. The number is simply recorded now; the player proves it is theirs
  /// when they first sign in and pass the 2FA screen, which is unchanged.
  Widget _buildPhoneOtpWidget() {
    return _field(
      _phoneCtrl,
      L.t('Phone *', 'الهاتف *'),
      type: TextInputType.phone,
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────────

  /// Recalculates _endDate from _startDate + selected plan's durationDays.
  void _recalcEndDate() {
    if (_selectedPlan != null && !_useCustomPlan) {
      final days = _selectedPlan!['durationDays'] as int? ?? 30;
      setState(() {
        _endDate = _startDate.add(Duration(days: days));
      });
    }
  }

  // ── Plan picker widget ────────────────────────────────────────────────────────
  Widget _buildPlanPicker() {
    final plansAsync = ref.watch(subscriptionPlansProvider(widget.gymId));
    final plans = plansAsync.asData?.value ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Plan chips row ────────────────────────────────────────────────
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
                onTap: () {
                  setState(() {
                    _selectedPlan = plan;
                    _useCustomPlan = false;
                    _planCtrl.text = name;
                    _durationCtrl.text = (days / 30)
                        .round()
                        .clamp(1, 999)
                        .toString();
                    _totalCtrl.text = price.toStringAsFixed(0);
                    _endDate = _startDate.add(Duration(days: days));
                  });
                },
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
            // Custom option
            GestureDetector(
              onTap: () {
                setState(() {
                  _useCustomPlan = true;
                  _selectedPlan = null;
                  _planCtrl.text = '';
                  _durationCtrl.text = '1';
                  _totalCtrl.text = '';
                  _endDate = null;
                });
              },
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

        // ── Custom plan name field ────────────────────────────────────────
        if (_useCustomPlan) ...[
          SizedBox(height: 1.5.h),
          _field(_planCtrl, L.t('Plan name', 'اسم الخطة')),
        ],

        // ── End date display ──────────────────────────────────────────────
        SizedBox(height: 1.5.h),
        if (_selectedPlan != null && !_useCustomPlan && _endDate != null) ...[
          // Auto-calculated end date — read-only pill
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
                Column(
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
                const Spacer(),
                Text(
                  L.t('Automatic', 'تلقائي'),
                  style: TextStyle(fontSize: 11.5.sp, color: Hp.muted),
                ),
              ],
            ),
          ),
        ] else if (_useCustomPlan) ...[
          // Manual end date picker
          GestureDetector(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate:
                    _endDate ?? _startDate.add(const Duration(days: 30)),
                firstDate: _startDate,
                lastDate: DateTime(2100),
                builder: (ctx, child) => Theme(
                  data: ThemeData.light().copyWith(
                    colorScheme: const ColorScheme.light(
                      primary: Hp.orange,
                    ),
                  ),
                  child: child!,
                ),
              );
              if (picked != null) setState(() => _endDate = picked);
            },
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
              decoration: BoxDecoration(
                color: _endDate != null
                    ? Hp.orange.withValues(alpha: 0.08)
                    : Colors.white,
                borderRadius: BorderRadius.circular(2.5.w),
                border: Border.all(
                  color: _endDate != null
                      ? Hp.orange.withValues(alpha: 0.4)
                      : Hp.line,
                ),
              ),
              child: Row(
                children: [
                  AppGlyph(
                    PhosphorIconsDuotone.calendar,
                    color: _endDate != null
                        ? Hp.orangeText
                        : Hp.muted,
                    size: 18.sp,
                  ),
                  SizedBox(width: 3.w),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Subscription end date *', 'تاريخ انتهاء الاشتراك *'),
                        style: TextStyle(fontSize: 11.5.sp, color: Hp.muted),
                      ),
                      Text(
                        _endDate != null
                            ? DateFormat('dd MMM yyyy').format(_endDate!)
                            : L.t('Pick the end date', 'اختر تاريخ الانتهاء'),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                          color: _endDate != null
                              ? Hp.orangeText
                              : Hp.muted,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  AppGlyph(
                    PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                    color: Hp.faint,
                    size: 10.sp,
                  ),
                ],
              ),
            ),
          ),
        ],

        // ── Plan summary card ─────────────────────────────────────────────
        if (_selectedPlan != null && !_useCustomPlan) ...[
          SizedBox(height: 1.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
            decoration: BoxDecoration(
              color: Hp.orange.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(
                color: Hp.orange.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                AppGlyph(
                  PhosphorIconsDuotone.identificationCard,
                  color: Hp.orangeText,
                  size: 24.sp,
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(
                    '${_selectedPlan!['name']} · '
                    '${_selectedPlan!['durationDays']} يوم · '
                    '${(_selectedPlan!['price'] as num?)?.toStringAsFixed(0) ?? '0'} JD',
                    style: TextStyle(
                      color: Hp.inkSoft,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  L.t('Auto-fill', 'تعبئة تلقائية'),
                  style: TextStyle(
                    color: Hp.goodText,
                    fontSize: 13.sp,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _save() async {
    final first = _firstCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    // Normalise here, because nothing else does any more.
    //
    // _sendPhoneOtp() used to rewrite the field to +962… on its way to sending
    // the code, so by the time _save() ran the number was already canonical.
    // With the OTP step gone that rewrite went with it, and a number typed as
    // 0791234567 would have been stored verbatim — breaking account recovery
    // (accountRecovery is keyed by the normalised digits) and the player's own
    // 2FA sign-in later.
    final phone = _phoneCtrl.text.trim().isEmpty
        ? ''
        : normalizePhone(_phoneCtrl.text);
    final weight = double.tryParse(_weightCtrl.text.trim());
    final height = double.tryParse(_heightCtrl.text.trim());
    final bodyFat = double.tryParse(_bodyFatCtrl.text.trim());
    final muscleMass = double.tryParse(_muscleMassCtrl.text.trim());
    final duration = int.tryParse(_durationCtrl.text.trim());
    final totalAmount = double.tryParse(_totalCtrl.text.trim()) ?? 0.0;
    final discount = double.tryParse(_discountCtrl.text.trim()) ?? 0.0;
    final paid = double.tryParse(_paidCtrl.text.trim()) ?? 0.0;

    if (_selectedPlan == null && !_useCustomPlan) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(L.t('Pick a subscription plan or choose "Custom"', 'اختر خطة اشتراك أو اختر "مخصص"')),
          backgroundColor: Hp.orange,
        ),
      );
      return;
    }

    if (_useCustomPlan && _endDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(L.t('Pick the subscription end date', 'اختر تاريخ انتهاء الاشتراك')),
          backgroundColor: Hp.orange,
        ),
      );
      return;
    }

    if (first.isEmpty ||
        email.isEmpty ||
        password.length < 6 ||
        phone.isEmpty ||
        _birthDate == null ||
        weight == null ||
        weight <= 0 ||
        height == null ||
        height <= 0 ||
        bodyFat == null ||
        bodyFat < 0 ||
        muscleMass == null ||
        muscleMass < 0 ||
        duration == null ||
        duration <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            L.t(
              'Please fill all required fields (*)',
              'يرجى تعبئة كل الحقول المطلوبة (*)',
            ),
          ),
          backgroundColor: Hp.orange,
        ),
      );
      return;
    }


    setState(() => _saving = true);
    try {
      final input = AddPlayerInput(
        firstName: first,
        lastName: _lastCtrl.text.trim(),
        email: email,
        password: password,
        phone: phone,
        dateOfBirth: _birthDate!,
        assignedCoachUid: _selectedCoach?.uid,
        assignedCoachName: _selectedCoach != null
            ? '${_selectedCoach!.firstName ?? ''} ${_selectedCoach!.lastName ?? ''}'
                  .trim()
            : '',
        weight: weight,
        height: height,
        bodyFat: bodyFat,
        muscleMass: muscleMass,
        goal: _goal,
        gender: _gender,
        fitnessLevel: _fitnessLevel,
        trainingMode: _trainingMode,
        subscriptionPlan: _planCtrl.text.trim().isEmpty
            ? 'Standard'
            : _planCtrl.text.trim(),
        subscriptionStart: _startDate,
        durationMonths: duration,
        subscriptionEnd: _endDate,
        totalAmount: totalAmount,
        discountAmount: discount,
        amountPaid: paid,
        paymentMethod: _paymentMethod,
        gymCode: widget.gymId,
      );

      // ── Commission payment required before adding player ──────────────
      if (!mounted) return;
      final monthlyPriceCalc = duration > 0
          ? (totalAmount - discount) / duration
          : totalAmount - discount;
      final commissionPaidOk = await showCommissionPaymentDialog(
        context: context,
        monthlyPrice: monthlyPriceCalc,
        months: duration,
        gymId: widget.gymId,
        playerName: '${_firstCtrl.text.trim()} ${_lastCtrl.text.trim()}'.trim(),
        operationType: 'add_player',
      );
      if (!commissionPaidOk) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      // ─────────────────────────────────────────────────────────────────
      await ref.read(coachRepositoryProvider).addPlayer(input);

      widget.onAdded();
      if (mounted) {
        Navigator.pop(context);
        // Show credentials dialog so admin can copy/share
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _CredentialsDialog(
            name: '${_firstCtrl.text.trim()} ${_lastCtrl.text.trim()}'.trim(),
            email: email,
            password: password,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Hp.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // showModalBottomSheet's own route already shifts this whole sheet up by
    // the keyboard height automatically — no manual viewInsets compensation
    // needed here (that was double-counting and collapsing the content area
    // to nothing when the keyboard opened).
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.95,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Handle
          Container(
            width: 12.w,
            height: 4,
            margin: EdgeInsets.symmetric(vertical: 1.5.h),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          // Title row
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 5.w),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  style: IconButton.styleFrom(
                    backgroundColor: Hp.fill,
                  ),
                  icon: const AppGlyph(
                    PhosphorIconsDuotone.caretLeft, matchTextDirection: true,
                    color: Hp.inkSoft,
                    size: 18,
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Register New Player', 'تسجيل لاعب جديد'),
                        style: TextStyle(
                          color: Hp.ink,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        L.t(
                          'Full registration — creates login account',
                          'تسجيل كامل — ينشئ حساب دخول',
                        ),
                        style: TextStyle(
                          color: Hp.muted,
                          fontSize: 12.sp,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 1.h),
          // Scrollable body
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 5.w),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Account ──────────────────────────────────────────────
                  _section(L.t('Account', 'الحساب')),
                  _row([
                    _field(_firstCtrl, L.t('First Name *', 'الاسم الأول *')),
                    _field(_lastCtrl, L.t('Last Name', 'اسم العائلة')),
                  ]),
                  SizedBox(height: 1.5.h),
                  _field(
                    _emailCtrl,
                    L.t('Email *', 'البريد الإلكتروني *'),
                    type: TextInputType.emailAddress,
                  ),
                  SizedBox(height: 1.5.h),
                  // ── Password field — show/hide + regenerate ──────────────
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    style: TextStyle(color: Hp.ink, fontSize: 15.sp),
                    decoration: InputDecoration(
                      labelText: L.t(
                        'Temporary Password *',
                        'كلمة مرور مؤقتة *',
                      ),
                      labelStyle: TextStyle(
                        color: Hp.muted,
                        fontSize: 13.sp,
                      ),
                      filled: true,
                      fillColor: Hp.fill,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 3.w,
                        vertical: 1.5.h,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(2.5.w),
                        borderSide: BorderSide.none,
                      ),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: AppGlyph(
                              _obscurePassword
                                  ? PhosphorIconsDuotone.eye
                                  : PhosphorIconsDuotone.eyeSlash,
                              color: Hp.muted,
                              size: 18,
                            ),
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                          ),
                          IconButton(
                            icon: const AppGlyph(
                              PhosphorIconsDuotone.arrowClockwise,
                              color: Hp.orangeText,
                              size: 18,
                            ),
                            tooltip: L.t(
                              'Generate new password',
                              'توليد كلمة مرور جديدة',
                            ),
                            onPressed: () => setState(
                              () => _passwordCtrl.text = _generatePassword(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 0.6.h),
                  Text(
                    L.t(
                      'Auto-generated — player must change on first login.',
                      'مولّدة تلقائيًا — على اللاعب تغييرها عند أول دخول.',
                    ),
                    style: TextStyle(color: Hp.muted, fontSize: 12.sp),
                  ),
                  SizedBox(height: 1.5.h),
                  // ── Phone + OTP ───────────────────────────────────────────
                  _buildPhoneOtpWidget(),
                  SizedBox(height: 1.5.h),
                  _datePicker(
                    label: L.t('Date of Birth *', 'تاريخ الميلاد *'),
                    value: _birthDate,
                    firstDate: DateTime(1940),
                    lastDate: DateTime.now(),
                    onPick: (d) => setState(() => _birthDate = d),
                  ),

                  // ── Coach ────────────────────────────────────────────────
                  _section(L.t('Assigned Coach', 'المدرب المعيّن')),
                  _buildCoachPicker(),

                  // ── Body Metrics ─────────────────────────────────────────
                  _section(L.t('Body Metrics', 'قياسات الجسم')),
                  _row([
                    _field(
                      _weightCtrl,
                      L.t('Weight kg *', 'الوزن كغم *'),
                      type: TextInputType.number,
                    ),
                    _field(
                      _heightCtrl,
                      L.t('Height cm *', 'الطول سم *'),
                      type: TextInputType.number,
                    ),
                  ]),
                  SizedBox(height: 1.5.h),
                  _row([
                    _field(
                      _bodyFatCtrl,
                      L.t('Body Fat % *', 'نسبة الدهون % *'),
                      type: TextInputType.number,
                    ),
                    _field(
                      _muscleMassCtrl,
                      L.t('Muscle Mass kg *', 'الكتلة العضلية كغم *'),
                      type: TextInputType.number,
                    ),
                  ]),

                  // ── Goal & Training ───────────────────────────────────────
                  _section(L.t('Goal & Training', 'الهدف والتدريب')),
                  _row([
                    _dropdown(L.t('Goal', 'الهدف'), _goal, {
                      for (final g in kBodyGoals) g: bodyGoalLabel(g),
                    }, (v) => setState(() => _goal = v)),
                    _dropdown(
                      L.t('Gender', 'الجنس'),
                      _gender,
                      {
                        'male': L.t('Male', 'ذكر'),
                        'female': L.t('Female', 'أنثى'),
                      },
                      (v) => setState(() => _gender = v),
                    ),
                  ]),
                  SizedBox(height: 1.5.h),
                  _row([
                    _dropdown(
                      L.t('Level', 'المستوى'),
                      _fitnessLevel,
                      {
                        'beginner': L.t('Beginner', 'مبتدئ'),
                        'intermediate': L.t('Intermediate', 'متوسط'),
                        'advanced': L.t('Advanced', 'متقدم'),
                      },
                      (v) => setState(() => _fitnessLevel = v),
                    ),
                    _dropdown(
                      L.t('Training', 'التدريب'),
                      _trainingMode,
                      {
                        'gym_only': L.t('Gym Only', 'نادي فقط'),
                        'home_only': L.t('Home Only', 'منزل فقط'),
                        'hybrid': L.t('Hybrid', 'مختلط'),
                      },
                      (v) => setState(() => _trainingMode = v),
                    ),
                  ]),

                  // ── Subscription & Payment ────────────────────────────────
                  _section(L.t('Subscription & Payment', 'الاشتراك والدفع')),
                  _buildPlanPicker(),
                  SizedBox(height: 1.5.h),
                  _datePicker(
                    label: L.t('Start Date', 'تاريخ البداية'),
                    value: _startDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2040),
                    onPick: (d) {
                      setState(() => _startDate = d);
                      _recalcEndDate();
                    },
                  ),
                  SizedBox(height: 1.5.h),
                  _row([
                    // Duration field — shown always for context / fallback
                    _field(
                      _durationCtrl,
                      L.t('Duration (months) *', 'المدة (أشهر) *'),
                      type: TextInputType.number,
                    ),
                    _field(
                      _totalCtrl,
                      L.t('Total Amount', 'المبلغ الكلي'),
                      type: TextInputType.number,
                    ),
                  ]),
                  SizedBox(height: 1.5.h),
                  _row([
                    _field(
                      _discountCtrl,
                      L.t('Discount', 'الخصم'),
                      type: TextInputType.number,
                    ),
                    _field(
                      _paidCtrl,
                      L.t('Paid Now', 'المدفوع الآن'),
                      type: TextInputType.number,
                    ),
                  ]),
                  SizedBox(height: 1.5.h),
                  _dropdown(
                    L.t('Payment Method', 'طريقة الدفع'),
                    _paymentMethod,
                    {
                      'cash': L.t('Cash', 'كاش'),
                      'zain_cash': L.t('Zain Cash', 'زين كاش'),
                      'cliq': 'CliQ',
                      'card': L.t('Card', 'بطاقة'),
                      'bank_transfer': L.t('Bank Transfer', 'حوالة بنكية'),
                    },
                    (v) => setState(() => _paymentMethod = v),
                  ),

                  SizedBox(height: 3.h),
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
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                color: Hp.ink,
                                strokeWidth: 2,
                              ),
                            )
                          // The button used to sit locked behind a
                          // "Verify phone first" state until the OTP sent to
                          // the player's phone was entered. There is no
                          // verification step any more, so it is simply the
                          // register action.
                          : Text(
                              L.t('Register Player', 'تسجيل اللاعب'),
                              style: TextStyle(
                                color: Hp.ink,
                                fontSize: 16.sp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                  SizedBox(height: 2.h),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────────

  Widget _buildCoachPicker() {
    final coaches =
        ref.watch(adminCoachesProvider(widget.gymId)).asData?.value ?? [];
    final selectedName = _selectedCoach != null
        ? '${_selectedCoach!.firstName ?? ''} ${_selectedCoach!.lastName ?? ''}'
              .trim()
        : null;

    return GestureDetector(
      onTap: () async {
        final picked = await showDialog<UserModel?>(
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
              child: ListView(
                shrinkWrap: true,
                children: [
                  // "No coach" option
                  ListTile(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 2.w,
                      vertical: 0.5.h,
                    ),
                    leading: CircleAvatar(
                      radius: 5.w,
                      backgroundColor: Hp.fill,
                      child: AppGlyph(
                        PhosphorIconsDuotone.userMinus,
                        color: Hp.muted,
                        size: 20.sp,
                      ),
                    ),
                    title: Text(
                      L.t('No coach', 'بدون كوتش'),
                      style: TextStyle(color: Hp.muted, fontSize: 14.sp),
                    ),
                    onTap: () => Navigator.pop(ctx),
                  ),
                  if (coaches.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(4.w),
                      child: Text(
                        L.t('No coaches available', 'لا يوجد كوتشات'),
                        style: TextStyle(
                          color: Hp.muted,
                          fontSize: 13.sp,
                        ),
                      ),
                    ),
                  ...coaches.map((c) {
                    final name = '${c.firstName ?? ''} ${c.lastName ?? ''}'
                        .trim();
                    return ListTile(
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 2.w,
                        vertical: 0.5.h,
                      ),
                      leading: CircleAvatar(
                        radius: 5.w,
                        backgroundColor: const Color(
                          0xFF5BA8FF,
                        ).withValues(alpha: 0.2),
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: TextStyle(
                            color: Hp.blueText,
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
                        style: TextStyle(
                          color: Hp.muted,
                          fontSize: 12.5.sp,
                        ),
                      ),
                      onTap: () => Navigator.pop(ctx, c),
                    );
                  }),
                ],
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
            ],
          ),
        );
        // null means user tapped "No coach" or dismissed — treat as no-coach
        if (picked != null || context.mounted) {
          setState(() => _selectedCoach = picked);
        }
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.6.h),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Row(
          children: [
            AppGlyph(
              PhosphorIconsDuotone.user,
              color: _selectedCoach != null
                  ? Hp.blueText
                  : Hp.muted,
              size: 20.sp,
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                selectedName?.isNotEmpty ?? false
                    ? selectedName!
                    : L.t(
                        'No coach assigned (optional)',
                        'لا يوجد مدرب معيّن (اختياري)',
                      ),
                style: TextStyle(
                  fontSize: 14.sp,
                  color: selectedName?.isNotEmpty ?? false
                      ? Hp.ink
                      : Hp.muted,
                ),
              ),
            ),
            AppGlyph(
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              color: Hp.faint,
              size: 12.sp,
            ),
          ],
        ),
      ),
    );
  }

  // ── Helper widgets ────────────────────────────────────────────────────────────

  Widget _section(String label) => Padding(
    padding: EdgeInsets.only(top: 2.5.h, bottom: 1.h),
    child: Text(
      label,
      style: TextStyle(
        color: Hp.orangeText,
        fontSize: 13.sp,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
      ),
    ),
  );

  Widget _row(List<Widget> children) => Row(
    children:
        children
            .expand((w) => [Expanded(child: w), SizedBox(width: 3.w)])
            .toList()
          ..removeLast(),
  );

  Widget _field(
    TextEditingController ctrl,
    String label, {
    TextInputType type = TextInputType.text,
  }) => TextField(
    controller: ctrl,
    keyboardType: type,
    style: TextStyle(color: Hp.ink, fontSize: 15.sp),
    decoration: InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: Hp.muted, fontSize: 13.sp),
      filled: true,
      fillColor: Hp.fill,
      contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(2.5.w),
        borderSide: BorderSide.none,
      ),
    ),
  );

  Widget _datePicker({
    required String label,
    required DateTime? value,
    required DateTime firstDate,
    required DateTime lastDate,
    required void Function(DateTime) onPick,
  }) {
    final display = value == null
        ? L.t('Tap to select', 'اضغط للاختيار')
        : DateFormat('MMM d, yyyy').format(value);
    return GestureDetector(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value ?? DateTime.now(),
          firstDate: firstDate,
          lastDate: lastDate,
          builder: (ctx, child) => Theme(data: ThemeData.light(), child: child!),
        );
        if (picked != null) onPick(picked);
      },
      child: Container(
        width: double.infinity,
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
              style: TextStyle(color: Hp.muted, fontSize: 13.sp),
            ),
            SizedBox(height: 0.4.h),
            Text(
              display,
              style: TextStyle(
                color: value != null ? Hp.blueText : Hp.muted,
                fontSize: 16.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dropdown(
    String label,
    String current,
    Map<String, String> options,
    void Function(String) onChanged,
  ) => Container(
    padding: EdgeInsets.symmetric(horizontal: 3.w),
    decoration: BoxDecoration(
      color: Hp.fill,
      borderRadius: BorderRadius.circular(2.5.w),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: current,
        isExpanded: true,
        dropdownColor: Hp.fill,
        style: TextStyle(color: Hp.ink, fontSize: 15.sp),
        items: options.entries
            .map(
              (e) => DropdownMenuItem(
                value: e.key,
                child: Text(
                  e.value,
                  style: TextStyle(color: Hp.ink, fontSize: 15.sp),
                ),
              ),
            )
            .toList(),
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    ),
  );
}
