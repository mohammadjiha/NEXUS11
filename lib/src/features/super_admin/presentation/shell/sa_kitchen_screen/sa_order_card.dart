part of '../sa_kitchen_screen.dart';

final _saVendorProvider = StreamProvider.autoDispose
    .family<MealVendor?, String>((ref, vid) {
      return FirebaseFirestore.instance
          .collection('vendors')
          .doc(vid)
          .snapshots()
          .map((d) => d.exists ? MealVendor.fromMap(d.id, d.data()!) : null);
    });

/// Same query as the kitchen's own board (its composite index already exists).
final _saVendorOrdersProvider = StreamProvider.autoDispose
    .family<List<MealOrder>, String>((ref, vid) {
      return FirebaseFirestore.instance
          .collection('mealOrders')
          .where('vendorId', isEqualTo: vid)
          .orderBy('createdAt', descending: true)
          .limit(200)
          .snapshots()
          .map((q) => q.docs.map((d) => MealOrder.fromMap(d.id, d.data())).toList());
    });

/// Every open dispute, all kitchens. A single equality — no index needed.
final saDisputesProvider = StreamProvider.autoDispose<List<MealOrder>>((ref) {
  return FirebaseFirestore.instance
      .collection('mealOrders')
      .where('receipt', isEqualTo: 'disputed')
      .limit(100)
      .snapshots()
      .map((q) => q.docs.map((d) => MealOrder.fromMap(d.id, d.data())).toList()
        ..sort((a, b) => (b.receiptAt ?? DateTime(0)).compareTo(a.receiptAt ?? DateTime(0))));
});

String _money(double v) =>
    v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);

String _when(DateTime? d) => d == null
    ? ''
    : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

Color _statusColor(MealOrderStatus s) => switch (s) {
  MealOrderStatus.placed => Ax.orangeText,
  MealOrderStatus.accepted || MealOrderStatus.preparing => Ax.blueText,
  MealOrderStatus.ready => Ax.goodText,
  MealOrderStatus.outForDelivery => Ax.blueText,
  MealOrderStatus.delivered => Ax.goodText,
  MealOrderStatus.cancelled => Ax.muted,
};

Future<void> _call(String phone) async {
  final p = phone.replaceAll(RegExp(r'[^0-9+]'), '');
  if (p.isEmpty) return;
  await launchUrl(Uri.parse('tel:$p'));
}

// ── One kitchen ──────────────────────────────────────────────────────────────

