import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../trial/data/trial_service.dart';
import '../../../trial/domain/trial_info.dart';
import '../../data/super_admin_repository.dart';
import 'sa_ui.dart';
import 'sa_user_screen.dart';

/// «طلبات التجربة» — every trial request, for the super admin only.
///
/// Reads straight from trialRequests (firestore.rules: super admin reads all,
/// a requester only their own). Every decision goes through
/// reviewTrialRequest, which checks the caller is a super admin and records
/// who decided, when, and for how long — the client never writes a request.
final saTrialRequestsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  return ref
      .watch(superAdminRepositoryProvider)
      .watchTrialRequests()
      .map((list) => list
        ..sort((a, b) => (saDate(b['createdAt']) ?? DateTime(0))
            .compareTo(saDate(a['createdAt']) ?? DateTime(0))));
});

Map<String, String> get _filters => {
  'open': L.t('Waiting for review', 'بانتظار المراجعة'),
  TrialStatus.approved: L.t('Approved', 'موافَق عليه'),
  TrialStatus.active: L.t('Active', 'فعّالة'),
  TrialStatus.rejected: L.t('Rejected', 'مرفوضة'),
  TrialStatus.expired: L.t('Ended', 'منتهية'),
  TrialStatus.member: L.t('Became members', 'أصبحوا أعضاء'),
  'all': L.t('All', 'الكل'),
};

Color _statusColor(String? s) => switch (s) {
      TrialStatus.pending => Ax.orangeText,
      TrialStatus.needsInfo => Ax.warn,
      TrialStatus.approved || TrialStatus.active => Ax.goodText,
      TrialStatus.rejected => Ax.danger,
      TrialStatus.member => Ax.blueText,
      _ => Ax.muted,
    };

String _fmt(DateTime? d) => d == null
    ? '—'
    : '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

class SaTrialRequestsScreen extends ConsumerStatefulWidget {
  const SaTrialRequestsScreen({super.key});

  @override
  ConsumerState<SaTrialRequestsScreen> createState() => _SaTrialRequestsScreenState();
}

class _SaTrialRequestsScreenState extends ConsumerState<SaTrialRequestsScreen> {
  String _filter = 'open';

  bool _match(Map<String, dynamic> r) {
    final s = r['status'] as String?;
    return switch (_filter) {
      'all' => true,
      'open' => s == TrialStatus.pending || s == TrialStatus.needsInfo,
      _ => s == _filter,
    };
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(saTrialRequestsProvider);
    final all = async.asData?.value ?? const <Map<String, dynamic>>[];
    final list = all.where(_match).toList();
    final waiting = all.where((r) => r['status'] == TrialStatus.pending).length;

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        SaHero(
          title: L.t('Trial requests', 'طلبات التجربة'),
          subtitle: waiting == 0 ? L.t('No new requests', 'ما في طلبات جديدة') : L.t('$waiting requests waiting for your reply', '$waiting طلب بستنّى ردّك'),
          trailing: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        SizedBox(
          height: 6.h,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
            children: [
              for (final e in _filters.entries)
                Padding(
                  padding: EdgeInsetsDirectional.only(end: 2.w),
                  child: ChoiceChip(
                    label: Text(e.value, style: TextStyle(fontSize: 13.sp)),
                    selected: _filter == e.key,
                    selectedColor: Ax.orangeBg,
                    onSelected: (_) => setState(() => _filter = e.key),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: async.isLoading
              ? const Center(child: CircularProgressIndicator(color: Ax.orange))
              : async.hasError
                  ? Center(
                      child: Text(L.t("Couldn't read the requests", 'ما قدرنا نقرأ الطلبات'),
                          style: TextStyle(fontSize: 15.sp, color: Ax.danger)))
                  : list.isEmpty
                      ? Center(
                          child: Text(L.t('No requests here ✅', 'ما في طلبات هون ✅'),
                              style: TextStyle(fontSize: 15.sp, color: Ax.muted)))
                      : ListView.builder(
                          padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
                          itemCount: list.length,
                          itemBuilder: (_, i) => _RequestCard(request: list[i]),
                        ),
        ),
      ]),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.request});
  final Map<String, dynamic> request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final status = r['status'] as String?;
    return Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => SaTrialRequestDetailScreen(requestId: '${r['id']}'))),
        child: Container(
          decoration: Ax.card,
          padding: EdgeInsets.all(4.w),
          child: Row(children: [
            Container(
              width: 11.w,
              height: 11.w,
              decoration: BoxDecoration(
                color: Ax.orangeBg,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Icon(Icons.science_rounded, color: Ax.orangeText, size: 18.sp),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['name'] ?? '—'}',
                    style: TextStyle(
                        fontSize: 16.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
                Text(
                  [
                    '\u2066${r['phone'] ?? ''}\u2069',
                    if ((r['city'] as String? ?? '').isNotEmpty) r['city'],
                    kTrialGoals[r['goal']] ?? '',
                  ].where((e) => '$e'.isNotEmpty).join(' · '),
                  style: TextStyle(fontSize: 13.sp, color: Ax.muted),
                ),
                SizedBox(height: 0.8.h),
                Row(children: [
                  SaPill(TrialStatus.label(status), color: _statusColor(status)),
                  const Spacer(),
                  Text(_fmt(saDate(r['createdAt'])),
                      style: TextStyle(fontSize: 12.sp, color: Ax.muted)),
                ]),
              ]),
            ),
            Icon(Icons.chevron_left_rounded, color: Ax.faint, size: 20.sp),
          ]),
        ),
      ),
    );
  }
}

