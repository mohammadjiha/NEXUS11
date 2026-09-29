import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:timeago/timeago.dart' as timeago;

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

  static const _catLabels = {
    'all': 'الكل',
    'bug': 'مشكلة',
    'idea': 'اقتراح',
    'support': 'دعم فني',
    'app_issue': 'خلل بالتطبيق',
    'sponsor': 'رعاية',
  };

  static const _statusLabels = {
    'all': 'الكل',
    'new': 'جديد',
    'in_progress': 'قيد المعالجة',
    'resolved': 'محلول',
  };

  Color _catColor(String c) {
    switch (c) {
      case 'bug':
        return const Color(0xFFFF3B30);
      case 'idea':
        return const Color(0xFFFFB300);
      case 'support':
        return const Color(0xFF007AFF);
      case 'app_issue':
        return const Color(0xFFFF9500);
      case 'sponsor':
        return const Color(0xFF34C759);
      default:
        return const Color(0xFF8E8E93);
    }
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'resolved':
        return const Color(0xFF34C759);
      case 'in_progress':
        return const Color(0xFFFF9500);
      default:
        return const Color(0xFF5BA8FF);
    }
  }

  @override
  Widget build(BuildContext context) {
    final feedbackAsync = ref.watch(allFeedbackProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF0E0E10),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0E0E10),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: const Text('الملاحظات والدعم',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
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
              loading: () => const SkeletonListPage(count: 6),
              error: (e, _) => Center(
                child: Text('خطأ: $e',
                    style: const TextStyle(color: Colors.white70)),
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
                  return const Center(
                    child: Text('لا توجد ملاحظات',
                        style: TextStyle(color: Colors.white54)),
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
                color: on ? const Color(0xFFAF52DE) : Colors.white10,
                borderRadius: BorderRadius.circular(2.w),
              ),
              alignment: Alignment.center,
              child: Text(
                label,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12.sp,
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
          tab('الملاحظات', !_reports, () => setState(() => _reports = false)),
          SizedBox(width: 2.w),
          tab(open > 0 ? 'البلاغات ($open)' : 'البلاغات', _reports,
              () => setState(() => _reports = true)),
        ],
      ),
    );
  }

  static const _targetLabels = {
    'post': 'منشور',
    'comment': 'تعليق',
    'message': 'رسالة',
    'user': 'مستخدم',
  };

  Widget _reportsList() {
    return ref.watch(contentReportsProvider).when(
          loading: () => const SkeletonListPage(count: 6),
          error: (e, _) => Center(
            child: Text('خطأ: $e',
                style: const TextStyle(color: Colors.white70)),
          ),
          data: (items) {
            if (items.isEmpty) {
              return const Center(
                child: Text('لا توجد بلاغات',
                    style: TextStyle(color: Colors.white54)),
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
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: open
              ? const Color(0xFFFF3B30).withValues(alpha: 0.4)
              : Colors.white10,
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
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFFFF3B30),
                ),
              ),
              SizedBox(width: 2.w),
              Text(
                open ? 'مفتوح' : 'تمت المراجعة',
                style: TextStyle(
                  fontSize: 10.sp,
                  color: open ? const Color(0xFFFF9500) : const Color(0xFF34C759),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (r.createdAt != null)
                Text(
                  timeago.format(r.createdAt!, locale: 'ar'),
                  style: TextStyle(fontSize: 9.sp, color: Colors.white38),
                ),
            ],
          ),
          SizedBox(height: 0.8.h),
          if (r.reportedUserName.isNotEmpty)
            Text(
              'المُبلَّغ عنه: ${r.reportedUserName}',
              style: TextStyle(fontSize: 12.sp, color: Colors.white),
            ),
          if (r.reason.isNotEmpty)
            Text(
              'السبب: ${r.reason}',
              style: TextStyle(fontSize: 12.sp, color: Colors.white70),
            ),
          if (r.snapshot.isNotEmpty) ...[
            SizedBox(height: 0.6.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(2.5.w),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Text(
                r.snapshot,
                style: TextStyle(
                    fontSize: 12.sp, color: Colors.white70, height: 1.4),
              ),
            ),
          ],
          SizedBox(height: 1.h),
          Row(
            children: [
              if (open)
                _actionBtn('تمت المراجعة', const Color(0xFF34C759), () {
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
                    color: const Color(0xFFFF3B30), size: 18.sp),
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
                  color: sel
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  e.value,
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w700,
                    color: sel ? const Color(0xFF0E0E10) : Colors.white70,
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
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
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
                    fontSize: 10.sp,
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
                    fontSize: 10.sp,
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
                      fontSize: 9.sp, color: Colors.white38),
                ),
            ],
          ),
          SizedBox(height: 1.h),
          Text(
            f.message,
            style: TextStyle(
                fontSize: 13.sp, color: Colors.white, height: 1.4),
          ),
          SizedBox(height: 1.h),
          Text(
            '${f.name} · ${f.role} · ${f.platform} · ${f.appVersion}',
            style: TextStyle(fontSize: 10.sp, color: Colors.white54),
          ),
          SizedBox(height: 1.h),
          Row(
            children: [
              if (f.status != 'in_progress')
                _actionBtn('قيد المعالجة', const Color(0xFFFF9500),
                    () => ref
                        .read(feedbackRepositoryProvider)
                        .setStatus(f.id, 'in_progress')),
              if (f.status != 'resolved')
                _actionBtn('تم الحل', const Color(0xFF34C759),
                    () => ref
                        .read(feedbackRepositoryProvider)
                        .setStatus(f.id, 'resolved')),
              const Spacer(),
              GestureDetector(
                onTap: () =>
                    ref.read(feedbackRepositoryProvider).delete(f.id),
                child: Icon(Icons.delete_outline_rounded,
                    color: const Color(0xFFFF3B30), size: 18.sp),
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
                fontSize: 10.5.sp, fontWeight: FontWeight.w800, color: color),
          ),
        ),
      ),
    );
  }
}
