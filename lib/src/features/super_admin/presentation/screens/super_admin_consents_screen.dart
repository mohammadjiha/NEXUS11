import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../data/super_admin_repository.dart';
import '../shell/sa_ui.dart';

/// Super-admin view of the legal-consent log: everyone who accepted the Terms
/// & Privacy policy, with when and which version. Reads users where
/// `termsAccepted == true` (single-field query — no composite index needed;
/// sorted in memory by acceptance time, newest first).
class SuperAdminConsentsScreen extends StatelessWidget {
  const SuperAdminConsentsScreen({super.key});

  static const _bg = Ax.ground;
  static const _card = Colors.white;
  static const _ink = Ax.ink;
  static const _ink2 = Ax.muted;
  static const _line = Ax.line;
  static const _green = Ax.good;

  @override
  Widget build(BuildContext context) {
    final query = saRead(context, superAdminRepositoryProvider)
        .browse('users', field: 'termsAccepted', isEqualTo: true);

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: AppBackButton(onPressed: () => Navigator.pop(context)),
        title: Text(
          L.t('Consent Log', 'سجل الموافقات'),
          style: TextStyle(
              color: _ink, fontSize: 18.sp, fontWeight: FontWeight.w700),
        ),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: query.snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(6.w),
                child: Text('${L.t('Error', 'خطأ')}: ${snap.error}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: _ink2)),
              ),
            );
          }
          if (!snap.hasData) {
            return const SkeletonListPage();
          }

          final docs = snap.data!.docs.toList()
            ..sort((a, b) {
              final ta = a.data()['termsAcceptedAt'];
              final tb = b.data()['termsAcceptedAt'];
              final da = ta is Timestamp ? ta.toDate() : DateTime(2000);
              final db = tb is Timestamp ? tb.toDate() : DateTime(2000);
              return db.compareTo(da); // newest first
            });

          if (docs.isEmpty) {
            return Center(
              child: Text(
                L.t('No consents recorded yet', 'لا موافقات مسجّلة بعد'),
                style: TextStyle(color: _ink2, fontSize: 14.5.sp),
              ),
            );
          }

          return Column(
            children: [
              Container(
                width: double.infinity,
                margin: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 1.h),
                padding: EdgeInsets.all(4.w),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [
                    _green.withValues(alpha: 0.16),
                    _green.withValues(alpha: 0.05),
                  ]),
                  borderRadius: BorderRadius.circular(4.w),
                  border: Border.all(color: _green.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.verified_user_rounded, color: _green, size: 22.sp),
                    SizedBox(width: 3.w),
                    Text(
                      L.t('${docs.length} users agreed',
                          'وافق ${docs.length} مستخدم'),
                      style: TextStyle(
                          color: _ink,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 4.h),
                  itemCount: docs.length,
                  itemBuilder: (_, i) => _tile(docs[i].data()),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(Map<String, dynamic> u) {
    final name =
        '${u['firstName'] ?? ''} ${u['lastName'] ?? ''}'.trim();
    final email = (u['email'] as String?) ?? '';
    final role = (u['role'] as String?) ?? '';
    final version = (u['termsVersion'] as String?) ?? '—';
    final ts = u['termsAcceptedAt'];
    final when = ts is Timestamp
        ? DateFormat('yyyy-MM-dd · HH:mm').format(ts.toDate().toLocal())
        : '—';

    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.6.h),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle_rounded, color: _green, size: 20.sp),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name.isNotEmpty ? name : email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: _ink,
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w700)),
                SizedBox(height: 0.3.h),
                Text(
                  '${role.isNotEmpty ? '$role · ' : ''}$when · v$version',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _ink2, fontSize: 13.5.sp),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
