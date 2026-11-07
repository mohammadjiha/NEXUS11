import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:nexus/core/localization/app_localizations.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../shell/sa_actions.dart';
import '../shell/sa_ui.dart';
import 'sa_audit_log_screen.dart';
import 'sa_community_screen.dart';
import 'sa_data_views.dart';

/// The parts of a gym the super admin's gym page did not show — its plans,
/// money, machines, attendance history, staff content — and the controls
/// over the gym itself: owner, code, size limits, archive.
class SaGymOversight extends StatelessWidget {
  const SaGymOversight({super.key, required this.gym, required this.people});
  final Map<String, dynamic> gym;
  final List<Map<String, dynamic>> people;

  String get _id => '${gym['id']}';
  String get _name => '${gym['name'] ?? _id}';

  CollectionReference<Map<String, dynamic>> _sub(String c) =>
      FirebaseFirestore.instance.collection('gyms').doc(_id).collection(c);

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    final archived = gym['archived'] == true;
    final maxPlayers = (gym['maxPlayers'] as num?)?.toInt() ?? 0;
    final maxCoaches = (gym['maxCoaches'] as num?)?.toInt() ?? 0;
    final owner = people.firstWhere((p) => p['uid'] == gym['ownerId'],
        orElse: () => const <String, dynamic>{});