class SaOrderCard extends StatelessWidget {
  const SaOrderCard({super.key, required this.order, this.kitchenName});
  final MealOrder order;
  final String? kitchenName;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final disputed = o.receipt == MealReceipt.disputed;
    return Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: Container(
        decoration: Ax.card,
        padding: EdgeInsets.all(3.5.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text(
                  kitchenName ?? o.playerName,
                  style: TextStyle(
                      fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink),
                ),
              ),
              SaPill(
                disputed ? L.t('Report: not delivered', 'بلاغ: ما وصل') : o.status.labelFor(L.isAr),
                color: disputed ? Ax.danger : _statusColor(o.status),
              ),
            ]),
            SizedBox(height: 0.4.h),
            Text(
              [
                if (kitchenName != null) o.playerName,
                o.summaryFor(true),
                L.t('${_money(o.totalAmount)} JD', '${_money(o.totalAmount)} د.أ'),
              ].join(' · '),
              style: TextStyle(fontSize: 14.sp, color: Ax.inkSoft),
            ),
            Text(
              [
                _when(o.createdAt),
                if (o.address.isNotEmpty) o.address,
              ].join(' · '),
              style: TextStyle(fontSize: 13.5.sp, color: Ax.muted),
            ),
            if (o.allergies.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: 0.4.h),
                child: Text(L.t('Allergies: ${o.allergies}', 'حساسية: ${o.allergies}'),
                    style: TextStyle(fontSize: 13.5.sp, color: Ax.danger)),
              ),
            if (disputed && o.disputeNote.isNotEmpty)
              Container(
                width: double.infinity,
                margin: EdgeInsets.only(top: 0.8.h),
                padding: EdgeInsets.all(2.5.w),
                decoration: BoxDecoration(
                  color: Ax.dangerBg,
                  borderRadius: BorderRadius.circular(2.5.w),
                ),
                child: Text('«${o.disputeNote}»',
                    style: TextStyle(fontSize: 14.sp, color: Ax.ink)),
              ),
            if (o.rating > 0)
              Padding(
                padding: EdgeInsets.only(top: 0.4.h),
                child: Text(
                  '${'★' * o.rating}${o.ratingComment.isNotEmpty ? ' — ${o.ratingComment}' : ''}',
                  style: TextStyle(fontSize: 13.5.sp, color: Ax.orangeText),
                ),
              ),
            if (o.phone.isNotEmpty || disputed) ...[
              SizedBox(height: 0.8.h),
              Wrap(spacing: 2.w, runSpacing: 0.6.h, children: [
                if (o.phone.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => _call(o.phone),
                    icon: const Icon(Icons.call_rounded, size: 18),
                    label: Text(L.t('Call the player', 'اتصل باللاعب')),
                  ),
                if (disputed) ...[
                  OutlinedButton(
                    onPressed: () => _resolve(context, delivered: true),
                    child: Text(L.t('It was delivered', 'طلع واصل')),
                  ),
                  OutlinedButton(
                    onPressed: () => _resolve(context, delivered: false),
                    style: OutlinedButton.styleFrom(foregroundColor: Ax.danger),
                    child: Text(L.t('Not delivered — cancel the order', 'ما وصل — ألغِ الطلب')),
                  ),
                ],
              ]),
            ],
          ],
        ),
      ),
    );
  }

  /// Settles a dispute with the values the order already knows:
  /// - it did arrive → receipt `confirmed` (as if the player had confirmed;
  ///   the player can then rate it).
  /// - it never arrived → status `cancelled`, so it drops out of the kitchen's
  ///   sales and our commission, which only count `delivered`.
  Future<void> _resolve(BuildContext context, {required bool delivered}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(delivered ? L.t('Was the order delivered?', 'الطلب وصل؟') : L.t('Cancel the order?', 'إلغاء الطلب؟')),
        content: Text(delivered
            ? L.t('The report is closed and the order counts as delivered.', 'البلاغ بيتسكّر والطلب بيحسب واصل.')
            : L.t("The order is cancelled and removed from the kitchen's sales and our commission. Refund the player if they paid.", 'الطلب بيصير ملغى وبيطلع من مبيعات المطبخ وعمولتنا. رجّع المصاري للاعب إذا كان دافع.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Back', 'رجوع'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Confirm', 'تأكيد'))),
        ],
      ),
    );
    if (ok != true) return;
    final ref = FirebaseFirestore.instance.collection('mealOrders').doc(order.id);
    try {
      await ref.update(delivered
          ? {
              'receipt': 'confirmed',
              'receiptAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
              'resolvedBy': 'super_admin',
            }
          : {
              'status': 'cancelled',
              'updatedAt': FieldValue.serverTimestamp(),
              'resolvedBy': 'super_admin',
            });
      if (context.mounted) AppSnackbar.auto(context, L.t('Done ✅', 'تم ✅'));
    } catch (e) {
      if (context.mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
    }
  }
}

// ── Disputes, all kitchens ───────────────────────────────────────────────────

class SaDisputesScreen extends ConsumerWidget {
  const SaDisputesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(saDisputesProvider);
    final vendors = ref.watch(saVendorsProvider).asData?.value ?? const [];
    final nameOf = {for (final v in vendors) v['id'] as String: v['name'] as String? ?? ''};
    // A cancelled order has been settled even though receipt stays disputed.
    final list = (async.asData?.value ?? const <MealOrder>[])
        .where((o) => o.status != MealOrderStatus.cancelled)
        .toList();
    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
SaHero(
            title: L.t('Order reports', 'بلاغات الطلبات'),
            subtitle: L.t("${list.length} orders the player says didn't arrive", '${list.length} طلب اللاعب بيقول ما وصل'),
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
Expanded(child: CustomScrollView(slivers: [
        if (async.isLoading)
          const SliverFillRemaining(
              child: SkeletonListPage())
        else if (list.isEmpty)
          SliverFillRemaining(child: Center(child: Text(L.t('No reports ✅', 'ما في بلاغات ✅'))))
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
            sliver: SliverList.builder(
              itemCount: list.length,
              itemBuilder: (_, i) => SaOrderCard(
                order: list[i],
                kitchenName: nameOf[list[i].vendorId] ?? list[i].vendorId,
              ),
            ),
          ),
      ])),
]),
    );
  }
}

// ── New kitchen ──────────────────────────────────────────────────────────────

class SaNewKitchenSheet extends StatefulWidget {
  const SaNewKitchenSheet({super.key});

  @override
  State<SaNewKitchenSheet> createState() => _SaNewKitchenSheetState();
}

