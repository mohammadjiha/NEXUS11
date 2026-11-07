import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../feedback/data/feedback_repository.dart';

/// Super Admin inbox for every feedback / support request submitted from any
/// gym (players, coaches, admins). Filter by category & status; mark entries
/// in-progress or resolved; delete.
class SuperAdminFeedbackScreen extends ConsumerStatefulWidget {
  const SuperAdminFeedbackScreen({super.key});

  @override
  ConsumerState<SuperAdminFeedbackScreen> createState() =>
      _SuperAdminFeedbackScreenState();
}

class _SuperAdminFeedbackScreenState
    extends ConsumerState<SuperAdminFeedbackScreen> {
  String _categoryFilter = 'all';
  String _statusFilter = 'all';

  /// false = feedback inbox, true = content reports («إبلاغ»).
  bool _reports = false;

  static Map<String, String> get _catLabels => {
    'all': L.t('All', 'الكل'),
    'bug': L.t('Bug', 'مشكلة'),
    'idea': L.t('Idea', 'اقتراح'),
    'support': L.t('Support', 'دعم فني'),
    'app_issue': L.t('App issue', 'خلل بالتطبيق'),
    'sponsor': L.t('Sponsorship', 'رعاية'),
  };

  static Map<String, String> get _statusLabels => {
    'all': L.t('All', 'الكل'),
    'new': L.t('New', 'جديد'),
    'in_progress': L.t('In progress', 'قيد المعالجة'),
    'resolved': L.t('Resolved', 'محلول'),
  };

  Color _catColor(String c) {
    switch (c) {
      case 'bug':
        return Ax.danger;
      case 'idea':
        return Ax.orange;
      case 'support':
        return Ax.blue;
      case 'app_issue':
        return Ax.warn;
      case 'sponsor':
        return Ax.good;
      default:
        return Ax.muted;
    }
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'resolved':
        return Ax.good;
      case 'in_progress':
        return Ax.warn;
      default:
        return Ax.blue;
    }
  }

  @override
  Widget build(BuildContext context) {
    final feedbackAsync = ref.watch(allFeedbackProvider);

    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.hero,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(L.t('Feedback and support', 'الملاحظات والدعم'),
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      ),
      body: Column(
        children: [
          _tabs(),
          if (_reports)
            Expanded(child: _reportsList())
          else
            Expanded(child: Column(children: [
          _filterRow(_catLabels, _categoryFilter,
              (v) => setState(() => _categoryFilter = v)),
          _filterRow(_statusLabels, _statusFilter,
              (v) => setState(() => _statusFilter = v)),
          const SizedBox(height: 8),
          Expanded(
            child: feedbackAsync.when(
              loading: () => const SkeletonListPage(),
              error: (e, _) => Center(
                child: Text(L.t('Error: $e', 'خطأ: $e'),
                    style: const TextStyle(color: Ax.inkSoft)),
              ),
              data: (items) {
                final filtered = items.where((f) {
                  if (_categoryFilter != 'all' &&
                      f.category != _categoryFilter) {
                    return false;
                  }
                  if (_statusFilter != 'all' && f.status != _statusFilter) {
                    return false;
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return Center(
                    child: Text(L.t('No feedback', 'لا توجد ملاحظات'),
                        style: const TextStyle(color: Ax.muted)),
                  );
                }

                return ListView.builder(
                  padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 4.h),
                  itemCount: filtered.length,
                  itemBuilder: (context, i) => _card(filtered[i]),
                );
              },
            ),
          ),
            ])),
        ],
      ),
    );
  }

  Widget _tabs() {
    final open = ref.watch(contentReportsProvider).asData?.value
            .where((r) => r.status == 'open')
            .length ??
        0;
    Widget tab(String label, bool on, VoidCallback tap) => Expanded(
          child: GestureDetector(
            onTap: tap,
            child: Container(
              padding: EdgeInsets.symmetric(vertical: 1.h),
              decoration: BoxDecoration(
                color: on ? Ax.ink : Ax.surface,
                borderRadius: BorderRadius.circular(2.w),
              ),
              alignment: Alignment.center,
              child: Text(
                label,
                style: TextStyle(
                  color: on ? Colors.white : Ax.inkSoft,
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 0.6.h, 4.w, 0.6.h),
      child: Row(
        children: [
          tab(L.t('Feedback', 'الملاحظات'), !_reports, () => setState(() => _reports = false)),
          SizedBox(width: 2.w),
          tab(open > 0 ? L.t('Reports ($open)', 'البلاغات ($open)') : L.t('Reports', 'البلاغات'), _reports,
              () => setState(() => _reports = true)),
        ],
      ),
    );
  }

  static Map<String, String> get _targetLabels => {
    'post': L.t('Post', 'منشور'),
    'comment': L.t('Comment', 'تعليق'),
    'message': L.t('Message', 'رسالة'),
    'user': L.t('User', 'مستخدم'),
  };

  Widget _reportsList() {
    return ref.watch(contentReportsProvider).when(
          loading: () => const SkeletonListPage(),
          error: (e, _) => Center(
            child: Text(L.t('Error: $e', 'خطأ: $e'),
                style: const TextStyle(color: Ax.inkSoft)),
          ),
          data: (items) {
            if (items.isEmpty) {
              return Center(
                child: Text(L.t('No reports', 'لا توجد بلاغات'),
                    style: const TextStyle(color: Ax.muted)),
              );
            }
            return ListView.builder(
              padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 4.h),
              itemCount: items.length,
              itemBuilder: (context, i) => _reportCard(items[i]),
            );
          },
        );
  }

  Widget _reportCard(ContentReport r) {
    final open = r.status == 'open';
    return Container(
      margin: EdgeInsets.only(bottom: 1.4.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Ax.surface,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: open
              ? Ax.danger.withValues(alpha: 0.4)
              : Ax.fill,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '🚩 ${_targetLabels[r.targetType] ?? r.targetType}',
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.danger,
                ),
              ),
              SizedBox(width: 2.w),
              Text(
                open ? L.t('Open', 'مفتوح') : L.t('Reviewed', 'تمت المراجعة'),
                style: TextStyle(
                  fontSize: 13.sp,
                  color: open ? Ax.warn : Ax.good,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (r.createdAt != null)
                Text(
                  timeago.format(r.createdAt!, locale: 'ar'),
                  style: TextStyle(fontSize: 13.sp, color: Ax.muted),
                ),
            ],
          ),
          SizedBox(height: 0.8.h),
          if (r.reportedUserName.isNotEmpty)
            Text(
              L.t('Reported: ${r.reportedUserName}', 'المُبلَّغ عنه: ${r.reportedUserName}'),
              style: TextStyle(fontSize: 13.5.sp, color: Ax.ink),
            ),
          if (r.reason.isNotEmpty)
            Text(
              L.t('Reason: ${r.reason}', 'السبب: ${r.reason}'),
              style: TextStyle(fontSize: 13.5.sp, color: Ax.inkSoft),
            ),
          if (r.snapshot.isNotEmpty) ...[
            SizedBox(height: 0.6.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(2.5.w),
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Text(
                r.snapshot,
                style: TextStyle(
                    fontSize: 13.5.sp, color: Ax.inkSoft, height: 1.4),
              ),
            ),
          ],
          SizedBox(height: 1.h),
          Row(
            children: [
              if (open)
                _actionBtn(L.t('Reviewed', 'تمت المراجعة'), Ax.good, () {
                  FirebaseFirestore.instance
                      .collection('contentReports')
                      .doc(r.id)
                      .set({'status': 'reviewed'}, SetOptions(merge: true));
                }),
              const Spacer(),
              GestureDetector(
                onTap: () => FirebaseFirestore.instance
                    .collection('contentReports')
                    .doc(r.id)
                    .delete(),
                child: Icon(Icons.delete_outline_rounded,
                    color: Ax.danger, size: 18.sp),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filterRow(
    Map<String, String> labels,
    String selected,
    ValueChanged<String> onSelect,
  ) {
    return SizedBox(
      height: 5.h,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.6.h),
        children: labels.entries.map((e) {
          final sel = e.key == selected;
          return Padding(
            padding: EdgeInsetsDirectional.only(end: 2.w),
            child: GestureDetector(
              onTap: () => onSelect(e.key),
              child: Container(
                alignment: Alignment.center,
                padding: EdgeInsets.symmetric(horizontal: 3.5.w),
                decoration: BoxDecoration(
                  color: sel ? Ax.ink : Ax.surface,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  e.value,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w700,
                    color: sel ? Colors.white : Ax.inkSoft,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _card(FeedbackEntry f) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Ax.fill,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Ax.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.4.h),
                decoration: BoxDecoration(
                  color: _catColor(f.category).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(2.w),
                ),
                child: Text(
                  _catLabels[f.category] ?? f.category,
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w800,
                    color: _catColor(f.category),
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.4.h),
                decoration: BoxDecoration(
                  color: _statusColor(f.status).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(2.w),
                ),
                child: Text(
                  _statusLabels[f.status] ?? f.status,
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w800,
                    color: _statusColor(f.status),
                  ),
                ),
              ),
              const Spacer(),
              if (f.createdAt != null)
                Text(
                  timeago.format(f.createdAt!, locale: 'ar'),
                  style: TextStyle(
                      fontSize: 13.sp, color: Ax.muted),
                ),
            ],
          ),
          SizedBox(height: 1.h),
          Text(
            f.message,
            style: TextStyle(
                fontSize: 14.5.sp, color: Ax.ink, height: 1.4),
          ),
          SizedBox(height: 1.h),
          Text(
            '${f.name} · ${f.role} · ${f.platform} · ${f.appVersion}',
            style: TextStyle(fontSize: 13.sp, color: Ax.muted),
          ),
          SizedBox(height: 1.h),
          Row(
            children: [
              if (f.status != 'in_progress')
                _actionBtn(L.t('In progress', 'قيد المعالجة'), Ax.warn,
                    () => ref
                        .read(feedbackRepositoryProvider)
                        .setStatus(f.id, 'in_progress')),
              if (f.status != 'resolved')
                _actionBtn(L.t('Resolved', 'تم الحل'), Ax.good,
                    () => ref
                        .read(feedbackRepositoryProvider)
                        .setStatus(f.id, 'resolved')),
              const Spacer(),
              GestureDetector(
                onTap: () =>
                    ref.read(feedbackRepositoryProvider).delete(f.id),
                child: Icon(Icons.delete_outline_rounded,
                    color: Ax.danger, size: 18.sp),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionBtn(String label, Color color, VoidCallback onTap) {
    return Padding(
      padding: EdgeInsetsDirectional.only(end: 2.w),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.7.h),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(2.w),
          ),
          child: Text(
            label,
            style: TextStyle(
                fontSize: 13.sp, fontWeight: FontWeight.w800, color: color),
          ),
        ),
      ),
    );
  }
}