    Widget list(String title, IconData icon, Query<Map<String, dynamic>> q,
            {String Function(Map<String, dynamic>)? t,
            String Function(Map<String, dynamic>)? s,
            bool delete = false,
            bool ordered = false}) =>
        SaTile(
          icon: icon,
          title: title,
          trailing: SaCount(q),
          onTap: () => saPush(
            context,
            SaListScreen(
              title: title,
              subtitle: _name,
              query: q,
              icon: icon,
              itemTitle: t,
              itemSubtitle: s,
              allowDelete: delete,
              orderedByQuery: ordered,
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SaSectionTitle(L.t('Club overview', 'اطلاع على النادي')),
        SaCard(children: [
          SaTile(
            icon: Icons.history_edu_rounded,
            color: Ax.blueText,
            title: L.t('Club activity log', 'سجل الحركات بالنادي'),
            subtitle: L.t('Every change made by the admin, the coaches or you', 'كل تعديل عمله الأدمن أو المدربين أو إنت'),
            onTap: () => saPush(context,
                SaAuditLogScreen(gymId: _id, title: L.t('$_name activity', 'حركات $_name'))),
          ),
          list(L.t('Subscription plans', 'خطط الاشتراك'), Icons.sell_rounded, _sub('plans'),
              t: (d) => '${d['name'] ?? d['title'] ?? ''}',
              s: (d) => [
                    if (d['price'] != null) L.t("${saMoney(d['price'])} JD", '${saMoney(d['price'])} د.أ'),
                    if (d['durationDays'] != null) L.t("${d['durationDays']} days", '${d['durationDays']} يوم'),
                    if (d['months'] != null) L.t("${d['months']} months", '${d['months']} شهر'),
                  ].join(' · '),
              delete: true),
          list(L.t('Subscription plans (old)', 'خطط الاشتراك (القديمة)'), Icons.sell_outlined,
              _sub('subscriptionPlans'),
              t: (d) => '${d['name'] ?? d['title'] ?? ''}', delete: true),
          list(
            L.t('All payments', 'كل المدفوعات'),
            Icons.payments_rounded,
            db
                .collectionGroup('payments')
                .where('gymId', isEqualTo: _id)
                .orderBy('createdAt', descending: true),
            t: (d) => L.t("${saMoney(d['amount'])} JD · ${d['playerName'] ?? ''}", '${saMoney(d['amount'])} د.أ · ${d['playerName'] ?? ''}'),
            s: (d) =>
                '${d['planName'] ?? ''} · ${d['paymentMethod'] ?? ''} · ${saWhen(saDocTime(d))}',
            ordered: true,
          ),
          list(L.t('Expenses', 'المصاريف'), Icons.receipt_rounded, _sub('expenses'),
              t: (d) => L.t("${saMoney(d['amount'])} JD · ${d['title'] ?? d['category'] ?? ''}", '${saMoney(d['amount'])} د.أ · ${d['title'] ?? d['category'] ?? ''}'),
              delete: true),
          list(L.t('Commission invoices', 'فواتير العمولة'), Icons.receipt_long_rounded,
              _sub('commissionInvoices')),
          list(L.t('Machines and QR codes', 'الأجهزة وأكواد QR'), Icons.qr_code_2_rounded, _sub('machines'),
              t: (d) => '${d['name'] ?? d['code'] ?? ''}',
              s: (d) => '${d['code'] ?? ''} · ${d['status'] ?? ''}',
              delete: true),
          list(L.t('Machine reports', 'بلاغات الأجهزة'), Icons.build_circle_rounded,
              _sub('machine_reports'),
              t: (d) => '${d['machineName'] ?? d['machineId'] ?? ''}',
              s: (d) => '${d['status'] ?? ''} · ${d['note'] ?? d['reason'] ?? ''}',
              delete: true),
          list(L.t('Attendance log (manual check-in)', 'سجل الحضور (تسجيل يدوي)'), Icons.how_to_reg_rounded,
              _sub('checkins'),
              t: (d) => '${d['playerName'] ?? d['name'] ?? d['uid'] ?? ''}'),
          list(L.t('Automatic visits', 'الزيارات التلقائية'), Icons.directions_walk_rounded,
              _sub('visits'),
              t: (d) => '${d['uid'] ?? ''} · ${d['dateKey'] ?? ''}',
              s: (d) => d['checkedIn'] == true ? L.t('Counted as attendance', 'انحسب حضور') : L.t('Visit', 'زيارة')),
          list(L.t('Invitations (emails allowed to sign up)', 'الدعوات (إيميلات مسموحلها تسجّل)'), Icons.mail_lock_rounded,
              _sub('memberEmails'),
              s: (d) => '${d['role'] ?? ''} · ${d['firstName'] ?? ''} ${d['lastName'] ?? ''}',
              delete: true),
          list(L.t('Coach templates', 'قوالب المدربين'), Icons.view_list_rounded,
              db.collection('coachWorkoutTemplates').where('gymId', isEqualTo: _id),
              t: (d) => '${d['title'] ?? d['name'] ?? ''}', delete: true),
          list(L.t('Admin notifications to players', 'إشعارات الإدارة للاعبين'), Icons.campaign_rounded,
              _sub('admin_notifications'),
              t: (d) => '${d['title'] ?? ''}', s: (d) => '${d['body'] ?? ''}'),
          list(L.t('Your messages to the club', 'رسائلك للنادي'), Icons.mail_rounded, _sub('super_admin_messages'),
              t: (d) => '${d['title'] ?? ''}',
              s: (d) => '${d['read'] == true ? 'مقروءة' : 'مش مقروءة'} · ${saWhen(saDocTime(d))}'),
          list(L.t('Import history', 'سجل الاستيراد'), Icons.upload_file_rounded, _sub('importHistory')),
          SaTile(
            icon: Icons.dynamic_feed_rounded,
            title: L.t('Club community and challenges', 'مجتمع النادي والتحديات'),
            onTap: () => saPush(context, SaCommunityScreen(gymId: _id, gymName: _name)),
          ),
        ]),
        SaSectionTitle(L.t('More controls', 'تحكم إضافي')),
        SaCard(children: [
          SaTile(
            icon: Icons.manage_accounts_rounded,
            color: Ax.orangeText,
            title: L.t('Club owner', 'مالك النادي'),
            subtitle: owner.isEmpty ? L.t('Not set', 'مش محدّد') : saUserName(owner),
            onTap: () => _changeOwner(context, owner),
          ),
          SaTile(
            icon: Icons.pin_rounded,
            title: L.t('Club code', 'كود النادي'),
            subtitle: L.t("${gym['gymCode'] ?? _id} — new players sign up with it", '${gym['gymCode'] ?? _id} — اللاعبين الجدد بيسجّلوا فيه'),
            onTap: () => _changeCode(context),
          ),
          SaTile(
            icon: Icons.groups_rounded,
            title: L.t('Player limit', 'حد أقصى للاعبين'),
            subtitle: maxPlayers <= 0 ? L.t('No limit', 'بلا حد') : L.t('$maxPlayers players', '$maxPlayers لاعب'),
            onTap: () => _limit(context, 'maxPlayers', 'حد اللاعبين', maxPlayers),
          ),
          SaTile(
            icon: Icons.sports_rounded,
            title: L.t('Coach limit', 'حد أقصى للمدربين'),
            subtitle: maxCoaches <= 0 ? L.t('No limit', 'بلا حد') : L.t('$maxCoaches coaches', '$maxCoaches مدرب'),
            onTap: () => _limit(context, 'maxCoaches', 'حد المدربين', maxCoaches),
          ),
          SaTile(
            icon: archived ? Icons.unarchive_rounded : Icons.archive_rounded,
            color: archived ? Ax.goodText : Ax.danger,
            title: archived ? L.t('Restore from the archive', 'رجّعه من الأرشيف') : L.t('Archive the club', 'أرشفة النادي'),
            subtitle: archived
                ? L.t('Archived and suspended — it shows in the club list again (you reactivate it yourself)', 'مؤرشف وموقوف — بيرجع ظاهر بقائمة الأندية (وبتفعّله لحال)')
                : L.t('Suspends it and hides it from the list — nothing gets deleted', 'بيوقفه وبيخفيه من القائمة — بدون ما ينحذف شي'),
            onTap: () async {
              if (!archived &&
                  !await saConfirm(context, L.t('Archive $_name?', 'أرشفة $_name؟'),
                      L.t('The club will stop for everyone and disappear from the list. All its data stays.', 'النادي رح يوقف عند الكل وينخفي من القائمة. البيانات كلها بتضل.'),
                      yes: L.t('Archive', 'أرشف'), danger: true)) {
                return;
              }
              if (!context.mounted) return;
              await saRun(
                  context,
                  () => SaActions.updateGym(_id, {
                        'archived': !archived,
                        if (!archived) 'isActive': false,
                        if (!archived) 'archivedAt': FieldValue.serverTimestamp(),
                      }));
            },
          ),
        ]),
      ],
    );
  }

