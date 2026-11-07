part of '../members_management_screen.dart';

extension _AddPlayerFormStatePhoneAccepted on _AddPlayerFormState {
  /// The coach's number entry no longer goes through an SMS code.
  ///
  /// It used to: the coach typed the player's phone, an OTP was sent to that
  /// phone, and the coach had to enter the code before the player could be
  /// saved. That is backwards — the phone belongs to the *player*, who is not
  /// in the room, so the coach was left waiting on someone else's SMS to
  /// finish their own data entry.
  ///
  /// The number is now accepted on format alone here, and checked for being
  /// already taken at save time ([_ensurePhoneCanBeUsed]). The player still
  /// proves ownership of the number themselves, through the 2FA screen, the
  /// first time they sign in — that flow is untouched.
  bool get _phoneAccepted =>
      _phoneCtrl.text.trim().isEmpty || _isValidPhoneFormat(_phoneCtrl.text);

  bool get _isEditing => widget.player != null;

  bool get _canRegister =>
      _firstNameCtrl.text.trim().isNotEmpty &&
      _emailCtrl.text.trim().isNotEmpty &&
      (_isEditing || _passwordCtrl.text.length >= 6) &&
      _phoneAccepted &&
      _birthDate != null;

  /// Clears any stale "number already taken" message as soon as the coach
  /// edits the field, and refreshes the save button's enabled state.
  void _resetPhoneVerification() {
    if (_syncingPhoneText) return;
    if (_phoneError == null) {
      _rebuild(() {}); // _canRegister reads the controller directly.
      return;
    }
    _rebuild(() => _phoneError = null);
  }

  bool _isValidPhoneFormat(String raw) {
    final normalized = normalizePhone(raw);
    return RegExp(r'^\+9627[789]\d{7}$').hasMatch(normalized);
  }

  Future<bool> _ensurePhoneCanBeUsed(String normalized) async {
    final key = phoneKey(normalized);
    final ownPhone = phoneKey(normalizePhone(widget.player?.phone ?? ''));
    // Editing this same player's own number is always fine.
    if (key == ownPhone) return true;
    try {
      final recoveryDoc = await FirebaseFirestore.instance
          .collection('accountRecovery')
          .doc(key)
          .get();
      return !recoveryDoc.exists;
    } on FirebaseException catch (e) {
      // permission-denied ⇒ the number already has a recovery record owned by
      // another gym (the scoped accountRecovery rule blocks reading it), so
      // it's taken — treat as unusable rather than surfacing a raw error.
      if (e.code == 'permission-denied') return false;
      rethrow;
    }
  }

