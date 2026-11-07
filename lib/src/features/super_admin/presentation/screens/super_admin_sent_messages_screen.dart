import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../data/super_admin_service.dart';

class SuperAdminSentMessagesScreen extends ConsumerStatefulWidget {
  const SuperAdminSentMessagesScreen({super.key});

  @override
  ConsumerState<SuperAdminSentMessagesScreen> createState() =>
      _SuperAdminSentMessagesScreenState();
}

class _SuperAdminSentMessagesScreenState
    extends ConsumerState<SuperAdminSentMessagesScreen> {
  String _typeFilter = 'all';
  String _gymFilter = 'all';
  String _search = '';

  static const _types = ['all', 'info', 'warning', 'alert', 'update'];

  @override
  Widget build(BuildContext context) {
    final sentAsync = ref.watch(superAdminSentMessagesProvider);

    return Scaffold(
      backgroundColor: Ax.ground,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopbar(context),
            _buildFilters(sentAsync),
            Expanded(child: _buildTable(sentAsync)),
          ],
        ),
      ),
    );
  }

  // ── Topbar ────────────────────────────────────────────────────────────────

  Widget _buildTopbar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.h),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              width: 9.w,
              height: 9.w,
              decoration: const BoxDecoration(
                color: Ax.fill,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.arrow_back_ios_new_rounded,
                  color: Ax.ink, size: 12.sp),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.t('Sent messages', 'الرسائل المرسلة'),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  L.t('Every message the Super Admin sent to clubs', 'كل الرسائل التي أرسلها Super Admin للأندية'),
                  style: TextStyle(
                      fontSize: 13.sp, color: Ax.muted),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => ref.invalidate(superAdminSentMessagesProvider),
            child: Container(
              padding:
                  EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: Ax.danger.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Row(
                children: [
                  Icon(Icons.refresh_rounded,
                      color: Ax.danger, size: 12.sp),
                  SizedBox(width: 1.w),
                  Text(
                    L.t('Refresh', 'تحديث'),
                    style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w700,
                        color: Ax.danger),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Filters ───────────────────────────────────────────────────────────────

  Widget _buildFilters(AsyncValue<List<Map<String, dynamic>>> sentAsync) {
    // Collect unique gyms from loaded data
    final gyms = <String>{'all'};
    if (sentAsync is AsyncData<List<Map<String, dynamic>>>) {
      for (final m in sentAsync.value) {
        final g = m['gymName'] as String? ?? '';
        if (g.isNotEmpty) gyms.add(g);
      }
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.h),
      child: Row(
        children: [
          // Type filter
          _buildDropdown(
            value: _typeFilter,
            items: _types,
            label: (v) => v == 'all' ? L.t('All types', 'كل الأنواع') : v,
            onChanged: (v) => setState(() => _typeFilter = v ?? 'all'),
          ),
          SizedBox(width: 2.w),
          // Gym filter
          _buildDropdown(
            value: _gymFilter,
            items: gyms.toList(),
            label: (v) => v == 'all' ? L.t('All clubs', 'كل الأندية') : v,
            onChanged: (v) => setState(() => _gymFilter = v ?? 'all'),
          ),
          SizedBox(width: 2.w),
          // Search
          Expanded(
            child: Container(
              height: 5.h,
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(2.w),
                border:
                    Border.all(color: Ax.line),
              ),
              child: TextField(
                style:
                    TextStyle(color: Ax.ink, fontSize: 13.sp),
                onChanged: (v) => debounceSetState(this, () => setState(() => _search = v.trim())),
                decoration: InputDecoration(
                  hintText: L.t('Search by title...', 'ابحث بالعنوان...'),
                  hintStyle: TextStyle(
                      color: Ax.muted,
                      fontSize: 13.sp),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(
                      horizontal: 3.w),
                  prefixIcon: Icon(Icons.search_rounded,
                      color: Ax.muted, size: 12.sp),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDropdown({
    required String value,
    required List<String> items,
    required String Function(String) label,
    required void Function(String?) onChanged,
  }) {
    return Container(
      height: 5.h,
      padding: EdgeInsets.symmetric(horizontal: 2.w),
      decoration: BoxDecoration(
        color: Ax.fill,
        borderRadius: BorderRadius.circular(2.w),
        border: Border.all(color: Ax.line),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: items.contains(value) ? value : items.first,
          dropdownColor: Ax.surface,
          style: TextStyle(
              color: Ax.ink,
              fontSize: 13.sp,
              fontWeight: FontWeight.w600),
          icon: Icon(Icons.keyboard_arrow_down_rounded,
              color: Ax.muted, size: 12.sp),
          items: items
              .map((e) => DropdownMenuItem(
                    value: e,
                    child: Text(label(e)),
                  ))
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }

  // ── Table ─────────────────────────────────────────────────────────────────

  List<Map<String, dynamic>> _applyFilters(
      List<Map<String, dynamic>> all) {
    return all.where((m) {
      if (_typeFilter != 'all' && m['type'] != _typeFilter) return false;
      if (_gymFilter != 'all' && m['gymName'] != _gymFilter) return false;
      if (_search.isNotEmpty) {
        final title = (m['title'] as String? ?? '').toLowerCase();
        if (!title.contains(_search.toLowerCase())) return false;
      }
      return true;
    }).toList();
  }

  Widget _buildTable(AsyncValue<List<Map<String, dynamic>>> sentAsync) {
    return sentAsync.when(
      loading: () => const SkeletonListPage(),
      error: (e, _) => Center(
        child: Text(
          L.t('Error: $e', 'خطأ: $e'),
          style: TextStyle(color: Ax.danger, fontSize: 13.5.sp),
        ),
      ),
      data: (all) {
        final rows = _applyFilters(all);

        return Column(
          children: [
            // Header row
            Container(
              color: Ax.fill,
              padding: EdgeInsets.symmetric(
                  horizontal: 4.w, vertical: 1.h),
              child: Row(
                children: [
                  _headerCell(L.t('Title', 'العنوان'), flex: 3),
                  _headerCell(L.t('Club', 'النادي'), flex: 2),
                  _headerCell(L.t('Type', 'النوع')),
                  _headerCell(L.t('Text', 'النص'), flex: 3),
                  _headerCell(L.t('Read?', 'قُرئت؟')),
                  _headerCell(L.t('Date', 'التاريخ'), flex: 2),
                ],
              ),
            ),
            // Data rows
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Text(
                        L.t('No messages', 'لا توجد رسائل'),
                        style: TextStyle(
                            color: Ax.muted, fontSize: 13.5.sp),
                      ),
                    )
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) => _buildRow(rows[i], i),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _headerCell(String text, {int flex = 1}) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13.sp,
          fontWeight: FontWeight.w700,
          color: Ax.muted,
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  Widget _buildRow(Map<String, dynamic> m, int index) {
    final ts = m['sentAt'] as Timestamp?;
    final dateStr = ts != null
        ? DateFormat('MMM d\nHH:mm').format(ts.toDate())
        : '—';
    final isRead = m['read'] as bool? ?? false;
    final type = m['type'] as String? ?? '';
    final typeColor = _typeColor(type);

    return Container(
      decoration: BoxDecoration(
        color: index.isEven
            ? Colors.transparent
            : Ax.fill,
        border: const Border(
            bottom: BorderSide(color: Ax.line)),
      ),
      padding:
          EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
      child: Row(
        children: [
          // Title
          Expanded(
            flex: 3,
            child: Text(
              m['title'] as String? ?? '—',
              style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                  color: Ax.ink),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Gym
          Expanded(
            flex: 2,
            child: Text(
              m['gymName'] as String? ?? '—',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13.sp, color: Ax.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Type
          Expanded(
            child: Center(
              child: Container(
                padding: EdgeInsets.symmetric(
                    horizontal: 1.5.w, vertical: 0.3.h),
                decoration: BoxDecoration(
                  color: typeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(1.w),
                ),
                child: Text(
                  type,
                  style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: typeColor),
                ),
              ),
            ),
          ),
          // Body
          Expanded(
            flex: 3,
            child: Text(
              m['body'] as String? ?? '—',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13.sp,
                  color: Ax.muted),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Read
          Expanded(
            child: Center(
              child: Icon(
                isRead
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: isRead
                    ? Ax.good
                    : Ax.faint,
                size: 14.sp,
              ),
            ),
          ),
          // Date
          Expanded(
            flex: 2,
            child: Text(
              dateStr,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13.sp,
                  color: Ax.muted),
            ),
          ),
        ],
      ),
    );
  }

  Color _typeColor(String type) {
    switch (type) {
      case 'warning':
        return Ax.warn;
      case 'alert':
        return Ax.danger;
      case 'update':
        return Ax.blue;
      case 'info':
      default:
        return Ax.good;
    }
  }
}