  Future<void> _limit(
      BuildContext context, String field, String title, int current) async {
    final v = await saAskText(context, L.t('$title (0 = no limit)', '$title (0 = بلا حد)'),
        initial: current <= 0 ? '' : '$current', keyboard: TextInputType.number);
    if (v == null || !context.mounted) return;
    final n = int.tryParse(v.isEmpty ? '0' : v);
    if (n == null || n < 0) return;
    await saRun(context, () => SaActions.updateGym(_id, {field: n}));
  }

  Future<void> _changeCode(BuildContext context) async {
    final current = '${gym['gymCode'] ?? _id}';
    final v = await saAskText(context, L.t('New club code', 'كود النادي الجديد'), initial: current);
    if (v == null || !context.mounted) return;
    final code = v.trim();
    if (code == current || code.isEmpty) return;
    if (!RegExp(r'^[A-Za-z0-9\-]{3,20}$').hasMatch(code)) {
      await saRun(context, () async => throw StateError(L.t('The code is 3 to 20 English letters/digits', 'الكود من 3 لـ 20 حرف/رقم إنجليزي')));
      return;
    }
    if (!await saConfirm(context, L.t('Change the code to $code?', 'تغيير الكود لـ $code؟'),
        L.t("The old code ($current) will stop working for new sign-ups. Current members aren't affected.", 'الكود القديم ($current) رح يوقف يشتغل للتسجيل الجديد. الأعضاء الحاليين ما بيتأثروا.'))) {
      return;
    }
    if (!context.mounted) return;
    await saRun(context, () async {
      final db = FirebaseFirestore.instance;
      final taken = await db.collection('gyms').where('gymCode', isEqualTo: code).get();
      final byId = await db.collection('gyms').doc(code).get();
      if (taken.docs.any((d) => d.id != _id) || (byId.exists && byId.id != _id)) {
        throw StateError(L.t('The code is used by another club', 'الكود مستعمل لنادي ثاني'));
      }
      await SaActions.updateGym(_id, {'gymCode': code});
      final members = await db.collection('users').where('gymId', isEqualTo: _id).get();
      for (var i = 0; i < members.docs.length; i += 400) {
        final b = db.batch();
        for (final d in members.docs.skip(i).take(400)) {
          b.update(d.reference, {'gymCode': code});
        }
        await b.commit();
      }
    }, ok: L.t('Code changed ✅', 'تغيّر الكود ✅'));
  }

