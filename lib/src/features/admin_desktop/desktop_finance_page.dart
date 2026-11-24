import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/home_palette.dart';
import '../admin/data/admin_repository.dart';
import '../admin/presentation/views/admin_finance_view.dart';
import '../user/models/user_model.dart';
import 'desktop_panel.dart';
import 'desktop_widgets.dart';

const _categories = [
  'Salary',
  'Rent',
  'Electricity',
  'Maintenance',
  'Equipment',
  'Other',
];

String _catLabel(String c) => switch (c) {
  'Salary' => L.t('Salary', 'رواتب'),
  'Rent' => L.t('Rent', 'إيجار'),
  'Electricity' => L.t('Electricity', 'كهرباء'),
  'Maintenance' => L.t('Maintenance', 'صيانة'),
  'Equipment' => L.t('Equipment', 'معدات'),
  _ => L.t('Other', 'أخرى'),
};

String _methodLabel(String m) => switch (m.toLowerCase()) {
  'cash' => L.t('Cash', 'كاش'),
  'card' => L.t('Card', 'بطاقة'),
  'cliq' => 'CliQ',
  'transfer' || 'bank' => L.t('Transfer', 'تحويل'),
  _ => m,
};

/// «المالية» on the desktop: pick a month, see revenue / expenses / net, and
/// the month's payments and expenses side by side. Expenses can be added and
/// deleted here; the same Firestore documents the phone app uses.
class DesktopFinancePage extends ConsumerStatefulWidget {
  const DesktopFinancePage({super.key, required this.user});

  final UserModel user;

  @override
  ConsumerState<DesktopFinancePage> createState() => _DesktopFinancePageState();
}

