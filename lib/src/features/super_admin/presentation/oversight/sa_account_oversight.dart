import 'package:flutter/material.dart';
import 'package:nexus/core/localization/app_localizations.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/role_utils.dart';
import '../../data/sa_actions.dart';
import '../../data/super_admin_repository.dart';
import '../shell/sa_ui.dart';
import 'sa_audit_log_screen.dart';
import 'sa_coach_screen.dart';
import 'sa_data_views.dart';
import 'sa_player_data_screen.dart';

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
  Future<Map<String, dynamic>> _fn(String name, Map<String, dynamic> data) =>
      saRead(context, superAdminRepositoryProvider).callFunction(name, data);

  Map<String, dynamic>? _lock;
  bool _lockLoading = false;

  Map<String, dynamic> get u => widget.user;
  String get uid => '${u['uid']}';
  String get email => '${u['email'] ?? ''}'.trim();

  Future<void> _loadLock({bool clear = false}) async {
    if (email.isEmpty) return;
    setState(() => _lockLoading = true);
    try {
      final r = await _fn('superAdminLoginLock', {'email': email, 'clear': clear});
      if (mounted) setState(() => _lock = r);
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
      if (_lockLoading) return L.t('Reading…', 'عم نقرا…');
      final l = _lock;
      if (l == null) return L.t('Tap to see failed sign-in attempts', 'اضغط لتعرف محاولات الدخول الغلط');
      if (l['error'] != null) return L.t("Didn't work: ${l['error']}", 'ما زبط: ${l['error']}');
      final last = l['lastSignInMs'] is num
          ? DateTime.fromMillisecondsSinceEpoch((l['lastSignInMs'] as num).toInt())
          : null;
      if (l['protectionProvider'] == 'firebase-auth') {
        return L.t(
          'Sign-in protection is managed by Firebase Authentication. Last successful sign-in: ${saWhen(last)}',
          'حماية محاولات الدخول مُدارة من Firebase Authentication. آخر دخول ناجح: ${saWhen(last)}',
        );
      }
      return [
        l['locked'] == true
            ? L.t("🔒 Locked until ${saWhen(DateTime.fromMillisecondsSinceEpoch((l['lockedUntilMs'] as num).toInt()))}", '🔒 مقفول لحد ${saWhen(DateTime.fromMillisecondsSinceEpoch((l['lockedUntilMs'] as num).toInt()))}')
            : L.t('Not locked', 'مش مقفول'),
        L.t("${l['failedAttempts'] ?? 0} failed attempts", '${l['failedAttempts'] ?? 0} محاولة غلط'),
        L.t('Last successful sign-in: ${saWhen(last)}', 'آخر دخول ناجح: ${saWhen(last)}'),
      ].join(' · ');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SaSectionTitle(L.t('Full view', 'اطلاع كامل')),
        SaCard(children: [
          SaTile(
            icon: Icons.folder_open_rounded,
            color: Ax.blueText,
            title: L.t('Full profile', 'الملف الكامل'),
            subtitle: L.t('Workouts, food, measurements, photos, notifications, chats, requests…', 'تمارين، أكل، قياسات، صور، إشعارات، محادثات، طلبات…'),
            onTap: () => saPush(context, SaPersonDataScreen(uid: uid, name: name)),
          ),
          if (role == 'coach')
            SaTile(
              icon: Icons.sports_rounded,
              color: Ax.orangeText,
              title: L.t('Coach dashboard', 'لوحة المدرب'),
              subtitle: L.t("Their players, who's waiting for a reply, their templates, and moving their players", 'لاعبينه، مين بستنّى رده، قوالبه، ونقل لاعبينه'),
              onTap: () => saPush(context, SaCoachScreen(coach: u)),
            ),
          SaTile(
            icon: Icons.history_edu_rounded,
            title: L.t('Activity log for this account', 'سجل الحركات على هالحساب'),
            subtitle: L.t('Who changed what and when', 'مين غيّر شو ومتى'),
            onTap: () => saPush(
              context,
              SaAuditLogScreen(targetId: uid, title: L.t("$name's activity", 'حركات $name')),
            ),
          ),
          SaTile(
            icon: Icons.schedule_rounded,
            title: L.t('Last opened the app', 'آخر فتح للتطبيق'),
            subtitle:
                L.t('${saWhen(lastLogin)} (${saAgo(lastLogin)}) · account since ${saDay(created)}', '${saWhen(lastLogin)} (${saAgo(lastLogin)}) · الحساب من ${saDay(created)}'),
          ),
        ]),
        SaSectionTitle(L.t('Sign-in and security', 'الدخول والأمان')),
        SaCard(children: [
          SaTile(
            icon: Icons.lock_clock_rounded,
            title: L.t('Sign-in protection', 'حماية تسجيل الدخول'),
            subtitle: lockText(),
            onTap: email.isEmpty ? null : () => _loadLock(),
            trailing: (_lock?['locked'] == true || ((_lock?['failedAttempts'] as num?) ?? 0) > 0)
                ? TextButton(
                    onPressed: () => _loadLock(clear: true),
                    child: Text(L.t('Unlock', 'فكّه')),
                  )
                : null,
          ),
          if (!isSa) ...[
            SaTile(
              icon: Icons.logout_rounded,
              color: Ax.danger,
              title: L.t('Sign out of all devices', 'تسجيل خروج من كل الأجهزة'),
              subtitle: saDate(u['forceSignOutAt']) == null
                  ? L.t('Signs them out right away on any open device', 'بيطلع فوراً من أي جهاز فاتح عليه')
                  : L.t("Last time: ${saWhen(saDate(u['forceSignOutAt']))}", 'آخر مرة: ${saWhen(saDate(u['forceSignOutAt']))}'),
              onTap: () async {
                if (!await saConfirm(context, L.t('Sign them out of all devices?', 'تطليعه من كل الأجهزة؟'),
                    L.t("They'll be signed out of the app on every device and have to sign in again.", 'رح يطلع من التطبيق على كل جهاز، ولازم يسجّل دخول من جديد.'),
                    yes: L.t('Sign out', 'طلّعه'), danger: true)) {
                  return;
                }
                if (!context.mounted) return;
                await saRun(context,
                    () => _fn('superAdminForceSignOut', {'uid': uid}),
                    ok: L.t('Signed out of all devices ✅', 'طلع من كل الأجهزة ✅'));
              },
            ),
            SaTile(
              icon: Icons.alternate_email_rounded,
              title: L.t('Change email', 'تغيير الإيميل'),
              subtitle: email.isEmpty ? 'ما عنده إيميل' : '\u2066$email\u2069',
              onTap: () async {
                final v = await saAskText(context, L.t('New email', 'الإيميل الجديد'),
                    initial: email, keyboard: TextInputType.emailAddress);
                if (v == null || v.isEmpty || v == email || !context.mounted) return;
                await saRun(
                    context,
                    () => _fn('superAdminChangeEmail', {'uid': uid, 'email': v}),
                    ok: L.t('Email changed ✅ — they sign in with it from now on', 'تغيّر الإيميل ✅ — بيدخل فيه من هلأ'));
              },
            ),
          ],
        ]),
        SaSectionTitle(L.t('Super admin switches', 'مفاتيح السوبر أدمن')),
        SaCard(children: [
          _switch(
            context,
            L.t('Banned from posting in the community', 'ممنوع من النشر بالمجتمع'),
            L.t("Can still see the community but can't post or comment", 'بيضل يشوف المجتمع بس ما بينشر ولا بيعلّق'),
            u['communityBanned'] == true,
            (v) => SaActions.setFlag(uid, 'communityBanned', v),
          ),
          _switch(
            context,
            L.t('Turn off AI features', 'إيقاف ميزات الذكاء الاصطناعي'),
            L.t('Smart coach, food scanner, form checker, smart chat', 'المدرب الذكي، ماسح الطعام، فاحص الأداء، الشات الذكي'),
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