  Future<void> _changeOwner(
      BuildContext context, Map<String, dynamic> oldOwner) async {
    final staff = people
        .where((p) =>
            p['uid'] != oldOwner['uid'] &&
            const {'admin', 'gym_admin', 'coach', 'owner'}
                .contains('${p['role']}'.toLowerCase()))
        .toList();
    if (staff.isEmpty) {
      await saRun(context,
          () async => throw StateError(L.t("There's no admin or coach in the club to make owner. Add one first.", 'ما في أدمن أو مدرب بالنادي ليصير مالك. ضيفه أول.')));
      return;
    }
    final pick = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final p in staff)
            ListTile(
              leading: const Icon(Icons.person_rounded),
              title: Text(saUserName(p)),
              subtitle: Text(saRoleLabel(p['role'] as String?)),
              onTap: () => Navigator.pop(ctx, p),
            ),
        ]),
      ),
    );
    if (pick == null || !context.mounted) return;
    if (!await saConfirm(context, L.t('Make ${saUserName(pick)} the new owner?', '${saUserName(pick)} مالك جديد؟'),
        oldOwner.isEmpty
            ? L.t("They'll become the owner of $_name.", 'رح يصير مالك $_name.')
            : L.t('${saUserName(oldOwner)} will become a club admin instead of owner.', '${saUserName(oldOwner)} رح يصير أدمن بالنادي بدل مالك.'))) {
      return;
    }
    if (!context.mounted) return;
    await saRun(context, () async {
      final db = FirebaseFirestore.instance;
      final gymRef = db.collection('gyms').doc(_id);
      final newUid = '${pick['uid']}';
      final newEmail = '${pick['email'] ?? ''}'.trim().toLowerCase();
      await SaActions.setRole(newUid, _id, 'owner');
      if (oldOwner.isNotEmpty) {
        await SaActions.setRole('${oldOwner['uid']}', _id, 'admin');
        final oldEmail = '${oldOwner['email'] ?? ''}'.trim().toLowerCase();
        if (oldEmail.isNotEmpty) {
          final inv = gymRef.collection('memberEmails').doc(oldEmail);
          if ((await inv.get()).exists) {
            await inv.set({'role': 'admin'}, SetOptions(merge: true));
          }
        }
      }
      if (newEmail.isNotEmpty) {
        final inv = gymRef.collection('memberEmails').doc(newEmail);
        if ((await inv.get()).exists) {
          await inv.set({'role': 'owner'}, SetOptions(merge: true));
        }
        await gymRef
            .collection('private')
            .doc('owner')
            .set({'ownerEmail': newEmail}, SetOptions(merge: true));
      }
      await SaActions.updateGym(_id, {'ownerId': newUid});
    }, ok: L.t('Owner changed ✅', 'تغيّر المالك ✅'));
  }
}