class _SaNewKitchenSheetState extends State<SaNewKitchenSheet> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _loginPhone = TextEditingController();
  final _phone = TextEditingController();
  final _policy = TextEditingController();
  String _cycle = 'weekly';
  String _method = 'cash';
  final _desc = TextEditingController();
  final _areas = TextEditingController();
  final _comm = TextEditingController(text: '10');
  final _min = TextEditingController(text: '0');
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _result;

  Future<void> _create() async {
    if (_name.text.trim().isEmpty ||
        (_loginPhone.text.trim().isEmpty && _email.text.trim().isEmpty)) {
      setState(() => _error = L.t('The name and sign-in number are required', 'الاسم ورقم الدخول مطلوبين'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('createMealVendor')
          .call({
            'name': _name.text.trim(),
            'loginPhone': _loginPhone.text.trim(),
            'email': _email.text.trim(),
            'settlementCycle': _cycle,
            'settlementMethod': _method,
            'cancellationPolicy': _policy.text.trim(),
            'phone': _phone.text.trim(),
            'description': _desc.text.trim(),
            'areas': _areas.text
                .split(RegExp('[,،]'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList(),
            'commissionPercent': double.tryParse(_comm.text.trim()) ?? 0,
            'minOrderAmount': double.tryParse(_min.text.trim()) ?? 0,
          });
      setState(() => _result = Map<String, dynamic>.from(res.data as Map));
    } on FirebaseFunctionsException catch (e) {
      setState(() => _error = e.message ?? e.code);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      padding: EdgeInsets.fromLTRB(
          5.w, 2.4.h, 5.w, MediaQuery.of(context).viewInsets.bottom + 3.h),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(r == null ? L.t('New kitchen', 'مطبخ جديد') : L.t('Kitchen created ✅', 'انعمل المطبخ ✅'),
                style: TextStyle(
                    fontSize: 18.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            SizedBox(height: 1.6.h),
            if (r == null) ...[
              TextField(controller: _name, decoration: InputDecoration(labelText: L.t('Kitchen name *', 'اسم المطبخ *'))),
              TextField(
                  controller: _loginPhone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                      labelText: L.t('Kitchen sign-in number *', 'رقم دخول المطبخ *'),
                      helperText: L.t('They sign in with it by SMS code — it must not be used by another account', 'بيدخل فيه برمز SMS — لازم يكون مش مستعمل بحساب تاني'))),
              TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                      labelText: L.t('Email (optional)', 'إيميل (اختياري)'),
                      helperText: L.t('Only if you also want email and password sign-in', 'بس إذا بدك دخول بإيميل وكلمة سر كمان'))),
              TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(labelText: L.t('Kitchen number for players', 'رقم المطبخ للاعبين'))),
              TextField(controller: _desc, decoration: InputDecoration(labelText: L.t('Description', 'الوصف'))),
              TextField(
                  controller: _areas,
                  decoration: InputDecoration(labelText: L.t('Areas (comma separated)', 'المناطق (بفاصلة)'))),
              Row(children: [
                Expanded(
                  child: TextField(
                      controller: _comm,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: L.t('Commission %', 'العمولة %'))),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: TextField(
                      controller: _min,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: L.t('Minimum order JD', 'أقل طلب د.أ'))),
                ),
              ]),
              SizedBox(height: 1.6.h),
              Text(L.t('Contract terms', 'شروط العقد'),
                  style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
              SizedBox(height: 0.6.h),
              Wrap(spacing: 2.w, children: [
                for (final e in {'weekly': L.t('Weekly', 'أسبوعي'), 'biweekly': L.t('Every two weeks', 'كل أسبوعين'), 'monthly': L.t('Monthly', 'شهري')}.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _cycle == e.key,
                    selectedColor: Ax.orangeBg,
                    onSelected: (_) => setState(() => _cycle = e.key),
                  ),
              ]),
              Wrap(spacing: 2.w, children: [
                for (final e in {'cash': L.t('Cash', 'نقداً'), 'bank': L.t('Bank transfer', 'تحويل بنكي'), 'cliq': 'CliQ'}.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _method == e.key,
                    selectedColor: Ax.orangeBg,
                    onSelected: (_) => setState(() => _method = e.key),
                  ),
              ]),
              TextField(
                  controller: _policy,
                  maxLines: 3,
                  decoration: InputDecoration(
                      labelText: L.t('Cancellation policy (optional)', 'سياسة الإلغاء (اختياري)'),
                      hintText: L.t('An order can be cancelled before the kitchen accepts it…', 'الطلب بينلغى قبل ما يقبله المطبخ…'))),
              if (_error != null)
                Padding(
                  padding: EdgeInsets.only(top: 1.h),
                  child: Text(_error!, style: const TextStyle(color: Ax.danger)),
                ),
              SizedBox(height: 2.h),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Ax.orange,
                  padding: EdgeInsets.symmetric(vertical: 1.6.h),
                ),
                onPressed: _busy ? null : _create,
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : Text(L.t('Create', 'إنشاء')),
              ),
            ] else ...[
              if ('${r['loginPhone'] ?? ''}'.isNotEmpty)
                _line(L.t('Sign-in number', 'رقم الدخول'), '\u2066${r['loginPhone']}\u2069', big: true),
              if ('${r['email'] ?? ''}'.isNotEmpty) _line(L.t('Email', 'الإيميل'), '${r['email']}'),
              if ('${r['password'] ?? ''}'.isNotEmpty)
                _line(L.t('Temporary password', 'كلمة السر المؤقتة'), '${r['password']}', big: true),
              _line(L.t('Kitchen code (in the club code field)', 'كود المطبخ (بخانة كود النادي)'), '${r['joinCode'] ?? '111111'}',
                  big: true),
              SizedBox(height: 1.h),
              Text(L.t('The kitchen is hidden from players until it finishes the wizard and you activate it.', 'المطبخ مخفي عن اللاعبين لحد ما يخلّص المعالج وتفعّله إنت.'),
                  style: TextStyle(color: Ax.orangeText, fontSize: 14.sp)),
              SizedBox(height: 2.h),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Ax.orange),
                icon: const Icon(Icons.copy_rounded),
                label: Text(L.t('Copy the message for the kitchen', 'انسخ الرسالة للمطبخ')),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(
                      text: '${r['loginPhone'] ?? ''}'.isNotEmpty
                          ? L.t("Hi! Your NEXUS kitchen account is ready:\n1) Download the NEXUS app\n2) In the club code field, type: ${r['joinCode'] ?? '111111'}\n3) Enter your number ${r['loginPhone']} and you'll get an SMS code\n4) Fill in the kitchen details and menu, accept the terms and send it for review\nAs soon as we activate it, players can see you.", 'أهلاً! حساب مطبخك على NEXUS جاهز:\n'
                              '1) نزّل تطبيق NEXUS\n'
                              '2) بخانة كود النادي اكتب: ${r['joinCode'] ?? '111111'}\n'
                              '3) اكتب رقمك ${r['loginPhone']} ورح يوصلك رمز SMS\n'
                              '4) عبّي بيانات المطبخ والقائمة ووافق على الشروط وابعتها للمراجعة\n'
                              'أول ما نفعّلها بتصير ظاهر للاعبين.')
                          : L.t("Hi! Your NEXUS kitchen account is ready:\n1) Download the NEXUS app\n2) In the club code field, type: ${r['joinCode'] ?? '111111'}\n3) Email: ${r['email'] ?? ''}\n4) Temporary password: ${r['password'] ?? ''}\nYou'll be asked to change it when you sign in.", 'أهلاً! حساب مطبخك على NEXUS جاهز:\n'
                              '1) نزّل تطبيق NEXUS\n'
                              '2) بخانة كود النادي اكتب: ${r['joinCode'] ?? '111111'}\n'
                              '3) الإيميل: ${r['email'] ?? ''}\n'
                              '4) كلمة السر المؤقتة: ${r['password'] ?? ''}\n'
                              'رح يطلب منك تغيّرها أول ما تدخل.')));
                  if (context.mounted) AppSnackbar.auto(context, L.t('Copied ✅', 'انسخت ✅'));
                },
              ),
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(L.t('OK', 'تمام'))),
            ],
          ],
        ),
      ),
    );
  }

  Widget _line(String k, String v, {bool big = false}) => Padding(
    padding: EdgeInsets.only(bottom: 1.h),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(k, style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
      SelectableText(v,
          style: TextStyle(
            fontSize: big ? 20.sp : 14.sp,
            fontWeight: FontWeight.w900,
            letterSpacing: big ? 1.5 : 0,
            color: Ax.ink,
          )),
    ]),
  );
}

