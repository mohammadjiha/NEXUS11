import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/role_utils.dart';
import '../shell/sa_actions.dart';
import '../shell/sa_ui.dart';
import 'sa_audit_log_screen.dart';
import 'sa_coach_screen.dart';
import 'sa_data_views.dart';
import 'sa_player_data_screen.dart';

HttpsCallable _fn(String name) =>
    FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable(name);

/// The "see everything / control everything" part of a person's page:
/// their full data, their history in the audit log, sign-in and security,
/// and the per-person switches only the super admin holds.
class SaAccountOversight extends StatefulWidget {
  const SaAccountOversight({super.key, required this.user});
  final Map<String, dynamic> user;

  @override
  State<SaAccountOversight> createState() => _SaAccountOversightState();
}

class _SaAccountOversightState extends State<SaAccountOversight> {
  Map<String, dynamic>? _lock;
  bool _lockLoading = false;

  Map<String, dynamic> get u => widget.user;
  String get uid => '${u['uid']}';
  String get email => '${u['email'] ?? ''}'.trim();

  Future<void> _loadLock({bool clear = false}) async {
    if (email.isEmpty) return;
    setState(() => _lockLoading = true);
    try {
      final r = await _fn('superAdminLoginLock')
          .call<Map<String, dynamic>>({'email': email, 'clear': clear});
      if (mounted) setState(() => _lock = Map<String, dynamic>.from(r.data));
    } catch (e) {
      if (mounted) setState(() => _lock = {'error': '$e'});
    } finally {
      if (mounted) setState(() => _lockLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = '${u['role'] ?? 'player'}';
    final isSa = AppRole.isSuperAdmin(role);
    final name = saUserName(u);
    final lastLogin = saDate(u['lastLogin']);
    final created = saDate(u['createdAt']);

    String lockText() {
      if (_lockLoading) return 'عم نقرا…';
      final l = _lock;
      if (l == null) return 'اضغط لتعرف محاولات الدخول الغلط';
      if (l['error'] != null) return 'ما زبط: ${l['error']}';
      final last = l['lastSignInMs'] is num
          ? DateTime.fromMillisecondsSinceEpoch((l['lastSignInMs'] as num).toInt())
          : null;
      return [
        l['locked'] == true
            ? '🔒 مقفول لحد ${saWhen(DateTime.fromMillisecondsSinceEpoch((l['lockedUntilMs'] as num).toInt()))}'
            : 'مش مقفول',
        '${l['failedAttempts'] ?? 0} محاولة غلط',
        'آخر دخول ناجح: ${saWhen(last)}',
      ].join(' · ');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SaSectionTitle('اطلاع كامل'),
        SaCard(children: [
          SaTile(
            icon: Icons.folder_open_rounded,
            color: Ax.blueText,
            title: 'الملف الكامل',
            subtitle: 'تمارين، أكل، قياسات، صور، إشعارات، محادثات، طلبات…',
            onTap: () => saPush(context, SaPersonDataScreen(uid: uid, name: name)),
          ),
          if (role == 'coach')
            SaTile(
              icon: Icons.sports_rounded,
              color: Ax.orangeText,
              title: 'لوحة المدرب',
              subtitle: 'لاعبينه، مين بستنّى رده، قوالبه، ونقل لاعبينه',
              onTap: () => saPush(context, SaCoachScreen(coach: u)),
            ),
          SaTile(
            icon: Icons.history_edu_rounded,
            title: 'سجل الحركات على هالحساب',
            subtitle: 'مين غيّر شو ومتى',
            onTap: () => saPush(
              context,
              SaAuditLogScreen(targetId: uid, title: 'حركات $name'),
            ),
          ),
          SaTile(
            icon: Icons.schedule_rounded,
            title: 'آخر فتح للتطبيق',
            subtitle:
                '${saWhen(lastLogin)} (${saAgo(lastLogin)}) · الحساب من ${saDay(created)}',
          ),
        ]),
        const SaSectionTitle('الدخول والأمان'),
        SaCard(children: [
          SaTile(
            icon: Icons.lock_clock_rounded,
            title: 'قفل محاولات الدخول',
            subtitle: lockText(),
            onTap: email.isEmpty ? null : () => _loadLock(),
            trailing: (_lock?['locked'] == true || ((_lock?['failedAttempts'] as num?) ?? 0) > 0)
                ? TextButton(
                    onPressed: () => _loadLock(clear: true),
                    child: const Text('فكّه'),
                  )
                : null,
          ),
          if (!isSa) ...[
            SaTile(
              icon: Icons.logout_rounded,
              color: Ax.danger,
              title: 'تسجيل خروج من كل الأجهزة',
              subtitle: saDate(u['forceSignOutAt']) == null
                  ? 'بيطلع فوراً من أي جهاز فاتح عليه'
                  : 'آخر مرة: ${saWhen(saDate(u['forceSignOutAt']))}',
              onTap: () async {
                if (!await saConfirm(context, 'تطليعه من كل الأجهزة؟',
                    'رح يطلع من التطبيق على كل جهاز، ولازم يسجّل دخول من جديد.',
                    yes: 'طلّعه', danger: true)) {
                  return;
                }
                if (!context.mounted) return;
                await saRun(context,
                    () => _fn('superAdminForceSignOut').call({'uid': uid}),
                    ok: 'طلع من كل الأجهزة ✅');
              },
            ),
            SaTile(
              icon: Icons.alternate_email_rounded,
              title: 'تغيير الإيميل',
              subtitle: email.isEmpty ? 'ما عنده إيميل' : '\u2066$email\u2069',
              onTap: () async {
                final v = await saAskText(context, 'الإيميل الجديد',
                    initial: email, keyboard: TextInputType.emailAddress);
                if (v == null || v.isEmpty || v == email || !context.mounted) return;
                await saRun(
                    context,
                    () => _fn('superAdminChangeEmail')
                        .call({'uid': uid, 'email': v}),
                    ok: 'تغيّر الإيميل ✅ — بيدخل فيه من هلأ');
              },
            ),
          ],
        ]),
        const SaSectionTitle('مفاتيح السوبر أدمن'),
        SaCard(children: [
          _switch(
            context,
            'ممنوع من النشر بالمجتمع',
            'بيضل يشوف المجتمع بس ما بينشر ولا بيعلّق',
            u['communityBanned'] == true,
            (v) => SaActions.setFlag(uid, 'communityBanned', v),
          ),
          _switch(
            context,
            'إيقاف ميزات الذكاء الاصطناعي',
            'المدرب الذكي، ماسح الطعام، فاحص الأداء، الشات الذكي',
            u['aiDisabled'] == true,
            (v) => SaActions.setFlag(uid, 'aiDisabled', v),
          ),
        ]),
      ],
    );
  }

  Widget _switch(BuildContext context, String title, String sub, bool value,
          Future<void> Function(bool) set) =>
      SaTile(
        icon: value ? Icons.toggle_on_rounded : Icons.toggle_off_rounded,
        color: value ? Ax.danger : Ax.muted,
        title: title,
        subtitle: sub,
        trailing: SaSwitch(
          value: value,
          onChanged: (v) => saRun(context, () => set(v)),
        ),
      );
}
