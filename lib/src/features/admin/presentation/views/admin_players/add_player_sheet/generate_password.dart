part of '../../admin_players_view.dart';

extension _AddPlayerSheetStateGeneratePassword on _AddPlayerSheetState {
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
      _rebuild(() {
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
                  _rebuild(() {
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
                _rebuild(() {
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
              if (picked != null) _rebuild(() => _endDate = picked);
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


    _rebuild(() => _saving = true);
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
      // (not when the super admin adds the player — that's the platform.)
      if (!mounted) return;
      final monthlyPriceCalc = duration > 0
          ? (totalAmount - discount) / duration
          : totalAmount - discount;
      final commissionPaidOk = widget.bySuperAdmin ||
          await showCommissionPaymentDialog(
        context: context,
        monthlyPrice: monthlyPriceCalc,
        months: duration,
        gymId: widget.gymId,
        playerName: '${_firstCtrl.text.trim()} ${_lastCtrl.text.trim()}'.trim(),
        operationType: 'add_player',
      );
      if (!commissionPaidOk) {
        if (mounted) _rebuild(() => _saving = false);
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
      if (mounted) _rebuild(() => _saving = false);
    }
  }
}
