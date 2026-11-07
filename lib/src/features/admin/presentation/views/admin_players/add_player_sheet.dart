part of '../admin_players_view.dart';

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

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
