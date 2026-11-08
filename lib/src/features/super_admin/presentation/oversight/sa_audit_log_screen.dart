import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../data/super_admin_repository.dart';
import '../shell/sa_ui.dart';
import 'sa_data_views.dart';

/// Every change staff made — written by the audit triggers
/// (functions/oversight.js auditUserChanges / auditGymChanges /
/// auditPaymentChanges) and by the super admin's own screens (SaAudit).
///
/// Opened for the whole platform, or for one person ([targetId]) or one gym
/// ([gymId]).
class SaAuditLogScreen extends StatefulWidget {
  const SaAuditLogScreen({
    super.key,
    this.targetId,
    this.gymId,
    this.title,
  });

  final String? targetId;
  final String? gymId;
  final String? title;

  @override
  State<SaAuditLogScreen> createState() => _SaAuditLogScreenState();
}

class _SaAuditLogScreenState extends State<SaAuditLogScreen> {
  String _kind = 'all';
  String _q = '';

  Query<Map<String, dynamic>> get _query {
    final byTarget = (widget.targetId ?? '').isNotEmpty;
    final byGym = !byTarget && (widget.gymId ?? '').isNotEmpty;
    return saRead(context, superAdminRepositoryProvider).browse(
      'adminAuditLog',
      field: byTarget ? 'targetId' : (byGym ? 'gymId' : null),
      isEqualTo: byTarget ? widget.targetId : widget.gymId,
      orderBy: 'at',
    );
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
      title: widget.title ?? L.t('Activity log', 'سجل الحركات'),
      subtitle: L.t('Who did what and when — never deleted or edited', 'مين عمل شو ومتى — ما بينحذف ولا بيتعدّل'),
      heroChild: SaSearchField(
        hint: L.t('Search by name or action type', 'ابحث بالاسم أو نوع الحركة'),
        onChanged: (v) => debounceSetState(this, () => setState(() => _q = v)),
      ),
      body: SaLiveList(
        query: _q0,
        orderedByQuery: true,
        limit: 500,
        filter: _keep,
        empty: L.t('No activity logged yet', 'ما في حركات مسجّلة لسا'),
        header: SaChips(
          value: _kind,
          onChanged: (v) => setState(() => _kind = v),
          options: {
            'all': L.t('All', 'الكل'),
            'user': L.t('People', 'أشخاص'),
            'payment': L.t('Payments', 'مدفوعات'),
            'gym': L.t('Clubs', 'أندية'),
            'staff': L.t('By clubs', 'من الأندية'),
            'sa': L.t('By super admin', 'من السوبر أدمن'),
            'system': L.t('Automatic', 'تلقائي'),
          },
        ),
        tile: (context, doc) => _tile(context, doc.data() ?? const {}),
      ),
    );
  }

  Widget _tile(BuildContext context, Map<String, dynamic> d) {
    final action = '${d['action'] ?? ''}';
    final actor = (d['actorUid'] == null)
        ? L.t('Automatic/system', 'تلقائي/النظام')
        : ('${d['actorName'] ?? ''}'.trim().isEmpty
            ? L.t('Unknown', 'غير معروف')
            : '${d['actorName']} (${saRoleLabel(d['actorRole'] as String?)})');
    final changes = (d['changes'] as List?) ?? const [];
    return SaTile(
      icon: saAuditIcon(action),
      color: saAuditColor(action),
      title: '${saAuditActionLabel(action)} · ${d['targetLabel'] ?? ''}',
      subtitle: [
        actor,
        saWhen(saDate(d['at'])),
        if (changes.isNotEmpty) L.t('${changes.length} changes', '${changes.length} تغيير'),
      ].join(' · '),
      onTap: () => _details(context, d),
    );
  }

  void _details(BuildContext context, Map<String, dynamic> d) {
    final changes = ((d['changes'] as List?) ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .toList();
    final details = d['details'] is Map ? d['details'] as Map : const <dynamic, dynamic>{};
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
                    ? L.t('Automatic/system', 'تلقائي/النظام')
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
                    Text(L.t("Before: ${saValueText(c['before'])}", 'قبل: ${saValueText(c['before'])}'),
                        style: TextStyle(fontSize: 13.5.sp, color: Ax.danger)),
                    Text(L.t("After: ${saValueText(c['after'])}", 'بعد: ${saValueText(c['after'])}'),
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
      'user.create' => L.t('New account', 'حساب جديد'),
      'user.delete' => L.t('Account deleted', 'حذف حساب'),
      'user.role' => L.t('Role changed', 'تغيير دور'),
      'user.transfer' => L.t('Moved to a club', 'نقل لنادي'),
      'user.suspend' => L.t('Account suspended', 'إيقاف حساب'),
      'user.activate' => L.t('Account activated', 'تفعيل حساب'),
      'user.freeze' => L.t('Subscription frozen', 'تجميد اشتراك'),
      'user.unfreeze' => L.t('Unfrozen', 'فك تجميد'),
      'user.subscription' => L.t('Subscription changed', 'تعديل اشتراك'),
      'user.coach' => L.t('Coach changed', 'تغيير المدرب'),
      'user.signout' => L.t('Forced sign-out', 'تسجيل خروج إجباري'),
      'user.features' => L.t('Features changed', 'تغيير ميزات'),
      'user.update' => L.t('Details changed', 'تعديل بيانات'),
      'payment.create' => L.t('Payment recorded', 'تسجيل دفعة'),
      'payment.update' => L.t('Payment changed', 'تعديل دفعة'),
      'payment.delete' => L.t('Payment deleted', 'حذف دفعة'),
      'gym.create' => L.t('New club', 'نادي جديد'),
      'gym.delete' => L.t('Club deleted', 'حذف نادي'),
      'gym.archive' => L.t('Club archived', 'أرشفة نادي'),
      'gym.unarchive' => L.t('Club restored from the archive', 'إرجاع نادي من الأرشيف'),
      'gym.suspend' => L.t('Club suspended', 'إيقاف نادي'),
      'gym.activate' => L.t('Club activated', 'تفعيل نادي'),
      'gym.owner' => L.t('Club owner changed', 'تغيير مالك النادي'),
      'gym.code' => L.t('Club code changed', 'تغيير كود النادي'),
      'gym.update' => L.t('Club changed', 'تعديل نادي'),
      'doc.delete' => L.t('Record deleted', 'حذف سجل'),
      'post.delete' => L.t('Post deleted', 'حذف منشور'),
      'comment.delete' => L.t('Comment deleted', 'حذف تعليق'),
      'challenge.update' => L.t('Challenge changed', 'تعديل تحدي'),
      'challenge.delete' => L.t('Challenge deleted', 'حذف تحدي'),
      'config.update' => L.t('App settings', 'إعدادات التطبيق'),
      'coach.reassign' => L.t("Coach's players moved", 'نقل لاعبين مدرب'),
      'shop.order' => L.t('Shop order', 'طلب متجر'),
      'chat.view' => L.t('Chat opened', 'فتح محادثة'),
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
      'role' => L.t('Role', 'الدور'),
      'isActive' => L.t('Account active', 'الحساب فعّال'),
      'gymId' => L.t('Club', 'النادي'),
      'assignedCoachUid' => L.t('Coach (ID)', 'المدرب (معرّف)'),
      'assignedCoachName' => L.t('Coach', 'المدرب'),
      'isFrozen' => L.t('Frozen', 'مجمّد'),
      'freezeDays' => L.t('Freeze days', 'أيام التجميد'),
      'freezeReason' => L.t('Freeze reason', 'سبب التجميد'),
      'subscriptionPlan' => L.t('Plan', 'الخطة'),
      'subscriptionStart' => L.t('Subscription start', 'بداية الاشتراك'),
      'subscriptionEnd' => L.t('Subscription end', 'نهاية الاشتراك'),
      'totalAmount' => L.t('Total', 'المجموع'),
      'amountPaid' => L.t('Paid', 'المدفوع'),
      'amountRemaining' => L.t('Remaining', 'المتبقّي'),
      'paymentMethod' => L.t('Payment method', 'طريقة الدفع'),
      'proFoodScan' => L.t('Food scanner', 'ماسح الطعام'),
      'proFormCheck' => L.t('Form checker', 'فاحص الأداء'),
      'proAiCoachPlan' => L.t('Smart coach plan', 'خطة المدرب الذكي'),
      'adsDisabled' => L.t('Ads off', 'إيقاف الإعلانات'),
      'exerciseReviewer' => L.t('Exercise reviewer', 'مراجع تمارين'),
      'communityBanned' => L.t('Banned from the community', 'ممنوع من المجتمع'),
      'aiDisabled' => L.t('AI turned off', 'الذكاء الاصطناعي موقوف'),
      'forceSignOutAt' => L.t('Forced sign-out', 'تسجيل خروج إجباري'),
      'email' => L.t('Email', 'الإيميل'),
      'phone' => L.t('Phone', 'الرقم'),
      'firstName' => L.t('First name', 'الاسم الأول'),
      'lastName' => L.t('Last name', 'اسم العائلة'),
      'deleted' || 'isDeleted' => L.t('Deleted', 'محذوف'),
      'boundDeviceId' => L.t('Bound device', 'الجهاز المربوط'),
      'name' || 'gymName' => L.t('Club name', 'اسم النادي'),
      'city' || 'gymCity' => L.t('City', 'المدينة'),
      'address' => L.t('Address', 'العنوان'),
      'gymCode' => L.t('Club code', 'كود النادي'),
      'ownerId' => L.t('Owner', 'المالك'),
      'archived' => L.t('Archived', 'مؤرشف'),
      'commissionPercent' => L.t('Commission', 'العمولة'),
      'maxPlayers' => L.t('Player limit', 'حد اللاعبين'),
      'maxCoaches' => L.t('Coach limit', 'حد المدربين'),
      'amount' => L.t('Amount', 'المبلغ'),
      'planName' => L.t('Plan', 'الخطة'),
      'startDate' => L.t('From', 'من'),
      'endDate' => L.t('To', 'لحد'),
      _ => f,
    };