/// One request: its details, its history, and — while it is still open —
/// approve / ask / reject.
class SaTrialRequestDetailScreen extends ConsumerStatefulWidget {
  const SaTrialRequestDetailScreen({super.key, required this.requestId});
  final String requestId;

  @override
  ConsumerState<SaTrialRequestDetailScreen> createState() =>
      _SaTrialRequestDetailScreenState();
}

class _SaTrialRequestDetailScreenState
    extends ConsumerState<SaTrialRequestDetailScreen> {
  bool _busy = false;

  Future<void> _decide(Map<String, dynamic> decision, String ok) async {
    setState(() => _busy = true);
    try {
      await TrialService.review({'requestId': widget.requestId, ...decision});
      if (mounted) AppSnackbar.success(context, ok);
    } on FirebaseFunctionsException catch (e) {
      if (mounted) AppSnackbar.error(context, e.message ?? L.t("Didn't work", 'ما زبط'));
    } catch (e) {
      if (mounted) AppSnackbar.error(context, L.t("Didn't work: $e", 'ما زبط: $e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _approve() async {
    final d = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ApproveSheet(),
    );
    if (d != null) await _decide({'decision': 'approve', ...d}, L.t('Approved ✅', 'تمت الموافقة ✅'));
  }

  Future<String?> _ask(String title, String hint, {bool required = true}) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: TextField(
            controller: c,
            maxLines: 3,
            maxLength: 300,
            decoration: InputDecoration(hintText: hint),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(L.t('Cancel', 'إلغاء'))),
            FilledButton(
              onPressed: () {
                if (required && c.text.trim().length < 3) return;
                Navigator.pop(ctx, c.text.trim());
              },
              child: Text(L.t('Send', 'إرسال')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(saTrialRequestsProvider).asData?.value ?? const [];
    final r = all.where((e) => e['id'] == widget.requestId).firstOrNull;
    final status = r?['status'] as String?;
    final open = status == TrialStatus.pending || status == TrialStatus.needsInfo;
    final decision = r?['decision'] as Map?;
    final history = ((r?['history'] as List?) ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .toList()
        .reversed
        .toList();

    Widget row(String k, String? v) => (v == null || v.isEmpty)
        ? const SizedBox.shrink()
        : Padding(
            padding: EdgeInsets.only(bottom: 0.8.h),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 28.w,
                child: Text(k, style: TextStyle(fontSize: 13.sp, color: Ax.muted)),
              ),
              Expanded(
                child: Text(v,
                    style: TextStyle(
                        fontSize: 14.sp, fontWeight: FontWeight.w700, color: Ax.ink)),
              ),
            ]),
          );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Ax.ground,
        body: Column(children: [
          SaHero(
            title: '${r?['name'] ?? 'طلب تجربة'}',
            subtitle: TrialStatus.label(status),
            trailing: IconButton(
              icon: const Icon(Icons.close_rounded, color: Colors.white),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          Expanded(
            child: r == null
                ? const Center(child: CircularProgressIndicator(color: Ax.orange))
                : ListView(
                    padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
                    children: [
                      Container(
                        decoration: Ax.card,
                        padding: EdgeInsets.all(4.w),
                        child: Column(children: [
                          row(L.t('Phone (verified)', 'الهاتف (مُتحقق)'), '\u2066${r['phone'] ?? ''}\u2069'),
                          row(L.t('Sign-in email', 'إيميل الدخول'), r['email'] as String?),
                          row(L.t('City', 'المدينة'), r['city'] as String?),
                          row(L.t('Goal', 'الهدف'), kTrialGoals[r['goal']] ?? '${r['goal'] ?? ''}'),
                          row(L.t('Note', 'ملاحظة'), r['goalNote'] as String?),
                          row(L.t('Sent', 'أُرسل'), _fmt(saDate(r['createdAt']))),
                          row(L.t('Our question', 'سؤالنا'), r['infoQuestion'] as String?),
                          row(L.t('Their reply', 'ردّه'), r['infoAnswer'] as String?),
                          row(L.t('Rejection reason', 'سبب الرفض'), r['rejectReason'] as String?),
                          if (decision != null) ...[
                            row(L.t('Approved by', 'وافق عليه'), '${decision['byName'] ?? decision['by'] ?? ''}'),
                            row(L.t('Approved at', 'وقت الموافقة'), _fmt(saDate(decision['at']))),
                            row(L.t('Trial length', 'مدة التجربة'), L.t("${decision['days'] ?? ''} days", '${decision['days'] ?? ''} يوم')),
                            row(
                                L.t('Features', 'الميزات'),
                                ((decision['features'] as List?) ?? const [])
                                    .map((f) => TrialFeature.labels[f] ?? '$f')
                                    .join(L.t(', ', '، '))),
                            row(
                                L.t('Start of the period', 'بداية المدة'),
                                decision['startMode'] == 'on_approval'
                                    ? L.t('From approval', 'من وقت الموافقة')
                                    : L.t('From first sign-in', 'من أول دخول')),
                          ],
                          row(L.t('Started', 'بدأت'), _fmt(saDate(r['trialStartedAt'])) == '—'
                              ? null
                              : _fmt(saDate(r['trialStartedAt']))),
                          row(L.t('Ends', 'تنتهي'), _fmt(saDate(r['trialEndsAt'])) == '—'
                              ? null
                              : _fmt(saDate(r['trialEndsAt']))),
                        ]),
                      ),
                      if (open) ...[
                        SizedBox(height: 2.h),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Ax.good,
                            padding: EdgeInsets.symmetric(vertical: 1.4.h),
                          ),
                          onPressed: _busy ? null : _approve,
                          icon: const Icon(Icons.check_rounded),
                          label: Text(L.t('Approve', 'موافقة'),
                              style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800)),
                        ),
                        SizedBox(height: 1.h),
                        Row(children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      final q = await _ask(
                                          L.t('Ask for more information', 'طلب معلومات إضافية'), L.t('The question you want to ask', 'السؤال يلي بدك تسأله'));
                                      if (q != null) {
                                        await _decide(
                                            {'decision': 'needs_info', 'question': q},
                                            L.t('Question sent', 'انبعث السؤال'));
                                      }
                                    },
                              child: Text(L.t('Ask for info', 'طلب معلومات')),
                            ),
                          ),
                          SizedBox(width: 3.w),
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(foregroundColor: Ax.danger),
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      final reason = await _ask(
                                          L.t('Reject the request', 'رفض الطلب'), L.t('Short reason (optional)', 'سبب مختصر (اختياري)'),
                                          required: false);
                                      if (reason != null) {
                                        await _decide(
                                            {'decision': 'reject', 'reason': reason},
                                            L.t('Request rejected', 'انرفض الطلب'));
                                      }
                                    },
                              child: Text(L.t('Reject', 'رفض')),
                            ),
                          ),
                        ]),
                      ],
                      if (status == TrialStatus.approved ||
                          status == TrialStatus.active ||
                          status == TrialStatus.expired ||
                          status == TrialStatus.member) ...[
                        SizedBox(height: 2.h),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => SaUserScreen(uid: '${r['uid']}'))),
                          icon: const Icon(Icons.person_rounded),
                          label: Text(L.t('Open the account', 'فتح الحساب')),
                        ),
                      ],
                      if (history.isNotEmpty) ...[
                        SaSectionTitle(L.t('History', 'السجل')),
                        Container(
                          decoration: Ax.card,
                          padding: EdgeInsets.all(4.w),
                          child: Column(children: [
                            for (final h in history)
                              row(
                                TrialStatus.label(h['status'] as String?),
                                [
                                  _fmt(saDate(h['at'])),
                                  switch (h['byRole']) {
                                    'admin' => L.t('Super admin', 'سوبر أدمن'),
                                    'requester' => L.t('Requester', 'صاحب الطلب'),
                                    _ => L.t('System', 'النظام'),
                                  },
                                  if ((h['note'] as String? ?? '').isNotEmpty) h['note'],
                                ].join(' · '),
                              ),
                          ]),
                        ),
                      ],
                    ],
                  ),
          ),
        ]),
      ),
    );
  }
}