class _DesktopFinancePageState extends ConsumerState<DesktopFinancePage> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  bool _inMonth(DateTime? d) =>
      d != null && d.year == _month.year && d.month == _month.month;

  @override
  Widget build(BuildContext context) {
    final gymId = widget.user.gymId ?? '';
    final paymentsAsync = ref.watch(adminPaymentsProvider(gymId));
    final expensesAsync = ref.watch(adminExpensesProvider(gymId));
    final players =
        ref.watch(adminPlayersProvider(gymId)).asData?.value ?? const [];

    final monthLabel = DateFormat.yMMMM(L.isAr ? 'ar' : 'en').format(_month);

    return DesktopPage(
      title: L.t('Finance', 'المالية'),
      subtitle: monthLabel,
      actions: [
        IconButton.outlined(
          tooltip: L.t('Previous month', 'الشهر اللي قبل'),
          onPressed: () =>
              setState(() => _month = DateTime(_month.year, _month.month - 1)),
          icon: Icon(L.isAr ? Icons.chevron_right : Icons.chevron_left),
        ),
        IconButton.outlined(
          tooltip: L.t('Next month', 'الشهر اللي بعد'),
          onPressed: () =>
              setState(() => _month = DateTime(_month.year, _month.month + 1)),
          icon: Icon(L.isAr ? Icons.chevron_left : Icons.chevron_right),
        ),
        // The phone's full finance screen: any period, revenue by plan,
        // each player's balance with «record payment», and the PDF / Excel
        // report.
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Hp.ink,
            side: const BorderSide(color: Hp.line),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
          onPressed: () => showDesktopPanel(
            context,
            width: 900,
            title: L.t('Finance report', 'تقرير المالية'),
            child: const Scaffold(
              backgroundColor: Hp.ground,
              body: AdminFinanceView(),
            ),
          ),
          icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
          label: Text(
            L.t('Report, payments & export', 'تقرير ودفعات وتصدير PDF/Excel'),
          ),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Hp.ink,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          ),
          onPressed: () => _addExpense(gymId),
          icon: const Icon(Icons.add),
          label: Text(L.t('Add expense', 'إضافة مصروف')),
        ),
      ],
      children: [
        if (paymentsAsync.isLoading || expensesAsync.isLoading)
          const LoadingBox()
        else if (paymentsAsync.hasError)
          ErrorBox(paymentsAsync.error!)
        else if (expensesAsync.hasError)
          ErrorBox(expensesAsync.error!)
        else
          _body(
            paymentsAsync.value ?? const [],
            expensesAsync.value ?? const [],
            players,
            gymId,
          ),
      ],
    );
  }

  Widget _body(
    List<PaymentRecord> allPayments,
    List<Map<String, dynamic>> allExpenses,
    List<UserModel> players,
    String gymId,
  ) {
    final payments = allPayments.where((p) => _inMonth(p.date)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final expenses = allExpenses.where((e) => _inMonth(expenseDate(e))).toList()
      ..sort((a, b) => expenseDate(b)!.compareTo(expenseDate(a)!));
    final revenue = payments.fold<double>(0, (a, p) => a + p.amount);
    final spent = expenses.fold<double>(0, (a, e) => a + expenseAmount(e));
    final net = revenue - spent;
    final owed = players.fold<double>(
      0,
      (a, p) => a + ((p.amountRemaining ?? 0) > 0 ? p.amountRemaining! : 0),
    );

    final paymentsCard = DesktopCard(
      title: L.t('Payments', 'الدفعات'),
      trailing: Text(
        '${payments.length}',
        style: const TextStyle(color: Hp.muted),
      ),
      child: DesktopTable(
        columns: [
          (L.t('Player', 'اللاعب'), 4),
          (L.t('Plan', 'الاشتراك'), 3),
          (L.t('Method', 'الطريقة'), 2),
          (L.t('Amount', 'المبلغ'), 3),
          (L.t('Date', 'التاريخ'), 3),
        ],
        emptyText: L.t('No payments this month.', 'ما في دفعات هالشهر.'),
        rows: [
          for (final p in payments)
            [
              cellText(p.playerName.isEmpty ? '—' : p.playerName, bold: true),
              cellText(p.planName),
              cellText(_methodLabel(p.paymentMethod)),
              cellText(money(p.amount), color: Hp.goodText, bold: true),
              cellText(dmy(p.date)),
            ],
        ],
      ),
    );

    final expensesCard = DesktopCard(
      title: L.t('Expenses', 'المصاريف'),
      trailing: Text(
        '${expenses.length}',
        style: const TextStyle(color: Hp.muted),
      ),
      child: DesktopTable(
        columns: [
          (L.t('Category', 'الفئة'), 3),
          (L.t('Description', 'الوصف'), 4),
          (L.t('Amount', 'المبلغ'), 3),
          (L.t('Date', 'التاريخ'), 3),
          ('', 1),
        ],
        emptyText: L.t('No expenses this month.', 'ما في مصاريف هالشهر.'),
        rows: [
          for (final e in expenses)
            [
              cellText(
                _catLabel(e['category'] as String? ?? 'Other'),
                bold: true,
              ),
              cellText(
                (e['description'] as String?)?.trim().isNotEmpty ?? false
                    ? e['description'] as String
                    : '—',
              ),
              cellText(money(expenseAmount(e)), color: Hp.danger, bold: true),
              cellText(dmy(expenseDate(e))),
              IconButton(
                tooltip: L.t('Delete', 'حذف'),
                icon: const Icon(Icons.delete_outline, size: 20),
                color: Hp.muted,
                onPressed: () => _deleteExpense(gymId, e),
              ),
            ],
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(
          children: [
            StatTile(
              label: L.t('Revenue', 'الإيرادات'),
              value: money(revenue),
              icon: Icons.trending_up,
              color: Hp.goodText,
              background: Hp.goodBg,
            ),
            StatTile(
              label: L.t('Expenses', 'المصاريف'),
              value: money(spent),
              icon: Icons.trending_down,
              color: Hp.danger,
              background: Hp.dangerBg,
            ),
            StatTile(
              label: L.t('Net', 'الصافي'),
              value: money(net),
              icon: Icons.account_balance_outlined,
              color: net >= 0 ? Hp.goodText : Hp.danger,
              background: net >= 0 ? Hp.goodBg : Hp.dangerBg,
            ),
            StatTile(
              label: L.t('Owed by players (now)', 'ذمم على اللاعبين (هلأ)'),
              value: money(owed),
              icon: Icons.account_balance_wallet_outlined,
              color: Hp.warn,
              background: Hp.warnBg,
            ),
          ],
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth < 1000) {
              return Column(
                children: [
                  paymentsCard,
                  const SizedBox(height: 16),
                  expensesCard,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: paymentsCard),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: expensesCard),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _deleteExpense(String gymId, Map<String, dynamic> e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Delete this expense?', 'تحذف هالمصروف؟')),
        content: Text(
          '${_catLabel(e['category'] as String? ?? 'Other')} · '
          '${money(expenseAmount(e))}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              L.t('Delete', 'حذف'),
              style: const TextStyle(color: Hp.danger),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref
          .read(adminRepositoryProvider)
          .deleteExpense(gymId: gymId, expenseId: e['id'] as String);
    } catch (err) {
      _snack('${L.t('Could not delete', 'ما انحذف')}: $err');
    }
  }

  Future<void> _addExpense(String gymId) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AddExpenseDialog(
        gymId: gymId,
        adminUid: widget.user.uid,
        repo: ref.read(adminRepositoryProvider),
      ),
    );
    if (saved ?? false) _snack(L.t('Expense added', 'انضاف المصروف'));
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

class _AddExpenseDialog extends StatefulWidget {
  const _AddExpenseDialog({
    required this.gymId,
    required this.adminUid,
    required this.repo,
  });

  final String gymId;
  final String adminUid;
  final AdminRepository repo;

  @override
  State<_AddExpenseDialog> createState() => _AddExpenseDialogState();
}

class _AddExpenseDialogState extends State<_AddExpenseDialog> {
  final _amount = TextEditingController();
  final _desc = TextEditingController();
  String _category = _categories.first;
  DateTime _date = DateTime.now();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _error = L.t('Enter an amount.', 'اكتب المبلغ.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repo.addExpense(
        gymId: widget.gymId,
        category: _category,
        description: _desc.text,
        amount: amount,
        date: _date,
        addedByUid: widget.adminUid,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(L.t('Add expense', 'إضافة مصروف')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: InputDecoration(
                labelText: L.t('Category', 'الفئة'),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final c in _categories)
                  DropdownMenuItem(value: c, child: Text(_catLabel(c))),
              ],
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              decoration: InputDecoration(
                labelText: L.t('Amount (JD)', 'المبلغ (د.أ)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _desc,
              decoration: InputDecoration(
                labelText: L.t('Description', 'الوصف'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (d != null) setState(() => _date = d);
              },
              icon: const Icon(Icons.calendar_today, size: 18),
              label: Text(dmy(_date)),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Hp.danger)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: Text(L.t('Cancel', 'إلغاء')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Hp.ink),
          onPressed: _saving ? null : _save,
          child: Text(L.t('Save', 'حفظ')),
        ),
      ],
    );
  }
}