// ── Money with one kitchen ───────────────────────────────────────────────────
//
// Players pay the kitchen in cash, so the kitchen owes NEXUS the commission
// frozen on each delivered order. «سجّل تسوية» records what it paid; the
// kitchen sees the same list in its own «المالية» tab (read-only there).

class _SaKitchenFinance extends ConsumerWidget {
  const _SaKitchenFinance({required this.vendorId});
  final String vendorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(vendorDeliveredOrdersProvider(vendorId)).asData?.value ?? const [];
    final settlements = ref.watch(vendorSettlementsProvider(vendorId)).asData?.value ?? const [];
    final month = vendorTotals(orders.where((o) => inFinancePeriod(o, FinancePeriod.month)));
    final life = vendorTotals(orders);
    final settled = settlements.fold<double>(0, (s, e) => s + e.amount);
    final owed = life.commission - settled;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SaSectionTitle(L.t('Finance', 'المالية')),
      SaCard(children: [
        SaTile(
          icon: Icons.calendar_month_rounded,
          title: L.t('This month: ${month.orders} orders · ${vendorMoney(month.gross)} JD', 'هالشهر: ${month.orders} طلب · ${vendorMoney(month.gross)} د.أ'),
          subtitle: L.t('Our commission ${vendorMoney(month.commission)} JD · kitchen net ${vendorMoney(month.gross - month.commission)} JD', 'عمولتنا ${vendorMoney(month.commission)} د.أ · صافي المطبخ ${vendorMoney(month.gross - month.commission)} د.أ'),
        ),
        SaTile(
          icon: Icons.account_balance_wallet_rounded,
          color: owed > 0.004 ? Ax.orangeText : Ax.goodText,
          title: owed >= 0
              ? L.t('Owed to NEXUS: ${vendorMoney(owed)} JD', 'مستحق لـ NEXUS: ${vendorMoney(owed)} د.أ')
              : L.t('Owed to the kitchen: ${vendorMoney(-owed)} JD', 'مستحق للمطبخ: ${vendorMoney(-owed)} د.أ'),
          subtitle: L.t('All-time commission ${vendorMoney(life.commission)} · settled ${vendorMoney(settled)}', 'عمولة كل الوقت ${vendorMoney(life.commission)} · انسوّى ${vendorMoney(settled)}'),
        ),
        SaTile(
          icon: Icons.add_card_rounded,
          color: Ax.orangeText,
          title: L.t('Record a settlement', 'سجّل تسوية'),
          subtitle: L.t('An amount we received from the kitchen', 'مبلغ استلمناه من المطبخ'),
          onTap: () => _record(context, owed > 0 ? owed : 0),
        ),
        for (final s in settlements.take(6))
          SaTile(
            icon: Icons.receipt_rounded,
            title: L.t('${vendorMoney(s.amount)} JD · ${methodLabel(s.method)}', '${vendorMoney(s.amount)} د.أ · ${methodLabel(s.method)}'),
            subtitle: [
              if (s.periodFrom.isNotEmpty) '${s.periodFrom} → ${s.periodTo}',
              if (s.note.isNotEmpty) s.note,
            ].join(' · '),
          ),
      ]),
    ]);
  }

  Future<void> _record(BuildContext context, double suggested) async {
    final amount = TextEditingController(text: suggested > 0 ? suggested.toStringAsFixed(2) : '');
    final note = TextEditingController();
    var method = 'cash';
    final now = DateTime.now();
    String key(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(L.t('Record a settlement', 'سجّل تسوية')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: L.t('Amount (JD)', 'المبلغ (د.أ)')),
            ),
            SizedBox(height: 1.h),
            Wrap(spacing: 2.w, children: [
              for (final e in {'cash': L.t('Cash', 'نقداً'), 'bank': L.t('Bank', 'بنك'), 'cliq': 'CliQ'}.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: method == e.key,
                  selectedColor: Ax.orangeBg,
                  onSelected: (_) => setLocal(() => method = e.key),
                ),
            ]),
            TextField(controller: note, decoration: InputDecoration(labelText: L.t('Note', 'ملاحظة'))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(L.t('Cancel', 'إلغاء'))),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(L.t('Save', 'حفظ'))),
          ],
        ),
      ),
    );
    final n = double.tryParse(amount.text.trim());
    if (ok != true || n == null || n <= 0) return;
    try {
      await FirebaseFirestore.instance.collection('vendorSettlements').add({
        'vendorId': vendorId,
        'amount': n,
        'method': method,
        'note': note.text.trim(),
        'periodFrom': key(DateTime(now.year, now.month)),
        'periodTo': key(now),
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (context.mounted) AppSnackbar.auto(context, L.t('Recorded ✅', 'انسجّلت ✅'));
    } catch (e) {
      if (context.mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
    }
  }
}