/// Approve: how long, which features, and when the clock starts.
class _ApproveSheet extends StatefulWidget {
  const _ApproveSheet();

  @override
  State<_ApproveSheet> createState() => _ApproveSheetState();
}

class _ApproveSheetState extends State<_ApproveSheet> {
  int _days = 14;
  final Set<String> _features = {...TrialFeature.defaults};
  String _startMode = 'first_login';

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 2.h),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(L.t('Approve the trial', 'الموافقة على التجربة'),
                  style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
              SizedBox(height: 2.h),
              Text(L.t('Trial length: $_days days', 'مدة التجربة: $_days يوم'),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
              Wrap(spacing: 2.w, children: [
                for (final d in const [3, 7, 14, 30])
                  ChoiceChip(
                    label: Text(L.t('$d days', '$d يوم')),
                    selected: _days == d,
                    onSelected: (_) => setState(() => _days = d),
                  ),
              ]),
              Slider(
                value: _days.toDouble(),
                min: 1,
                max: 90,
                divisions: 89,
                label: '$_days',
                onChanged: (v) => setState(() => _days = v.round()),
              ),
              SizedBox(height: 1.h),
              Text(L.t('Available features', 'الميزات المتاحة'),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
              for (final e in TrialFeature.labels.entries)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _features.contains(e.key),
                  title: Text(e.value, style: TextStyle(fontSize: 14.sp)),
                  onChanged: (v) => setState(() =>
                      (v ?? false) ? _features.add(e.key) : _features.remove(e.key)),
                ),
              SizedBox(height: 1.h),
              Text(L.t('When the period starts', 'متى تبدأ المدة'),
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800)),
              RadioGroup<String>(
                groupValue: _startMode,
                onChanged: (v) => setState(() => _startMode = v ?? _startMode),
                child: Column(children: [
                  RadioListTile<String>(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: 'first_login',
                    title: Text(L.t('From the first sign-in after approval', 'من أول دخول بعد الموافقة')),
                  ),
                  RadioListTile<String>(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: 'on_approval',
                    title: Text(L.t('From now', 'من الآن')),
                  ),
                ]),
              ),
              SizedBox(height: 1.5.h),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Ax.good,
                  padding: EdgeInsets.symmetric(vertical: 1.4.h),
                ),
                onPressed: _features.isEmpty
                    ? null
                    : () => Navigator.pop(context, {
                          'days': _days,
                          'features': _features.toList(),
                          'startMode': _startMode,
                        }),
                child: Text(L.t('Approve', 'وافق'),
                    style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
