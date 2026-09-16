import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../player/providers/dashboard_providers.dart';

/// ConsumerStatefulWidget, not StatefulWidget.
///
/// Deleting a day rewrites the `nutrition_history` blob, and six providers on
/// the player dashboard read that blob and cache the result for the life of
/// the process. Without a ref to call invalidateNutritionHistory() the day
/// would vanish from this screen and keep counting toward the dashboard's
/// calories, averages and weekly totals until the app was killed.
class NutritionHistoryScreen extends ConsumerStatefulWidget {
  const NutritionHistoryScreen({super.key});

  @override
  ConsumerState<NutritionHistoryScreen> createState() =>
      _NutritionHistoryScreenState();
}

class _NutritionHistoryScreenState
    extends ConsumerState<NutritionHistoryScreen> {
  List<dynamic> _history = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final historyStr = prefs.getString('nutrition_history');
    if (historyStr != null) {
      setState(() {
        _history = jsonDecode(historyStr);
        // Sort descending by date (newest first)
        _history.sort((a, b) => b['date'].compareTo(a['date']));
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
      });
    }
  }

  /// Writes [_history] back and drops every cached read of the blob.
  ///
  /// The invalidate is not optional bookkeeping — see the class doc.
  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('nutrition_history', jsonEncode(_history));
    if (mounted) invalidateNutritionHistory(ref);
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5.w),
        ),
        title: Text(
          title,
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
        ),
        content: Text(
          body,
          style: TextStyle(fontSize: 13.5.sp, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'cancel'.tr(ctx),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF8E8E93),
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'delete'.tr(ctx),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
                color: const Color(0xFFFF3B30),
              ),
            ),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _deleteAt(int index) async {
    final removed = _history[index];
    setState(() => _history.removeAt(index));
    await _persist();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('day_deleted'.tr(context)),
        action: SnackBarAction(
          // Undo, because a swipe is easy to make by accident and the day it
          // removes cannot be reconstructed from anywhere else — the blob is
          // the only record.
          label: 'undo'.tr(context),
          onPressed: () async {
            setState(() {
              _history.insert(index.clamp(0, _history.length), removed);
              _history.sort((a, b) => b['date'].compareTo(a['date']));
            });
            await _persist();
          },
        ),
      ),
    );
  }

  Future<void> _clearAll() async {
    if (!await _confirm(
      'clear_history_title'.tr(context),
      'clear_history_body'.tr(context),
    )) {
      return;
    }
    setState(() => _history = []);
    await _persist();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('history_cleared'.tr(context))),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F7),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 16.sp,
            color: const Color(0xFF1C1C1E),
          ),
        ),
        title: Text(
          'history_log'.tr(context),
          style: TextStyle(
            color: const Color(0xFF1C1C1E),
            fontSize: 15.sp,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        centerTitle: true,
        actions: [
          if (_history.isNotEmpty)
            IconButton(
              onPressed: _clearAll,
              tooltip: 'clear_all'.tr(context),
              icon: Icon(
                Icons.delete_sweep_outlined,
                size: 19.sp,
                color: const Color(0xFFFF3B30),
              ),
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _history.isEmpty
              ? Center(
                  child: Text(
                    'no_history_logged_yet'.tr(context),
                    style: TextStyle(fontSize: 14.sp, color: const Color(0xFF8E8E93)),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.all(4.w),
                  // +1 for the hint row: a swipe target with nothing saying it
                  // can be swiped is a feature only the author knows about.
                  itemCount: _history.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Padding(
                        padding: EdgeInsets.only(bottom: 2.h),
                        child: Text(
                          'swipe_to_delete'.tr(context),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.sp,
                            color: const Color(0xFF8E8E93),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    }
                    final i = index - 1;
                    final record = _history[i];
                    return Dismissible(
                      // Keyed by DATE, not by list position. A ValueKey(index)
                      // would let Flutter reuse the wrong card's state after a
                      // delete shifts everything up, and the row that animated
                      // away would not be the row that was removed.
                      key: ValueKey(record['date']),
                      direction: DismissDirection.endToStart,
                      confirmDismiss: (_) => _confirm(
                        'delete_day_title'.tr(context),
                        'delete_day_body'.tr(context),
                      ),
                      onDismissed: (_) => _deleteAt(i),
                      background: Container(
                        margin: EdgeInsets.only(bottom: 3.h),
                        padding: EdgeInsetsDirectional.only(end: 6.w),
                        alignment: AlignmentDirectional.centerEnd,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFF3B30),
                          borderRadius: BorderRadius.circular(4.w),
                        ),
                        child: Icon(
                          Icons.delete_outline_rounded,
                          color: Colors.white,
                          size: 22.sp,
                        ),
                      ),
                      child: _buildHistoryCard(record, context),
                    );
                  },
                ),
    );
  }

  Widget _buildHistoryCard(dynamic record, BuildContext context) {
    final date = record['date'];
    final consumedKcal = record['consumedKcal'] ?? 0;
    final targetKcal = record['targetKcal'] ?? 0;
    final protein = record['protein'] ?? 0;
    final carbs = record['carbs'] ?? 0;
    final fat = record['fat'] ?? 0;

    final progress = targetKcal == 0 ? 0.0 : consumedKcal / targetKcal;
    
    return Container(
      margin: EdgeInsets.only(bottom: 3.h),
      padding: EdgeInsets.all(5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '📅 $date',
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF1C1C1E),
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
                decoration: BoxDecoration(
                  color: progress >= 0.7 ? const Color(0xFFE8F8EE) : const Color(0xFFFFEBEE),
                  borderRadius: BorderRadius.circular(2.w),
                ),
                child: Text(
                  "${(progress * 100).toInt()}% ${'achieved'.tr(context)}",
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: progress >= 0.7 ? const Color(0xFF34C759) : const Color(0xFFFF3B30),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 3.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('calories_title'.tr(context), style: TextStyle(fontSize: 14.sp, color: const Color(0xFF8E8E93))),
                  SizedBox(height: 0.5.h),
                  Text('$consumedKcal / $targetKcal', style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800, color: const Color(0xFF1C1C1E))),
                ],
              ),
              Column(
                children: [
                  Text('protein_title'.tr(context), style: TextStyle(fontSize: 14.sp, color: const Color(0xFF8E8E93))),
                  SizedBox(height: 0.5.h),
                  Text('${protein}g', style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800, color: const Color(0xFF007AFF))),
                ],
              ),
              Column(
                children: [
                  Text('carbs_title'.tr(context), style: TextStyle(fontSize: 14.sp, color: const Color(0xFF8E8E93))),
                  SizedBox(height: 0.5.h),
                  Text('${carbs}g', style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800, color: const Color(0xFFFF9500))),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('fat_title'.tr(context), style: TextStyle(fontSize: 14.sp, color: const Color(0xFF8E8E93))),
                  SizedBox(height: 0.5.h),
                  Text('${fat}g', style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w800, color: const Color(0xFFFF3B30))),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
