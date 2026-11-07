import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import 'sa_actions.dart';
import 'sa_ui.dart';
import 'sa_user_screen.dart';

/// Pending PRO requests — written by requestProFeature() as
/// proRequests/{uid}_{feature} with status 'pending'.
final _saProRequestsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
      return FirebaseFirestore.instance
          .collection('proRequests')
          .where('status', isEqualTo: 'pending')
          .snapshots()
          .map((s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList()
            ..sort((a, b) => (saDate(b['requestedAt']) ?? DateTime(0))
                .compareTo(saDate(a['requestedAt']) ?? DateTime(0))));
    });

const _featureAr = {
  'proFoodScan': 'ماسح الطعام',
  'proFormCheck': 'فاحص الأداء',
  'proAiCoachPlan': 'خطة المدرب الذكي',
};

String _ago(DateTime? d) {
  if (d == null) return '';
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 60) return L.t('${m < 1 ? 1 : m} min ago', 'من ${m < 1 ? 1 : m} دقيقة');
  if (m < 60 * 24) return L.t('${m ~/ 60} h ago', 'من ${m ~/ 60} ساعة');
  return L.t('${m ~/ (60 * 24)} days ago', 'من ${m ~/ (60 * 24)} يوم');
}

class SaProRequestsScreen extends ConsumerWidget {
  const SaProRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(_saProRequestsProvider);
    final list = async.asData?.value ?? const <Map<String, dynamic>>[];
    final users = ref.watch(saAllUsersProvider).asData?.value ?? const [];
    final byUid = {for (final u in users) u['uid'] as String: u};
    final gyms = ref.watch(saGymsProvider).asData?.value ?? const [];
    final gymName = {
      for (final g in gyms) g['id'] as String: g['name'] as String? ?? ''
    };

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        SaHero(
          title: L.t('PRO requests', 'طلبات PRO'),
          subtitle: list.isEmpty ? L.t('No requests', 'ما في طلبات') : L.t('${list.length} requests waiting for your reply', '${list.length} طلب بستنّى ردّك'),
          trailing: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        Expanded(
          child: async.isLoading
              ? const SkeletonListPage()
              : list.isEmpty
                  ? Center(
                      child: Text(L.t('No requests ✅', 'ما في طلبات ✅'),
                          style: TextStyle(fontSize: 15.sp, color: Ax.muted)))
                  : ListView.builder(
                      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final r = list[i];
                        final uid = r['uid'] as String? ?? '';
                        final u = byUid[uid];
                        final gid = (r['gymId'] ?? u?['gymId']) as String?;
                        return _RequestCard(
                          request: r,
                          name: u != null
                              ? saUserName(u)
                              : (r['displayName'] as String? ?? uid),
                          phone: u?['phone'] as String? ?? '',
                          gym: gymName[gid] ?? '',
                        );
                      },
                    ),
        ),
      ]),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.name,
    required this.phone,
    required this.gym,
  });
  final Map<String, dynamic> request;
  final String name;
  final String phone;
  final String gym;

  Future<void> _run(BuildContext context, Future<void> Function() f, String ok) async {
    try {
      await f();
      if (context.mounted) AppSnackbar.auto(context, ok);
    } catch (e) {
      if (context.mounted) AppSnackbar.auto(context, L.t("Didn't work: $e", 'ما زبط: $e'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = request['uid'] as String? ?? '';
    final feature = request['feature'] as String? ?? '';
    final label = _featureAr[feature] ?? feature;
    return Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: Container(
        decoration: Ax.card,
        padding: EdgeInsets.all(4.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: uid.isEmpty
                  ? null
                  : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => SaUserScreen(uid: uid))),
              child: Row(children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: Ax.orangeBg,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  child: Icon(Icons.workspace_premium_rounded,
                      color: Ax.orangeText, size: 18.sp),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: TextStyle(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w900,
                              color: Ax.ink)),
                      Text(
                        [
                          if (gym.isNotEmpty) gym,
                          if (phone.isNotEmpty) '\u2066$phone\u2069',
                        ].join(' · '),
                        style: TextStyle(fontSize: 13.5.sp, color: Ax.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: Ax.faint, size: 20.sp),
              ]),
            ),
            SizedBox(height: 1.2.h),
            Row(children: [
              SaPill(L.t('Wants: $label', 'بدّه: $label'), color: Ax.orangeText),
              const Spacer(),
              Text(_ago(saDate(request['requestedAt'])),
                  style: TextStyle(fontSize: 13.sp, color: Ax.muted)),
            ]),
            SizedBox(height: 1.4.h),
            Row(children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Ax.orange,
                    padding: EdgeInsets.symmetric(vertical: 1.3.h),
                  ),
                  onPressed: uid.isEmpty || feature.isEmpty
                      ? null
                      : () => _run(context,
                          () => SaActions.setFlag(uid, feature, true),
                          L.t('$label turned on for $name ✅', 'تفعّل $label لـ $name ✅')),
                  child: Text(L.t('Turn on', 'فعّل'),
                      style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800)),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Ax.danger,
                    padding: EdgeInsets.symmetric(vertical: 1.3.h),
                  ),
                  onPressed: () => _run(
                    context,
                    () => FirebaseFirestore.instance
                        .collection('proRequests')
                        .doc(request['id'] as String)
                        .set({
                          'status': 'rejected',
                          'rejectedAt': FieldValue.serverTimestamp(),
                        }, SetOptions(merge: true)),
                    L.t('Rejected', 'انرفض'),
                  ),
                  child: Text(L.t('Reject', 'ارفض'),
                      style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