  // ── Plan picker ───────────────────────────────────────────────────────────
  Widget _buildPlanPicker() {
    final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId)) ?? '';
    final plansAsync = ref.watch(subscriptionPlansProvider(gymId));
    final plans = plansAsync.asData?.value ?? [];

    // ── Edit mode: pre-select the player's CURRENT plan once plans load ──
    // Without this, _selectedPlan stays null on every edit, _submit() bails
    // out at the "choose a plan" check with a SnackBar hidden behind the
    // bottom sheet — so pressing save silently did nothing and no page ever
    // updated. Matching by name keeps the player's saved amounts untouched;
    // if the saved plan no longer exists we fall back to "custom" with the
    // player's existing end date so the form is always submittable as-is.
    if (_isEditing && !_planPrefillDone && plansAsync.asData != null) {
      _planPrefillDone = true;
      final currentName = widget.player?.subscriptionPlan?.trim() ?? '';
      Map<String, dynamic>? match;
      if (currentName.isNotEmpty) {
        for (final plan in plans) {
          if ((plan['name'] as String? ?? '').trim() == currentName) {
            match = plan;
            break;
          }
        }
      }
      final matched = match;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _rebuild(() {
          if (matched != null) {
            _selectedPlan = matched;
            _useCustomPlan = false;
          } else {
            _selectedPlan = null;
            _useCustomPlan = true;
          }
          _endDate = widget.player?.subscriptionEnd ??
              _startDate.add(
                Duration(days: (matched?['durationDays'] as int?) ?? 30),
              );
        });
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 2.w,
          runSpacing: 1.h,
          children: [
            ...plans.map((plan) {
              final isSelected = !_useCustomPlan &&
                  _selectedPlan != null &&
                  _selectedPlan!['id'] == plan['id'];
              final name  = plan['name'] as String? ?? '';
              final days  = plan['durationDays'] as int? ?? 30;
              final price = (plan['price'] as num?)?.toDouble() ?? 0.0;
              return GestureDetector(
                onTap: () => _rebuild(() {
                  _selectedPlan  = plan;
                  _useCustomPlan = false;
                  _planCtrl.text = name;
                  _durationCtrl.text = (days / 30).round().clamp(1, 999).toString();
                  _totalCtrl.text = price.toStringAsFixed(0);
                  _endDate = _startDate.add(Duration(days: days));
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Hp.blueText
                        : Colors.grey.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected
                          ? Hp.blueText
                          : Colors.grey.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(name,
                          style: TextStyle(
                              color: isSelected ? Colors.white : Hp.ink,
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w700)),
                      Text(
                        L.t('$days days · ${price.toStringAsFixed(0)} JD', '$days يوم · ${price.toStringAsFixed(0)} JD'),
                        style: TextStyle(
                            color: isSelected ? Colors.white70 : Colors.grey,
                            fontSize: 12.sp),
                      ),
                    ],
                  ),
                ),
              );
            }),
            // Custom option
            GestureDetector(
              onTap: () => _rebuild(() {
                _useCustomPlan = true;
                _selectedPlan  = null;
                _planCtrl.text = '';
                _durationCtrl.text = '1';
                _totalCtrl.text = '';
                _endDate = null;
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                decoration: BoxDecoration(
                  color: _useCustomPlan
                      ? Hp.ink
                      : Colors.grey.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _useCustomPlan
                        ? Hp.ink
                        : Colors.grey.withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppGlyph(PhosphorIconsDuotone.pencilSimple,
                        color: _useCustomPlan ? Colors.white : Colors.grey,
                        size: 15.sp),
                    SizedBox(width: 1.w),
                    Text('custom_label'.tr(context),
                        style: TextStyle(
                            color: _useCustomPlan ? Colors.white : Colors.grey,
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ],
        ),

        if (plansAsync.isLoading) ...[
          SizedBox(height: 1.h),
          const Center(child: SizedBox(width: 16, height: 16,
              child: CircularProgressIndicator(strokeWidth: 2))),
        ],

        // Custom plan name field
        if (_useCustomPlan) ...[
          SizedBox(height: 1.2.h),
          TextField(
            controller: _planCtrl,
            decoration: _inputDec('coach_subscription_plan'.tr(context)),
          ),
        ],

        // ── End date display ────────────────────────────────────────────
        SizedBox(height: 1.2.h),
        if (_selectedPlan != null && !_useCustomPlan && _endDate != null) ...[
          Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
            decoration: BoxDecoration(
              color: Colors.green.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const AppGlyph(PhosphorIconsDuotone.calendarCheck,
                    color: Colors.green, size: 22),
                SizedBox(width: 2.w),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('subscription_end_date'.tr(context),
                        style: TextStyle(fontSize: 13.sp, color: Colors.grey)),
                    Text(
                      DateFormat('dd MMM yyyy').format(_endDate!),
                      style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.green.shade700),
                    ),
                  ],
                ),
                const Spacer(),
                Text('automatic_label'.tr(context),
                    style: TextStyle(fontSize: 13.sp, color: Colors.grey)),
              ],
            ),
          ),
        ] else if (_useCustomPlan) ...[
          GestureDetector(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _endDate ?? _startDate.add(const Duration(days: 30)),
                firstDate: _startDate,
                lastDate: DateTime(2100),
              );
              if (picked != null) _rebuild(() => _endDate = picked);
            },
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: _endDate != null
                    ? Hp.blueText.withValues(alpha: 0.07)
                    : Colors.grey.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(2.5.w),
                border: Border.all(
                  color: _endDate != null
                      ? Hp.blueText.withValues(alpha: 0.4)
                      : Colors.grey.withValues(alpha: 0.2),
                ),
              ),
              child: Row(
                children: [
                  AppGlyph(PhosphorIconsDuotone.calendar,
                      color: _endDate != null ? Hp.blueText : Colors.grey,
                      size: 22),
                  SizedBox(width: 2.w),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('subscription_end_date_required'.tr(context),
                          style: TextStyle(fontSize: 13.sp, color: Colors.grey)),
                      Text(
                        _endDate != null
                            ? DateFormat('dd MMM yyyy').format(_endDate!)
                            : 'choose_subscription_end_date'.tr(context),
                        style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w700,
                            color: _endDate != null
                                ? Hp.blueText
                                : Colors.grey),
                      ),
                    ],
                  ),
                  const Spacer(),
                  const AppGlyph(PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                      color: Colors.grey, size: 12),
                ],
              ),
            ),
          ),
        ],

        // Plan summary card
        if (_selectedPlan != null && !_useCustomPlan) ...[
          SizedBox(height: 1.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
            decoration: BoxDecoration(
              color: Hp.blueText.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(color: Hp.blueText.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                const AppGlyph(PhosphorIconsDuotone.identificationCard,
                    color: Hp.blueText, size: 22),
                SizedBox(width: 2.w),
                Expanded(
                  child: Text(
                    '${_selectedPlan!['name']} · '
                    '${_selectedPlan!['durationDays']} ${'day_unit'.tr(context)} · '
                    '${(_selectedPlan!['price'] as num?)?.toStringAsFixed(0) ?? '0'} JD',
                    style: TextStyle(
                        color: Hp.blueText,
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600),
                  ),
                ),
                Text('auto_fill_checked'.tr(context),
                    style: TextStyle(color: Colors.green, fontSize: 13.sp)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  void _submit(BuildContext context) async {
    final weight = double.tryParse(_weightCtrl.text.trim());
    final height = double.tryParse(_heightCtrl.text.trim());
    final bodyFat = double.tryParse(_bodyFatCtrl.text.trim());
    final muscleMass = double.tryParse(_muscleMassCtrl.text.trim());
    final durationMonths = int.tryParse(_durationCtrl.text.trim());
    final totalAmount = double.tryParse(_totalCtrl.text.trim()) ?? 0.0;
    final discountAmount = double.tryParse(_discountCtrl.text.trim()) ?? 0.0;
    final amountPaid = double.tryParse(_paidCtrl.text.trim()) ?? 0.0;

    // Inline errors — a SnackBar renders BEHIND the modal bottom sheet, so
    // these validation failures used to be completely invisible: pressing
    // save just did nothing.
    if (_selectedPlan == null && !_useCustomPlan) {
      _rebuild(() => _errorText = 'choose_plan_or_custom'.tr(context));
      return;
    }

    if (_useCustomPlan && _endDate == null) {
      _rebuild(() => _errorText = 'choose_subscription_end_date'.tr(context));
      return;
    }

    if (_firstNameCtrl.text.trim().isEmpty ||
        _emailCtrl.text.trim().isEmpty ||
        (!_isEditing && _passwordCtrl.text.length < 6) ||
        !_phoneAccepted ||
        _birthDate == null ||
        weight == null ||
        weight <= 0 ||
        height == null ||
        height <= 0 ||
        bodyFat == null ||
        bodyFat <= 0 ||
        muscleMass == null ||
        muscleMass <= 0 ||
        durationMonths == null ||
        durationMonths <= 0) {
      _rebuild(() => _errorText = 'coach_please_fill_required'.tr(context));
      return;
    }

    // The number is no longer proved by SMS, but it still has to be free.
    // This check used to run as part of sending the OTP; without it two
    // players could end up sharing a number, which breaks account recovery
    // (accountRecovery is keyed by phone) for both of them.
    final normalizedPhone = normalizePhone(_phoneCtrl.text);
    if (_phoneCtrl.text.trim().isNotEmpty) {
      final free = await _ensurePhoneCanBeUsed(normalizedPhone);
      if (!mounted || !context.mounted) return;
      if (!free) {
        _rebuild(() {
          _phoneError = 'phone_already_registered'.tr(context);
          _errorText = 'phone_already_registered'.tr(context);
        });
        return;
      }
    }

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    _rebuild(() { _isLoading = true; _errorText = ''; });
    try {
      final successMessage = _isEditing
          ? 'coach_player_updated'.tr(context)
          : '${'coach_player_registered_login'.tr(context)} ${_emailCtrl.text.trim()} / ${_passwordCtrl.text}';
      final input = AddPlayerInput(
        firstName: _firstNameCtrl.text.trim(),
        lastName: _lastNameCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        password: _isEditing ? 'unchanged-password' : _passwordCtrl.text,
        phone: normalizedPhone,
        dateOfBirth: _birthDate!,
        assignedCoachName: _coachNameCtrl.text.trim(),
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
        durationMonths: durationMonths,
        subscriptionEnd: _endDate,
        totalAmount: totalAmount,
        discountAmount: discountAmount,
        amountPaid: amountPaid,
        paymentMethod: _paymentMethod,
        gymCode: _gymCodeCtrl.text.trim(),
      );
      if (_isEditing) {
        await ref
            .read(coachRepositoryProvider)
            .updatePlayer(playerUid: widget.player!.uid, input: input);
      } else {
        // ── Commission payment required before adding player ──────────────
        if (!mounted || !context.mounted) return;
        final gymId = ref.read(currentUserModelProvider).asData?.value?.gymId ?? '';
        final paid = await showCommissionPaymentDialog(
          context: context,
          monthlyPrice: durationMonths > 0
              ? (totalAmount - discountAmount) / durationMonths
              : totalAmount - discountAmount,
          months: durationMonths,
          gymId: gymId,
          playerName: '${input.firstName} ${input.lastName}',
          operationType: 'add_player',
        );
        if (!paid) {
          if (mounted) _rebuild(() => _isLoading = false);
          return;
        }
        // ─────────────────────────────────────────────────────────────────
        await ref.read(coachRepositoryProvider).addPlayer(input);
      }
      if (mounted) {
        // Visible success confirmation (✓) shown ON TOP of the sheet before
        // it closes, so the coach always gets clear feedback that the save
        // actually went through.
        await _showSaveSuccessCheck();
        navigator.pop();
        messenger.showSnackBar(
          SnackBar(
            content: Text(successMessage),
            backgroundColor: Hp.good,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _rebuild(() => _errorText = '$e'.replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) _rebuild(() => _isLoading = false);
    }
  }

  /// Brief animated ✓ overlay confirming the save succeeded.
  Future<void> _showSaveSuccessCheck() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black26,
      builder: (ctx) {
        Future.delayed(const Duration(milliseconds: 900), () {
          if (ctx.mounted && Navigator.of(ctx).canPop()) {
            Navigator.of(ctx).pop();
          }
        });
        return Center(
          child: Material(
            color: Colors.transparent,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.6, end: 1.0),
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutBack,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.15),
                      blurRadius: 24,
                    ),
                  ],
                ),
                child: const AppGlyph(
                  PhosphorIconsDuotone.checkCircle,
                  color: Hp.good,
                  size: 64,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _section(String title) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 11.sp,
          fontWeight: FontWeight.w900,
          color: Hp.muted,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _numberField(TextEditingController controller, String hint) {
    return TextField(
      controller: controller,
      decoration: _inputDec(hint),
      style: _fieldStyle(),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
    );
  }

  Widget _dropdown(
    String label,
    String value,
    Map<String, String> options,
    ValueChanged<String> onChanged,
  ) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: _inputDec(label),
      style: _fieldStyle(),
      dropdownColor: Colors.white,
      items: options.entries
          .map(
            (entry) => DropdownMenuItem(
              value: entry.key,
              child: Text(
                entry.value,
                style: _fieldStyle(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      selectedItemBuilder: (context) => options.values
          .map(
            (label) => Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                label,
                style: _fieldStyle(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: (value) {
        if (value != null) onChanged(value);
      },
    );
  }

  Widget _dateTile({
    required String label,
    required DateTime? value,
    required ValueChanged<DateTime> onPick,
  }) {
    return InkWell(
      onTap: () async {
        final selected = await showDatePicker(
          context: context,
          initialDate: value ?? DateTime.now(),
          firstDate: DateTime(1940),
          lastDate: DateTime(DateTime.now().year + 10),
        );
        if (selected != null) onPick(selected);
      },
      child: InputDecorator(
        decoration: _inputDec(label),
        child: Text(
          value == null ? 'coach_select_date'.tr(context) : _dateText(value),
          style: TextStyle(fontSize: 14.sp, color: Hp.ink),
        ),
      ),
    );
  }

  String _dateText(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  String _numberText(num? value) {
    if (value == null) return '';
    if (value == 0) return '';
    if (value % 1 == 0) return value.toInt().toString();
    return value.toString();
  }

  int _durationMonths(UserModel player) {
    final start = player.subscriptionStart;
    final end = player.subscriptionEnd;
    if (start == null || end == null || !end.isAfter(start)) return 1;
    final months = (end.year - start.year) * 12 + end.month - start.month;
    return months <= 0 ? 1 : months;
  }
}
