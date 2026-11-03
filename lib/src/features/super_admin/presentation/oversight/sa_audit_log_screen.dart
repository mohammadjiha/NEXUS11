import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../shell/sa_ui.dart';
import 'sa_data_views.dart';
import '../../../../core/utils/debounce.dart';

/// Every change staff made — written by the audit triggers
/// (functions/index.js auditUserChanges / auditGymChanges /
/// auditPaymentChanges) and by the super admin's own screens (SaAudit).
///
/// Opened for the whole platform, or for one person ([targetId]) or one gym
/// ([gymId]).
class SaAuditLogScreen extends StatefulWidget {
  const SaAuditLogScreen({
    super.key,
    this.targetId,
    this.gymId,
    this.title = 'سجل الحركات',
  });

  final String? targetId;
  final String? gymId;
  final String title;

  @override
  State<SaAuditLogScreen> createState() => _SaAuditLogScreenState();
}

class _SaAuditLogScreenState extends State<SaAuditLogScreen> {
  String _kind = 'all';
  String _q = '';

  Query<Map<String, dynamic>> get _query {
    Query<Map<String, dynamic>> q =
        FirebaseFirestore.instance.collection('adminAuditLog');
    if ((widget.targetId ?? '').isNotEmpty) {
      q = q.where('targetId', isEqualTo: widget.targetId);
    } else if ((widget.gymId ?? '').isNotEmpty) {
      q = q.where('gymId', isEqualTo: widget.gymId);
    }
    return q.orderBy('at', descending: true);
  }

  late final Query<Map<String, dynamic>> _q0 = _query;

  bool _keep(Map<String, dynamic> d) {
    final action = '${d['action'] ?? ''}';
    final ok = switch (_kind) {
      'user' => action.startsWith('user.'),
      'gym' => action.startsWith('gym.'),
      'payment' => action.startsWith('payment.'),
      'sa' => d['actorRole'] == 'super_admin' ||
          '${d['actorRole']}'.toLowerCase() == 'superadmin',
      'staff' => const {'owner', 'admin', 'gym_admin', 'coach'}
          .contains('${d['actorRole']}'.toLowerCase()),
      'system' => d['actorUid'] == null,
      _ => true,
    };
    if (!ok) return false;
    final q = _q.trim().toLowerCase();
    if (q.isEmpty) return true;
    return '${d['targetLabel']} ${d['actorName']} ${saAuditActionLabel(action)}'
        .toLowerCase()
        .contains(q);
  }

  @override
  Widget build(BuildContext context) {
    return SaPage(
      title: widget.title,
      subtitle: 'مين عمل شو ومتى — ما بينحذف ولا بيتعدّل',
      heroChild: SaSearchField(
        hint: 'ابحث بالاسم أو نوع الحركة',
        onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
      ),
      body: SaLiveList(
        query: _q0,
        orderedByQuery: true,
        limit: 500,
        filter: _keep,
        empty: 'ما في حركات مسجّلة لسا',
        header: SaChips(
          value: _kind,
          onChanged: (v) => setState(() => _kind = v),
          options: const {
            'all': 'الكل',
            'user': 'أشخاص',
            'payment': 'مدفوعات',
            'gym': 'أندية',
            'staff': 'من الأندية',
            'sa': 'من السوبر أدمن',
            'system': 'تلقائي',
          },
        ),
        tile: (context, doc) => _tile(context, doc.data() ?? const {}),
      ),
    );
  }

  Widget _tile(BuildContext context, Map<String, dynamic> d) {
    final action = '${d['action'] ?? ''}';
    final actor = (d['actorUid'] == null)
        ? 'تلقائي/النظام'
        : ('${d['actorName'] ?? ''}'.trim().isEmpty
            ? 'غير معروف'
            : '${d['actorName']} (${saRoleLabel(d['actorRole'] as String?)})');
    final changes = (d['changes'] as List?) ?? const [];
    return SaTile(
      icon: saAuditIcon(action),
      color: saAuditColor(action),
      title: '${saAuditActionLabel(action)} · ${d['targetLabel'] ?? ''}',
      subtitle: [
        actor,
        saWhen(saDate(d['at'])),
        if (changes.isNotEmpty) '${changes.length} تغيير',
      ].join(' · '),
      onTap: () => _details(context, d),
    );
  }

  void _details(BuildContext context, Map<String, dynamic> d) {
    final changes = ((d['changes'] as List?) ?? const [])
        .whereType<Map>()
        .toList();
    final details = d['details'] is Map ? d['details'] as Map : const {};
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
          children: [
            Text(saAuditActionLabel('${d['action']}'),
                style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.ink)),
            SizedBox(height: 0.6.h),
            Text('${d['targetLabel'] ?? ''}',
                style: TextStyle(fontSize: 15.sp, color: Ax.ink)),
            Text(
              [
                d['actorUid'] == null
                    ? 'تلقائي/النظام'
                    : '${d['actorName'] ?? ''} · ${saRoleLabel(d['actorRole'] as String?)}',
                saWhen(saDate(d['at'])),
              ].join(' · '),
              style: TextStyle(fontSize: 13.5.sp, color: Ax.muted),
            ),
            SizedBox(height: 2.h),
            for (final c in changes)
              Container(
                margin: EdgeInsets.only(bottom: 1.h),
                padding: EdgeInsets.all(3.w),
                decoration: BoxDecoration(
                  color: Ax.ground,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(saFieldLabel('${c['field']}'),
                        style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w800,
                            color: Ax.ink)),
                    SizedBox(height: 0.4.h),
                    Text('قبل: ${saValueText(c['before'])}',
                        style: TextStyle(fontSize: 13.5.sp, color: Ax.danger)),
                    Text('بعد: ${saValueText(c['after'])}',
                        style:
                            TextStyle(fontSize: 13.5.sp, color: Ax.goodText)),
                  ],
                ),
              ),
            if (details.isNotEmpty)
              SaFields(
                  data: details.map((k, v) => MapEntry('$k', v))),
          ],
        ),
      ),
    );
  }
}

