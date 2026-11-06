import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../admin/data/admin_repository.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coach/presentation/screens/coach_player_detail_screen.dart'
    show RenewSubscriptionSheet;
import '../../../device_lock/device_requests_screen.dart' show showDeviceHistorySheet;
import '../../../profile/data/body_data.dart';
import '../../../user/models/user_model.dart';
import '../../data/super_admin_service.dart';
import '../oversight/sa_account_oversight.dart';
import 'sa_actions.dart';
import 'sa_attendance.dart';
import 'sa_transfer_sheet.dart';
import 'sa_ui.dart';

/// One person, with everything the Super Admin can do to them.
final saUserDocProvider = StreamProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, uid) {
      return FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots()
          .map((d) => d.exists ? {...?d.data(), 'uid': d.id} : null);
    });

final _saPaymentsProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, uid) {
      return FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('payments')
          .orderBy('createdAt', descending: true)
          .limit(10)
          .snapshots()
          .map((s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList());
    });

class SaUserScreen extends ConsumerWidget {
  const SaUserScreen({super.key, required this.uid});
  final String uid;

  static DateTime? _date(Object? v) => saDate(v);
  static String _d(DateTime? d) => d == null
      ? '—'
      : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  static double _num(Object? v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  static String _money(Object? v) {
    final x = _num(v);
    return x % 1 == 0 ? x.toInt().toString() : x.toStringAsFixed(2);
  }

  Future<void> _run(BuildContext context, Future<void> Function() f,
      {String ok = 'تم ✅'}) async {
    try {
      await f();
      if (context.mounted) AppSnackbar.auto(context, ok);
    } catch (e) {
      // A StateError carries a message meant for the screen (e.g. "the
      // subscription has ended — renew it first"); show just that.
      if (context.mounted) {
        AppSnackbar.auto(
            context, 'ما زبط: ${e is StateError ? e.message : e}');
      }
    }
  }

  Future<bool> _confirm(BuildContext context, String title, String body,
      {String yes = 'تأكيد', bool danger = false}) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(yes,
                style: TextStyle(color: danger ? Ax.danger : Ax.orangeText)),
          ),
        ],
      ),
    );
    return r ?? false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(saUserDocProvider(uid));
    final gyms = ref.watch(saGymsProvider).asData?.value ?? const [];
    return Scaffold(
      backgroundColor: Ax.ground,
      body: async.when(
        loading: () =>
            const Center(child: CircularProgressIndicator(color: Ax.orange)),
        error: (e, _) => Center(child: Text('$e')),
        data: (u) {
          if (u == null) {
            return const Center(child: Text('الحساب مش موجود'));
          }
          final gymId = u['gymId'] as String?;
          final gym = gyms.firstWhere((g) => g['id'] == gymId,
              orElse: () => const <String, dynamic>{});
          return _body(context, ref, u, gymId, gym['name'] as String? ?? '');
        },
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, Map<String, dynamic> u,
      String? gymId, String gymName) {
    final role = (u['role'] as String?) ?? 'player';
    final isPlayer = role == 'player';
    // A super admin's account — this one included — can't lose its role or be
    // switched off from here: one tap on "Coach" or on the active switch and
    // the panel itself was gone, with no way back inside the app. The rules
    // refuse both server-side too (users/{id}, "Super Admin" block).
    final isSaAccount = AppRole.isSuperAdmin(role);
    final active = u['isActive'] as bool? ?? true;
    final frozen = u['isFrozen'] == true;
    final end = _date(u['subscriptionEnd']);
    final me = ref.watch(currentUserModelProvider).asData?.value;

    return Column(children: [
SaHero(
          title: saUserName(u),
          subtitle: [saRoleLabel(role), if (gymName.isNotEmpty) gymName].join(' · '),
          trailing: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          child: Wrap(spacing: 2.w, runSpacing: 0.8.h, children: [
            if (!active) const SaPill('موقوف', color: Colors.white),
            if (frozen) const SaPill('مجمّد', color: Colors.white),
            if (u['proFoodScan'] == true ||
                u['proFormCheck'] == true ||
                u['proAiCoachPlan'] == true)
              const SaPill('PRO', color: Ax.orange),
            if ((u['email'] as String? ?? '').isNotEmpty)
              SaPill('\u2066${u['email']}\u2069', color: Ax.onHeroMuted),
            if ((u['phone'] as String? ?? '').isNotEmpty)
              SaPill('\u2066${u['phone']}\u2069', color: Ax.onHeroMuted),
          ]),
        ),
Expanded(child: ListView(
      padding: EdgeInsets.zero,
      children: [
        
        Padding(
          padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 6.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Body data: the same words the player and the coach see ──
              if (isPlayer) ...[
                const SaSectionTitle('بيانات الجسم'),
                SaCard(children: [
                  Builder(builder: (_) {
                    final st = bodyDataStateOfUser(u);
                    String n(Object? v) {
                      final d = (v as num?)?.toDouble() ?? 0;
                      return d <= 0 ? '—' : d.toStringAsFixed(d % 1 == 0 ? 0 : 1);
                    }
                    return SaTile(
                      icon: st == BodyDataState.missing
                          ? Icons.error_outline_rounded
                          : Icons.straighten_rounded,
                      color: switch (st) {
                        BodyDataState.missing => Ax.danger,
                        BodyDataState.stale => Ax.warn,
                        BodyDataState.ok => Ax.goodText,
                      },
                      title:
                          '${bodyGoalLabel(u['goal'] as String?)} · ${bodyLevelLabel(u['fitnessLevel'] as String?)}',
                      subtitle:
                          '${n(u['weight'])} كغ · ${n(u['height'])} سم — ${st == BodyDataState.missing ? 'بيانات ناقصة' : bodyConfirmedText(bodyTime(u['bodyConfirmedAt']))}',
                    );
                  }),
                ]),
              ],
              // ── Quick actions ──────────────────────────────────────────
              const SaSectionTitle('إجراءات سريعة'),
              SaCard(children: [
                SaTile(
                  icon: Icons.notifications_active_rounded,
                  title: 'ابعتله إشعار',
                  // Whether a notification can ring their phone at all, before
                  // one is sent — not just after.
                  subtitle: pushReachText(u),
                  color: Ax.orangeText,
                  onTap: () => _notify(context, u, me?.uid ?? ''),
                ),
                SaTile(
                  icon: Icons.password_rounded,
                  title: 'كلمة سر مؤقتة جديدة',
                  subtitle: 'بيغيّرها هو أول ما يدخل',
                  onTap: () => _resetPassword(context, u),
                ),
                SaTile(
                  icon: Icons.edit_rounded,
                  title: 'تعديل الاسم والرقم',
                  onTap: () => _editProfile(context, u, gymId),
                ),
              ]),

              // ── Full visibility, security, super-admin-only switches ───
              SaAccountOversight(user: {...u, 'uid': uid}),

              // ── Status ─────────────────────────────────────────────────
              const SaSectionTitle('الحالة'),
              SaCard(children: [
                if (isSaAccount)
                  const SaTile(
                    icon: Icons.verified_user_rounded,
                    color: Ax.blueText,
                    title: 'حساب سوبر أدمن',
                    subtitle: 'دوره وتفعيله وحذفه ما بيتغيّروا من هون — بس من Firebase Console',
                  )
                else
                  _switch('الحساب فعّال', 'لو طفّيته ما بيقدر يستعمل التطبيق', active,
                      (v) => _run(context, () => SaActions.setActive(uid, gymId, v))),
                if (isPlayer)
                  SaTile(
                    icon: Icons.ac_unit_rounded,
                    color: Ax.blueText,
                    title: frozen ? 'فك التجميد' : 'تجميد الاشتراك',
                    subtitle: frozen
                        ? '${u['freezeDays'] ?? ''} يوم · ${u['freezeReason'] ?? ''}'
                        : 'بيوقف العدّ وبيمدّد نهاية الاشتراك',
                    onTap: () => frozen
                        ? _run(context, () => SaActions.unfreeze(uid, gymId))
                        : _freeze(context, gymId, end),
                  ),
                // Move to another gym, subscription and all (one server
                // call: superAdminTransferPlayer).
                if (isPlayer)
                  SaTile(
                    icon: Icons.swap_horiz_rounded,
                    color: Ax.orangeText,
                    title: 'نقل لنادي ثاني',
                    subtitle: 'مع اشتراكه وتواريخه، أو بدونه',
                    onTap: () => SaTransferSheet.show(context, u),
                  ),
              ]),

              // ── Subscription ───────────────────────────────────────────
              if (isPlayer) ...[
                const SaSectionTitle('الاشتراك والمدفوعات'),
                Container(
                  padding: EdgeInsets.all(4.w),
                  decoration: Ax.card,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _kv('الخطة', u['subscriptionPlan'] as String? ?? '—'),
                      _kv('من', _d(_date(u['subscriptionStart']))),
                      _kv('لحد', _d(end)),
                      _kv('المجموع', '${_money(u['totalAmount'])} د.أ'),
                      _kv('المدفوع', '${_money(u['amountPaid'])} د.أ'),
                      _kv('المتبقّي', '${_money(u['amountRemaining'])} د.أ',
                          color: _num(u['amountRemaining']) > 0
                              ? Ax.danger
                              : null),
                      SizedBox(height: 1.h),
                      // A new period (from the current end, or today if it
                      // has ended) with its own renewal payment — the same
                      // sheet the gym's coach and admin use, minus the gym's
                      // commission step.
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () => _renew(context, u),
                          child: const Text('تجديد الاشتراك'),
                        ),
                      ),
                      SizedBox(height: 0.6.h),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: () =>
                              _editSubscription(context, ref, u, gymId, me?.uid ?? ''),
                          child: const Text('تعديل الاشتراك الحالي / تسجيل دفعة'),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 1.h),
                _payments(ref),
              ],

              // ── Features ───────────────────────────────────────────────
              if (isPlayer && (gymId ?? '').isNotEmpty)
                SaPlayerAttendance(gymId: gymId!, uid: uid),

              const SaSectionTitle('الميزات'),
              SaCard(children: [
                _switch('ماسح الطعام (PRO)', null, u['proFoodScan'] == true,
                    (v) => _run(context, () => SaActions.setFlag(uid, 'proFoodScan', v))),
                _switch('فاحص الأداء (PRO)', null, u['proFormCheck'] == true,
                    (v) => _run(context, () => SaActions.setFlag(uid, 'proFormCheck', v))),
                _switch('خطة المدرب الذكي (PRO)', 'خطة الأكل اليومية بالتغذية',
                    u['proAiCoachPlan'] == true,
                    (v) => _run(context, () => SaActions.setFlag(uid, 'proAiCoachPlan', v))),
                _switch('إيقاف الإعلانات', null, u['adsDisabled'] == true,
                    (v) => _run(context, () => SaActions.setFlag(uid, 'adsDisabled', v))),
                if (role == 'coach' || role == 'admin' || role == 'owner')
                  _switch(
                      'مراجع تمارين',
                      'يراجع ويعتمد بيانات التمارين اللي بيستعملها محرك الخطط — لمدرب مؤهل بس',
                      u['exerciseReviewer'] == true,
                      (v) => _run(context,
                          () => SaActions.setFlag(uid, 'exerciseReviewer', v))),
              ]),

              // ── Role, coach ────────────────────────────────────────────
              const SaSectionTitle('الدور والمدرب'),
              SaCard(children: [
                SaTile(
                  icon: Icons.badge_rounded,
                  title: 'الدور',
                  subtitle: saRoleLabel(role),
                  onTap: isSaAccount
                      ? null
                      : () => _changeRole(context, gymId, role),
                ),
                if (isPlayer)
                  SaTile(
                    icon: Icons.sports_rounded,
                    title: 'المدرب',
                    subtitle: (u['assignedCoachName'] as String?)?.isNotEmpty ?? false
                        ? u['assignedCoachName'] as String
                        : 'بدون مدرب',
                    onTap: gymId == null
                        ? null
                        : () => _pickCoach(context, ref, gymId),
                  ),
              ]),

              // ── Device ─────────────────────────────────────────────────
              const SaSectionTitle('الجهاز'),
              SaCard(children: [
                if (ref.watch(saDeviceLockProvider).asData?.value == false)
                  const SaTile(
                    icon: Icons.lock_open_rounded,
                    color: Ax.warn,
                    title: 'قفل الجهاز مطفّى لكل التطبيق',
                    subtitle: 'ما حدا بينربط ولا بينقفل لحد ما تشغّله من المزيد',
                  ),
                if (u['deviceChangeRequested'] == true) ...[
                  SaTile(
                    icon: Icons.check_circle_rounded,
                    color: Ax.goodText,
                    title: 'وافق على الجهاز الجديد',
                    subtitle: (u['pendingDevice'] is Map &&
                            ((u['pendingDevice'] as Map)['name'] as String? ?? '')
                                .isNotEmpty)
                        ? (u['pendingDevice'] as Map)['name'] as String
                        : null,
                    onTap: () => _run(context, () => approveDeviceChange(uid)),
                  ),
                  SaTile(
                    icon: Icons.cancel_rounded,
                    color: Ax.danger,
                    title: 'ارفض الجهاز الجديد',
                    onTap: () => _run(context, () => rejectDeviceChange(uid)),
                  ),
                ],
                SaTile(
                  icon: Icons.history_rounded,
                  title: 'سجل الأجهزة',
                  subtitle: 'ربط، نقل، طلبات، موافقات',
                  onTap: () => showDeviceHistorySheet(
                    context,
                    uid,
                    [u['firstName'], u['lastName']]
                        .where((p) => p != null && '$p'.trim().isNotEmpty)
                        .join(' '),
                  ),
                ),
                SaTile(
                  icon: Icons.phonelink_erase_rounded,
                  title: 'فك ربط الجهاز',
                  subtitle: (u['boundDeviceId'] as String?)?.isNotEmpty ?? false
                      ? 'مربوط بـ${(u['boundDevice'] is Map && ((u['boundDevice'] as Map)['name'] as String? ?? '').isNotEmpty) ? ' ${(u['boundDevice'] as Map)['name']}' : 'جهاز'} · لو فكّيته أول جهاز بيدخل بينربط'
                      : 'مش مربوط بجهاز لسا',
                  onTap: () async {
                    if (await _confirm(context, 'فك ربط الجهاز؟',
                        'أول جهاز بيسجّل دخول بهالحساب بعدين رح ينربط فيه.')) {
                      if (context.mounted) {
                        await _run(context, () => resetDeviceBinding(uid));
                      }
                    }
                  },
                ),
              ]),

              // ── Danger ─────────────────────────────────────────────────
              // (Not for a super admin: superAdminDeleteUser refuses it anyway.)
              if (!isSaAccount) ...[
              const SaSectionTitle('منطقة الخطر'),
              SaCard(children: [
                SaTile(
                  icon: Icons.delete_forever_rounded,
                  color: Ax.danger,
                  title: 'حذف الحساب',
                  subtitle: (u['role'] as String?)?.toLowerCase() == 'vendor'
                      ? 'بيوقف دخوله، بيشيل المطبخ وقائمته من السوق — الطلبات القديمة بتضل'
                      : 'بيوقف دخوله وبيحرّر إيميله ورقمه — المدفوعات بتضل',
                  // Any account, with or without a gym — kitchens included.
                  onTap: () => _delete(context, u),
                ),
              ]),
              ],
            ],
          ),
        ),
      ],
    )),
]);
  }

  // ── Pieces ──────────────────────────────────────────────────────────────

  Widget _kv(String k, String v, {Color? color}) => Padding(
    padding: EdgeInsets.only(bottom: 0.6.h),
    child: Row(children: [
      SizedBox(
          width: 22.w,
          child: Text(k, style: TextStyle(fontSize: 14.sp, color: Ax.muted))),
      Expanded(
        child: Text(v,
            style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w800,
                color: color ?? Ax.ink)),
      ),
    ]),
  );

  Widget _switch(String title, String? sub, bool value, ValueChanged<bool> onChanged) =>
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 0.6.h),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.ink)),
                if (sub != null)
                  Text(sub, style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
              ],
            ),
          ),
          SaSwitch(
            value: value,
            onChanged: onChanged,
          ),
        ]),
      );

  Widget _payments(WidgetRef ref) {
    final list = ref.watch(_saPaymentsProvider(uid)).asData?.value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    return SaCard(children: [
      for (final p in list)
        SaTile(
          icon: Icons.payments_rounded,
          color: Ax.goodText,
          title: '${_money(p['amount'])} د.أ · ${p['planName'] ?? ''}',
          subtitle:
              '${_d(_date(p['paymentDate']) ?? _date(p['createdAt']))} · ${p['paymentMethod'] ?? ''}',
        ),
    ]);
  }

  // ── Dialogs ─────────────────────────────────────────────────────────────

  Future<void> _notify(
      BuildContext context, Map<String, dynamic> u, String me) async {
    final t = TextEditingController();
    final b = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إشعار لـ ${saUserName(u)}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: t, decoration: const InputDecoration(labelText: 'العنوان')),
          TextField(
              controller: b,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'النص')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ابعت')),
        ],
      ),
    );
    if ((ok ?? false) && t.text.trim().isNotEmpty && context.mounted) {
      DocumentReference<Map<String, dynamic>>? sent;
      await _run(context, () async {
        sent = await SaActions.notify(uid, t.text, b.text, senderUid: me);
      }, ok: 'انبعت داخل التطبيق ✅ — عم نتأكد إذا وصل لجواله…');
      if (sent == null) return;
      // "Sent" used to be the end of it, even when the phone could not be
      // reached at all. Wait for the server's verdict and say it.
      final status = await SaActions.pushOutcome(sent!);
      if (context.mounted) AppSnackbar.auto(context, pushOutcomeText(status));
    }
  }

  Future<void> _resetPassword(BuildContext context, Map<String, dynamic> u) async {
    if (!await _confirm(context, 'كلمة سر جديدة؟',
        'رح تنعمل كلمة سر مؤقتة، والحالية بتوقف تشتغل.')) {
      return;
    }
    try {
      final (pw, email) = await SaActions.resetPassword(uid);
      await Clipboard.setData(ClipboardData(text: pw));
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('كلمة السر الجديدة'),
          content: SelectableText(
              'الإيميل: ${email.isEmpty ? (u['email'] ?? '') : email}\nكلمة السر: $pw\n\n(انسخت كلمة السر)'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام')),
          ],
        ),
      );
    } catch (e) {
      if (context.mounted) AppSnackbar.auto(context, 'ما زبط: $e');
    }
  }

  Future<void> _editProfile(
      BuildContext context, Map<String, dynamic> u, String? gymId) async {
    final f = TextEditingController(text: u['firstName'] as String? ?? '');
    final l = TextEditingController(text: u['lastName'] as String? ?? '');
    final p = TextEditingController(text: u['phone'] as String? ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: f, decoration: const InputDecoration(labelText: 'الاسم الأول')),
          TextField(controller: l, decoration: const InputDecoration(labelText: 'اسم العائلة')),
          TextField(
              controller: p,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'رقم الهاتف')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if ((ok ?? false) && context.mounted) {
      await _run(context,
          () => SaActions.editProfile(uid, gymId,
              firstName: f.text, lastName: l.text, phone: p.text));
    }
  }

  void _renew(BuildContext context, Map<String, dynamic> u) {
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RenewSubscriptionSheet(
        player: UserModel.fromMap({...u, 'uid': uid}),
        skipCommission: true,
      ),
    );
  }

  Future<void> _freeze(BuildContext context, String? gymId, DateTime? end) async {
    final days = TextEditingController(text: '7');
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تجميد الاشتراك'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: days,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'كم يوم')),
          TextField(controller: reason, decoration: const InputDecoration(labelText: 'السبب')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('جمّد')),
        ],
      ),
    );
    final n = int.tryParse(days.text.trim()) ?? 0;
    if ((ok ?? false) && n > 0 && context.mounted) {
      await _run(context,
          () => SaActions.freeze(uid, gymId, days: n, reason: reason.text, currentEnd: end));
    }
  }

  Future<void> _editSubscription(BuildContext context, WidgetRef ref,
      Map<String, dynamic> u, String? gymId, String me) async {
    final plan = TextEditingController(text: u['subscriptionPlan'] as String? ?? '');
    final total = TextEditingController(text: _money(u['totalAmount']));
    final paid = TextEditingController(text: _money(u['amountPaid']));
    var start = _date(u['subscriptionStart']) ?? DateTime.now();
    var end = _date(u['subscriptionEnd']) ?? DateTime.now().add(const Duration(days: 30));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('الاشتراك'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: plan, decoration: const InputDecoration(labelText: 'اسم الخطة')),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('من'),
                trailing: Text(_d(start)),
                onTap: () async {
                  final d = await showDatePicker(
                      context: ctx,
                      initialDate: start,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035));
                  if (d != null) setD(() => start = d);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('لحد'),
                trailing: Text(_d(end)),
                onTap: () async {
                  final d = await showDatePicker(
                      context: ctx,
                      initialDate: end,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035));
                  if (d != null) setD(() => end = d);
                },
              ),
              TextField(
                  controller: total,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'المجموع (د.أ)')),
              TextField(
                  controller: paid,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                      labelText: 'المدفوع لحد هلأ (د.أ)',
                      helperText: 'إذا زاد عن قبل بتنسجّل دفعة بالفرق')),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(context, () => ref.read(adminRepositoryProvider).updatePlayerSubscription(
          playerUid: uid,
          plan: plan.text.trim(),
          startDate: start,
          endDate: end,
          totalAmount: double.tryParse(total.text.trim()) ?? 0,
          amountPaid: double.tryParse(paid.text.trim()) ?? 0,
          paymentMethod: 'cash',
          gymId: gymId ?? '',
          playerName: saUserName(u),
          registeredByUid: me,
        ));
  }

  Future<void> _changeRole(BuildContext context, String? gymId, String current) async {
    const roles = {
      'player': 'لاعب',
      'coach': 'مدرب',
      'admin': 'أدمن نادي',
      'owner': 'صاحب نادي',
    };
    final picked = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final e in roles.entries)
            ListTile(
              title: Text(e.value),
              trailing: e.key == current
                  ? const Icon(Icons.check_rounded, color: Ax.orangeText)
                  : null,
              onTap: () => Navigator.pop(ctx, e.key),
            ),
        ]),
      ),
    );
    if (picked == null || picked == current || !context.mounted) return;
    if (await _confirm(context, 'تغيير الدور؟',
        'من ${roles[current] ?? current} إلى ${roles[picked]}. الصلاحيات بتتغيّر فوراً.')) {
      if (context.mounted) {
        await _run(context, () => SaActions.setRole(uid, gymId, picked));
      }
    }
  }

  Future<void> _pickCoach(BuildContext context, WidgetRef ref, String gymId) async {
    final coaches = await ref.read(gymCoachesStreamProvider(gymId).future);
    if (!context.mounted) return;
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            title: const Text('بدون مدرب'),
            onTap: () => Navigator.pop(ctx, const <String, dynamic>{'uid': ''}),
          ),
          for (final c in coaches)
            ListTile(
              title: Text(saUserName(c)),
              onTap: () => Navigator.pop(ctx, c),
            ),
        ]),
      ),
    );
    if (picked == null || !context.mounted) return;
    final coachUid = picked['uid'] as String? ?? '';
    await _run(context, () => SaActions.assignCoach(uid, gymId,
        coachUid: coachUid, coachName: coachUid.isEmpty ? '' : saUserName(picked)));
  }

  Future<void> _delete(BuildContext context, Map<String, dynamic> u) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الحساب'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${saUserName(u)} ما رح يقدر يدخل أبداً، وإيميله ورقمه بيتحرّروا. '
              'اكتب «حذف» للتأكيد.'),
          TextField(controller: ctrl),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim() == 'حذف'),
            child: const Text('احذف', style: TextStyle(color: Ax.danger)),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await _run(context, () => SaActions.deleteAccount(uid), ok: 'انحذف الحساب');
    if (context.mounted) Navigator.of(context).maybePop();
  }
}
