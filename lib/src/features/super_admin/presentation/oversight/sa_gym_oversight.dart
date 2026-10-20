import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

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
        const SaSectionTitle('اطلاع على النادي'),
        SaCard(children: [
          SaTile(
            icon: Icons.history_edu_rounded,
            color: Ax.blueText,
            title: 'سجل الحركات بالنادي',
            subtitle: 'كل تعديل عمله الأدمن أو المدربين أو إنت',
            onTap: () => saPush(context,
                SaAuditLogScreen(gymId: _id, title: 'حركات $_name')),
          ),
          list('خطط الاشتراك', Icons.sell_rounded, _sub('plans'),
              t: (d) => '${d['name'] ?? d['title'] ?? ''}',
              s: (d) => [
                    if (d['price'] != null) '${saMoney(d['price'])} د.أ',
                    if (d['durationDays'] != null) '${d['durationDays']} يوم',
                    if (d['months'] != null) '${d['months']} شهر',
                  ].join(' · '),
              delete: true),
          list('خطط الاشتراك (القديمة)', Icons.sell_outlined,
              _sub('subscriptionPlans'),
              t: (d) => '${d['name'] ?? d['title'] ?? ''}', delete: true),
          list(
            'كل المدفوعات',
            Icons.payments_rounded,
            db
                .collectionGroup('payments')
                .where('gymId', isEqualTo: _id)
                .orderBy('createdAt', descending: true),
            t: (d) => '${saMoney(d['amount'])} د.أ · ${d['playerName'] ?? ''}',
            s: (d) =>
                '${d['planName'] ?? ''} · ${d['paymentMethod'] ?? ''} · ${saWhen(saDocTime(d))}',
            ordered: true,
          ),
          list('المصاريف', Icons.receipt_rounded, _sub('expenses'),
              t: (d) => '${saMoney(d['amount'])} د.أ · ${d['title'] ?? d['category'] ?? ''}',
              delete: true),
          list('فواتير العمولة', Icons.receipt_long_rounded,
              _sub('commissionInvoices')),
          list('الأجهزة وأكواد QR', Icons.qr_code_2_rounded, _sub('machines'),
              t: (d) => '${d['name'] ?? d['code'] ?? ''}',
              s: (d) => '${d['code'] ?? ''} · ${d['status'] ?? ''}',
              delete: true),
          list('بلاغات الأجهزة', Icons.build_circle_rounded,
              _sub('machine_reports'),
              t: (d) => '${d['machineName'] ?? d['machineId'] ?? ''}',
              s: (d) => '${d['status'] ?? ''} · ${d['note'] ?? d['reason'] ?? ''}',
              delete: true),
          list('سجل الحضور (تسجيل يدوي)', Icons.how_to_reg_rounded,
              _sub('checkins'),
              t: (d) => '${d['playerName'] ?? d['name'] ?? d['uid'] ?? ''}'),
          list('الزيارات التلقائية', Icons.directions_walk_rounded,
              _sub('visits'),
              t: (d) => '${d['uid'] ?? ''} · ${d['dateKey'] ?? ''}',
              s: (d) => d['checkedIn'] == true ? 'انحسب حضور' : 'زيارة'),
          list('الدعوات (إيميلات مسموحلها تسجّل)', Icons.mail_lock_rounded,
              _sub('memberEmails'),
              s: (d) => '${d['role'] ?? ''} · ${d['firstName'] ?? ''} ${d['lastName'] ?? ''}',
              delete: true),
          list('قوالب المدربين', Icons.view_list_rounded,
              db.collection('coachWorkoutTemplates').where('gymId', isEqualTo: _id),
              t: (d) => '${d['title'] ?? d['name'] ?? ''}', delete: true),
          list('إشعارات الإدارة للاعبين', Icons.campaign_rounded,
              _sub('admin_notifications'),
              t: (d) => '${d['title'] ?? ''}', s: (d) => '${d['body'] ?? ''}'),
          list('رسائلك للنادي', Icons.mail_rounded, _sub('super_admin_messages'),
              t: (d) => '${d['title'] ?? ''}',
              s: (d) => '${d['read'] == true ? 'مقروءة' : 'مش مقروءة'} · ${saWhen(saDocTime(d))}'),
          list('سجل الاستيراد', Icons.upload_file_rounded, _sub('importHistory')),
          SaTile(
            icon: Icons.dynamic_feed_rounded,
            title: 'مجتمع النادي والتحديات',
            onTap: () => saPush(context, SaCommunityScreen(gymId: _id, gymName: _name)),
          ),
        ]),
        const SaSectionTitle('تحكم إضافي'),
        SaCard(children: [
          SaTile(
            icon: Icons.manage_accounts_rounded,
            color: Ax.orangeText,
            title: 'مالك النادي',
            subtitle: owner.isEmpty ? 'مش محدّد' : saUserName(owner),
            onTap: () => _changeOwner(context, owner),
          ),
          SaTile(
            icon: Icons.pin_rounded,
            title: 'كود النادي',
            subtitle: '${gym['gymCode'] ?? _id} — اللاعبين الجدد بيسجّلوا فيه',
            onTap: () => _changeCode(context),
          ),
          SaTile(
            icon: Icons.groups_rounded,
            title: 'حد أقصى للاعبين',
            subtitle: maxPlayers <= 0 ? 'بلا حد' : '$maxPlayers لاعب',
            onTap: () => _limit(context, 'maxPlayers', 'حد اللاعبين', maxPlayers),
          ),
          SaTile(
            icon: Icons.sports_rounded,
            title: 'حد أقصى للمدربين',
            subtitle: maxCoaches <= 0 ? 'بلا حد' : '$maxCoaches مدرب',
            onTap: () => _limit(context, 'maxCoaches', 'حد المدربين', maxCoaches),
          ),
          SaTile(
            icon: archived ? Icons.unarchive_rounded : Icons.archive_rounded,
            color: archived ? Ax.goodText : Ax.danger,
            title: archived ? 'رجّعه من الأرشيف' : 'أرشفة النادي',
            subtitle: archived
                ? 'مؤرشف وموقوف — بيرجع ظاهر بقائمة الأندية (وبتفعّله لحال)'
                : 'بيوقفه وبيخفيه من القائمة — بدون ما ينحذف شي',
            onTap: () async {
              if (!archived &&
                  !await saConfirm(context, 'أرشفة $_name؟',
                      'النادي رح يوقف عند الكل وينخفي من القائمة. البيانات كلها بتضل.',
                      yes: 'أرشف', danger: true)) {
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
    final v = await saAskText(context, '$title (0 = بلا حد)',
        initial: current <= 0 ? '' : '$current', keyboard: TextInputType.number);
    if (v == null || !context.mounted) return;
    final n = int.tryParse(v.isEmpty ? '0' : v);
    if (n == null || n < 0) return;
    await saRun(context, () => SaActions.updateGym(_id, {field: n}));
  }

  Future<void> _changeCode(BuildContext context) async {
    final current = '${gym['gymCode'] ?? _id}';
    final v = await saAskText(context, 'كود النادي الجديد', initial: current);
    if (v == null || !context.mounted) return;
    final code = v.trim();
    if (code == current || code.isEmpty) return;
    if (!RegExp(r'^[A-Za-z0-9\-]{3,20}$').hasMatch(code)) {
      await saRun(context, () async => throw StateError('الكود من 3 لـ 20 حرف/رقم إنجليزي'));
      return;
    }
    if (!await saConfirm(context, 'تغيير الكود لـ $code؟',
        'الكود القديم ($current) رح يوقف يشتغل للتسجيل الجديد. الأعضاء الحاليين ما بيتأثروا.')) {
      return;
    }
    if (!context.mounted) return;
    await saRun(context, () async {
      final db = FirebaseFirestore.instance;
      final taken = await db.collection('gyms').where('gymCode', isEqualTo: code).get();
      final byId = await db.collection('gyms').doc(code).get();
      if (taken.docs.any((d) => d.id != _id) || (byId.exists && byId.id != _id)) {
        throw StateError('الكود مستعمل لنادي ثاني');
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
    }, ok: 'تغيّر الكود ✅');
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
          () async => throw StateError('ما في أدمن أو مدرب بالنادي ليصير مالك. ضيفه أول.'));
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
    if (!await saConfirm(context, '${saUserName(pick)} مالك جديد؟',
        oldOwner.isEmpty
            ? 'رح يصير مالك $_name.'
            : '${saUserName(oldOwner)} رح يصير أدمن بالنادي بدل مالك.')) {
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
    }, ok: 'تغيّر المالك ✅');
  }
}