String saAuditActionLabel(String a) => switch (a) {
      'user.create' => 'حساب جديد',
      'user.delete' => 'حذف حساب',
      'user.role' => 'تغيير دور',
      'user.transfer' => 'نقل لنادي',
      'user.suspend' => 'إيقاف حساب',
      'user.activate' => 'تفعيل حساب',
      'user.freeze' => 'تجميد اشتراك',
      'user.unfreeze' => 'فك تجميد',
      'user.subscription' => 'تعديل اشتراك',
      'user.coach' => 'تغيير المدرب',
      'user.signout' => 'تسجيل خروج إجباري',
      'user.features' => 'تغيير ميزات',
      'user.update' => 'تعديل بيانات',
      'payment.create' => 'تسجيل دفعة',
      'payment.update' => 'تعديل دفعة',
      'payment.delete' => 'حذف دفعة',
      'gym.create' => 'نادي جديد',
      'gym.delete' => 'حذف نادي',
      'gym.archive' => 'أرشفة نادي',
      'gym.unarchive' => 'إرجاع نادي من الأرشيف',
      'gym.suspend' => 'إيقاف نادي',
      'gym.activate' => 'تفعيل نادي',
      'gym.owner' => 'تغيير مالك النادي',
      'gym.code' => 'تغيير كود النادي',
      'gym.update' => 'تعديل نادي',
      'doc.delete' => 'حذف سجل',
      'post.delete' => 'حذف منشور',
      'comment.delete' => 'حذف تعليق',
      'challenge.update' => 'تعديل تحدي',
      'challenge.delete' => 'حذف تحدي',
      'config.update' => 'إعدادات التطبيق',
      'coach.reassign' => 'نقل لاعبين مدرب',
      'shop.order' => 'طلب متجر',
      'chat.view' => 'فتح محادثة',
      _ => a,
    };

IconData saAuditIcon(String a) {
  if (a.startsWith('payment.')) return Icons.payments_rounded;
  if (a.startsWith('gym.')) return Icons.apartment_rounded;
  if (a.endsWith('.delete')) return Icons.delete_rounded;
  if (a == 'user.suspend' || a == 'user.signout') return Icons.block_rounded;
  if (a.contains('freeze')) return Icons.ac_unit_rounded;
  if (a == 'config.update') return Icons.tune_rounded;
  if (a == 'chat.view') return Icons.visibility_rounded;
  return Icons.edit_note_rounded;
}

Color saAuditColor(String a) {
  if (a.endsWith('.delete') || a.endsWith('suspend') || a == 'user.signout') {
    return Ax.danger;
  }
  if (a.startsWith('payment.')) return Ax.goodText;
  if (a.startsWith('gym.')) return Ax.orangeText;
  return Ax.blueText;
}

/// Arabic names for the fields the audit log tracks.
String saFieldLabel(String f) => switch (f) {
      'role' => 'الدور',
      'isActive' => 'الحساب فعّال',
      'gymId' => 'النادي',
      'assignedCoachUid' => 'المدرب (معرّف)',
      'assignedCoachName' => 'المدرب',
      'isFrozen' => 'مجمّد',
      'freezeDays' => 'أيام التجميد',
      'freezeReason' => 'سبب التجميد',
      'subscriptionPlan' => 'الخطة',
      'subscriptionStart' => 'بداية الاشتراك',
      'subscriptionEnd' => 'نهاية الاشتراك',
      'totalAmount' => 'المجموع',
      'amountPaid' => 'المدفوع',
      'amountRemaining' => 'المتبقّي',
      'paymentMethod' => 'طريقة الدفع',
      'proFoodScan' => 'ماسح الطعام',
      'proFormCheck' => 'فاحص الأداء',
      'proAiCoachPlan' => 'خطة المدرب الذكي',
      'adsDisabled' => 'إيقاف الإعلانات',
      'exerciseReviewer' => 'مراجع تمارين',
      'communityBanned' => 'ممنوع من المجتمع',
      'aiDisabled' => 'الذكاء الاصطناعي موقوف',
      'forceSignOutAt' => 'تسجيل خروج إجباري',
      'email' => 'الإيميل',
      'phone' => 'الرقم',
      'firstName' => 'الاسم الأول',
      'lastName' => 'اسم العائلة',
      'deleted' || 'isDeleted' => 'محذوف',
      'boundDeviceId' => 'الجهاز المربوط',
      'name' || 'gymName' => 'اسم النادي',
      'city' || 'gymCity' => 'المدينة',
      'address' => 'العنوان',
      'gymCode' => 'كود النادي',
      'ownerId' => 'المالك',
      'archived' => 'مؤرشف',
      'commissionPercent' => 'العمولة',
      'maxPlayers' => 'حد اللاعبين',
      'maxCoaches' => 'حد المدربين',
      'amount' => 'المبلغ',
      'planName' => 'الخطة',
      'startDate' => 'من',
      'endDate' => 'لحد',
      _ => f,
    };
