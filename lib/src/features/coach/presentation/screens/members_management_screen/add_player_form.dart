part of '../members_management_screen.dart';

class AddPlayerForm extends ConsumerStatefulWidget {
  final UserModel? player;

  const AddPlayerForm({super.key, this.player});

  @override
  ConsumerState<AddPlayerForm> createState() => _AddPlayerFormState();
}

class _AddPlayerFormState extends ConsumerState<AddPlayerForm> {
  final _firstNameCtrl = TextEditingController();

  final _lastNameCtrl = TextEditingController();

  final _emailCtrl = TextEditingController();

  // Pre-filled with a UNIQUE, securely-generated password per new player —
  // NOT a shared constant. The old default ('Nexus2026!') meant most coaches
  // never changed it, so a large share of player accounts across every gym
  // shared one password that was also sitting in the source code — anyone who
  // knew a new player's email could log into their account. The coach can
  // still edit this field freely; it's just a safe default instead of a
  // known one.
  final _passwordCtrl = TextEditingController(text: _generateInitialPassword());

  // Cryptographically secure default. Avoids ambiguous characters (0/O, 1/l/I)
  // so it stays easy to read aloud / type when the coach hands it to the player.
  static String _generateInitialPassword() {
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final rnd = Random.secure();
    return List.generate(10, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  final _phoneCtrl = TextEditingController();

  final _coachNameCtrl = TextEditingController();

  // Filled from the current coach's own gym in initState (new player) or from
  // the player record (editing) — no hardcoded gym default.
  final _gymCodeCtrl = TextEditingController();

  final _weightCtrl = TextEditingController();

  final _heightCtrl = TextEditingController();

  final _bodyFatCtrl = TextEditingController();

  final _muscleMassCtrl = TextEditingController();

  final _durationCtrl = TextEditingController(text: '1');

  final _planCtrl = TextEditingController(text: 'Standard');

  final _totalCtrl = TextEditingController();

  // ── Plan picker ───────────────────────────────────────────────────────────
  Map<String, dynamic>? _selectedPlan;

  bool _useCustomPlan = false;

  bool _planPrefillDone = false;

  DateTime? _endDate;

  final _discountCtrl = TextEditingController(text: '0');

  final _paidCtrl = TextEditingController();

  DateTime? _birthDate;

  DateTime _startDate = DateTime.now();

  String _goal = 'build_muscle';

  String _gender = 'male';

  String _fitnessLevel = 'beginner';

  String _trainingMode = 'gym_only';

  String _paymentMethod = 'cash';

  bool _isLoading = false;

  bool _obscurePassword = true;

  String _errorText = '';

  final bool _syncingPhoneText = false;

  String? _phoneError;

  @override
  void initState() {
    super.initState();
    final player = widget.player;
    _phoneCtrl.addListener(_resetPhoneVerification);
    if (player == null) {
      // New player: default the gym code to the CURRENT coach's own gym
      // instead of a hardcoded '1001' (which only ever matched a single gym
      // and silently mis-tagged players in every other gym). Falls back to
      // blank if the coach model isn't loaded yet — the coach can still type
      // it, and addPlayer() re-resolves/validates the gym server-side anyway.
      final coach = ref.read(currentUserModelProvider).value;
      _gymCodeCtrl.text = coach?.gymCode ?? coach?.gymId ?? '';
      // The coach adding this player IS the responsible coach, so prefill
      // their own name automatically instead of making them type it.
      _coachNameCtrl.text = [
        coach?.firstName?.trim(),
        coach?.lastName?.trim(),
      ].where((p) => p != null && p.isNotEmpty).join(' ');
      return;
    }

    _firstNameCtrl.text = player.firstName ?? '';
    _lastNameCtrl.text = player.lastName ?? '';
    _emailCtrl.text = player.email;
    _passwordCtrl.clear();
    _phoneCtrl.text = player.phone ?? '';
    _coachNameCtrl.text = player.assignedCoachName ?? '';
    _gymCodeCtrl.text = player.gymCode ?? player.gymId ?? '1001';
    _weightCtrl.text = _numberText(player.weight);
    _heightCtrl.text = _numberText(player.height);
    _bodyFatCtrl.text = _numberText(player.bodyFat);
    _muscleMassCtrl.text = _numberText(player.muscleMass);
    _birthDate = player.dateOfBirth;
    _startDate = player.subscriptionStart ?? DateTime.now();
    _durationCtrl.text = _durationMonths(player).toString();
    _planCtrl.text = player.subscriptionPlan ?? 'Standard';
    _totalCtrl.text = _numberText(player.totalAmount);
    _discountCtrl.text = _numberText(player.discountAmount);
    _paidCtrl.text = _numberText(player.amountPaid);
    // Whatever an older screen saved lands on one of the five goals.
    final g = canonicalBodyGoal(player.goal);
    _goal = g.isEmpty ? 'build_muscle' : g;
    // Case-blind: the player's own sheet saves 'Intermediate' / 'Male', and
    // an exact match fell back to 'beginner' / 'male' — so a coach saving
    // this form for any other reason reset the player's level.
    final gd = canonicalGender(player.gender);
    _gender = gd.isEmpty ? 'male' : gd;
    final lv = canonicalBodyLevel(player.fitnessLevel);
    _fitnessLevel = lv.isEmpty ? 'beginner' : lv;
    _trainingMode = _validValue(player.trainingMode, const {
      'gym_only',
      'home_only',
      'hybrid',
    }, 'gym_only');
    _paymentMethod = _validValue(player.paymentMethod, const {
      'cash',
      'zain_cash',
      'cliq',
      'card',
      'bank_transfer',
    }, 'cash');
  }

  @override
  void dispose() {
    _phoneCtrl.removeListener(_resetPhoneVerification);
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _phoneCtrl.dispose();
    _coachNameCtrl.dispose();
    _gymCodeCtrl.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _bodyFatCtrl.dispose();
    _muscleMassCtrl.dispose();
    _durationCtrl.dispose();
    _planCtrl.dispose();
    _totalCtrl.dispose();
    _discountCtrl.dispose();
    _paidCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lightTextTheme = ThemeData.light().textTheme.apply(
      bodyColor: Hp.ink,
      displayColor: Hp.ink,
    );
    return Theme(
      data: Theme.of(context).copyWith(
        brightness: Brightness.light,
        textTheme: lightTextTheme,
        inputDecorationTheme: const InputDecorationTheme(),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(5.w, 1.5.h, 5.w, 2.h),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      backgroundColor: Hp.fill,
                      fixedSize: Size(10.w, 10.w),
                    ),
                    icon: const AppGlyph(
                      PhosphorIconsDuotone.caretLeft, matchTextDirection: true,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      _isEditing
                          ? 'coach_edit_player'.tr(context)
                          : 'coach_register_new_player'.tr(context),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  SizedBox(width: 10.w, height: 10.w),
                ],
              ),
              SizedBox(height: 2.h),
              _section('coach_account'.tr(context)),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _firstNameCtrl,
                      decoration: _inputDec('coach_first_name_req'.tr(context)),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: TextField(
                      controller: _lastNameCtrl,
                      decoration: _inputDec('coach_last_name'.tr(context)),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.2.h),
              TextField(
                controller: _emailCtrl,
                decoration: _inputDec(
                  _isEditing
                      ? 'coach_login_email_no_change'.tr(context)
                      : 'coach_email_req'.tr(context),
                ),
                enabled: !_isEditing,
                keyboardType: TextInputType.emailAddress,
              ),
              SizedBox(height: 1.2.h),
              if (!_isEditing) ...[
                TextField(
                  controller: _passwordCtrl,
                  // Masked by default so the auto-generated password isn't
                  // shoulder-surfable on screen; the coach can reveal it with
                  // the eye toggle when they need to read it to the player.
                  obscureText: _obscurePassword,
                  decoration:
                      _inputDec('coach_login_password_req'.tr(context)).copyWith(
                    suffixIcon: IconButton(
                      icon: AppGlyph(
                        _obscurePassword
                            ? PhosphorIconsDuotone.eyeSlash
                            : PhosphorIconsDuotone.eye,
                        color: Hp.muted,
                      ),
                      onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                ),
                SizedBox(height: 1.2.h),
              ],
              TextField(
                controller: _phoneCtrl,
                style: _fieldStyle(),
                decoration: _inputDec('coach_phone_req'.tr(context)).copyWith(
                  suffixIcon: _phoneCtrl.text.trim().isNotEmpty &&
                          _isValidPhoneFormat(_phoneCtrl.text)
                      ? const AppGlyph(
                          PhosphorIconsDuotone.checkCircle,
                          color: Hp.good,
                        )
                      : null,
                  errorText: _phoneError,
                ),
                keyboardType: TextInputType.phone,
              ),
              SizedBox(height: 1.h),
              SizedBox(height: 1.2.h),
              _dateTile(
                label: 'coach_birth_date_req'.tr(context),
                value: _birthDate,
                onPick: (date) => setState(() => _birthDate = date),
              ),
              SizedBox(height: 2.h),
              _section('coach_responsible_coach'.tr(context)),
              Row(
                children: [
                  Expanded(
                    // Auto-filled with the logged-in coach's own name — the
                    // coach is the responsible coach, so this is read-only
                    // rather than a free-text field they have to type.
                    child: TextField(
                      controller: _coachNameCtrl,
                      readOnly: true,
                      decoration: _inputDec(
                        'coach_coach_name_resp_person'.tr(context),
                      ).copyWith(
                        suffixIcon: const AppGlyph(
                          PhosphorIconsDuotone.user,
                          color: Hp.muted,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: TextField(
                      controller: _gymCodeCtrl,
                      decoration: _inputDec('coach_gym_code_req'.tr(context)),
                      keyboardType: TextInputType.text,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 2.h),
              _section('coach_body_metrics'.tr(context)),
              Row(
                children: [
                  Expanded(
                    child: _numberField(
                      _weightCtrl,
                      'coach_weight_kg_req'.tr(context),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _numberField(
                      _heightCtrl,
                      'coach_height_cm_req'.tr(context),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  Expanded(
                    child: _numberField(
                      _bodyFatCtrl,
                      'coach_body_fat_req'.tr(context),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _numberField(
                      _muscleMassCtrl,
                      'coach_muscle_kg_req'.tr(context),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 2.h),
              _section('coach_goal_training'.tr(context)),
              Row(
                children: [
                  Expanded(
                    child: _dropdown(
                      'coach_goal'.tr(context),
                      _goal,
                      // The five goals — the same list the player and the
                      // admin choose from (body_data.dart).
                      {for (final g in kBodyGoals) g: bodyGoalLabel(g)},
                      (value) => setState(() => _goal = value),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _dropdown(
                      'coach_gender'.tr(context),
                      _gender,
                      {
                        'male': 'coach_male'.tr(context),
                        'female': 'coach_female'.tr(context),
                      },
                      (value) => setState(() => _gender = value),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  Expanded(
                    child: _dropdown(
                      'coach_level'.tr(context),
                      _fitnessLevel,
                      {
                        'beginner': 'coach_beginner'.tr(context),
                        'intermediate': 'coach_intermediate'.tr(context),
                        'advanced': 'coach_advanced'.tr(context),
                      },
                      (value) => setState(() => _fitnessLevel = value),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _dropdown(
                      'coach_training_mode'.tr(context),
                      _trainingMode,
                      {
                        'gym_only': 'coach_gym_only'.tr(context),
                        'home_only': 'coach_home_only'.tr(context),
                        'hybrid': 'coach_hybrid'.tr(context),
                      },
                      (value) => setState(() => _trainingMode = value),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 2.h),
              _section('coach_subscription_payment'.tr(context)),
              _buildPlanPicker(),
              SizedBox(height: 1.2.h),
              _dateTile(
                label: 'coach_start_date'.tr(context),
                value: _startDate,
                onPick: (date) {
                  setState(() => _startDate = date);
                  // Recalc end date if a plan is selected
                  if (_selectedPlan != null && !_useCustomPlan) {
                    final days = _selectedPlan!['durationDays'] as int? ?? 30;
                    setState(() => _endDate = date.add(Duration(days: days)));
                  }
                },
              ),
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  Expanded(
                    child: _numberField(
                      _durationCtrl,
                      'coach_duration_months_req'.tr(context),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _numberField(
                      _totalCtrl,
                      'coach_total_amount'.tr(context),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  Expanded(
                    child: _numberField(
                      _discountCtrl,
                      'coach_discount'.tr(context),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _numberField(
                      _paidCtrl,
                      'coach_paid_now'.tr(context),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.2.h),
              _dropdown(
                'coach_payment_method'.tr(context),
                _paymentMethod,
                {
                  'cash': 'coach_cash'.tr(context),
                  'zain_cash': 'coach_zain_cash'.tr(context),
                  'cliq': 'coach_cliq'.tr(context),
                  'card': 'coach_card'.tr(context),
                  'bank_transfer': 'coach_bank_transfer'.tr(context),
                },
                (value) => setState(() => _paymentMethod = value),
              ),
              SizedBox(height: 3.h),
              // Inline error message (shows inside the sheet, not behind it)
              if (_errorText.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(
                      horizontal: 4.w, vertical: 1.2.h),
                  margin: EdgeInsets.only(bottom: 1.5.h),
                  decoration: BoxDecoration(
                    color: Hp.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(3.w),
                    border: Border.all(
                        color: Hp.danger.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const AppGlyph(PhosphorIconsDuotone.warningCircle,
                          color: Hp.danger, size: 18),
                      SizedBox(width: 2.w),
                      Expanded(
                        child: Text(
                          _errorText,
                          style: TextStyle(
                              color: Hp.danger,
                              fontSize: 11.sp,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isLoading || !_canRegister
                      ? null
                      : () => _submit(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    disabledBackgroundColor: Hp.fill,
                    elevation: 0,
                    padding: EdgeInsets.symmetric(vertical: 2.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: NxRadius.mdAll,
                    ),
                  ),
                  child: _isLoading
                      ? SizedBox(
                          width: 4.w,
                          height: 4.w,
                          child: const CircularProgressIndicator(
                            color: Hp.ink,
                            strokeWidth: 2,
                          ),
                        )
                      : Text(
                          _isEditing
                              ? 'coach_save_player'.tr(context)
                              : 'coach_register_player'.tr(context),
                          style: TextStyle(
                            fontSize: 14.sp,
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
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}

enum _MemberFilter { all, owes, expiring, expired }

enum _StatusKind { active, expiring, expired }

/// Where a member's subscription stands, and the colours that say so.
class _MemberStatus {
  const _MemberStatus(this.kind, this.daysLeft);

  factory _MemberStatus.of(UserModel m) {
    final now = DateTime.now();
    final daysLeft = (m.subscriptionEnd ?? now).difference(now).inDays;
    if (daysLeft < 0) return _MemberStatus(_StatusKind.expired, daysLeft);
    if (daysLeft <= 3) return _MemberStatus(_StatusKind.expiring, daysLeft);
    return _MemberStatus(_StatusKind.active, daysLeft);
  }

  final _StatusKind kind;
  final int daysLeft;

  Color get color => switch (kind) {
        _StatusKind.active => Hp.good,
        _StatusKind.expiring => Hp.orange,
        _StatusKind.expired => Hp.danger,
      };

  Color get textColor => switch (kind) {
        _StatusKind.active => Hp.goodText,
        _StatusKind.expiring => Hp.orangeText,
        _StatusKind.expired => Hp.danger,
      };
}
