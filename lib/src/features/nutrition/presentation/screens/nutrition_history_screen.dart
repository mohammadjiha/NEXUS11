import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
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
  List<Map<String, dynamic>> _history = [];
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
        _history = (jsonDecode(historyStr) as List)
            .cast<Map<String, dynamic>>()
            .toList();
        // Sort descending by date (newest first)
        _history.sort(_newestFirst);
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
        shape: RoundedRectangleBorder(borderRadius: NxRadius.lgAll),
        title: Text(title, style: Ax.title),
        content: Text(body, style: Ax.body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'cancel'.tr(ctx),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Ax.muted,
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
                color: Ax.danger,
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
              _history.sort(_newestFirst);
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
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        titleSpacing: NxSpace.gutter,
        title: Row(
          children: [
            Pressable(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: 10.w,
                height: 10.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: Ax.cardShadow,
                ),
                child: AppGlyph(
                  // Mirrors in Arabic; arrow_back_ios_new does not.
                  PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                  size: NxIconSize.sm,
                  color: Ax.ink,
                ),
              ),
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(child: Text('history_log'.tr(context), style: Ax.title)),
            // "Clear all" is the ejector seat: available, not prominent. It
            // used to be a red icon in the corner — the only red on the
            // screen, pulling the eye to the one thing you rarely want.
            if (_history.isNotEmpty)
              Pressable(
                onTap: _clearAll,
                child: Tooltip(
                  message: 'clear_all'.tr(context),
                  child: Container(
                    width: 10.w,
                    height: 10.w,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: Ax.cardShadow,
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.broom,
                      size: NxIconSize.sm,
                      color: Ax.muted,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      body: _isLoading
          ? const SkeletonListPage()
          : _history.isEmpty
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(NxSpace.xxl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 20.w,
                      height: 20.w,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: Ax.cardShadow,
                      ),
                      child: AppGlyph(
                        PhosphorIconsDuotone.clockCounterClockwise,
                        size: NxIconSize.lg,
                        color: Ax.muted,
                      ),
                    ),
                    SizedBox(height: NxSpace.md),
                    Text(
                      'no_history_logged_yet'.tr(context),
                      textAlign: TextAlign.center,
                      style: Ax.body.copyWith(color: Ax.muted),
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: EdgeInsets.fromLTRB(
                NxSpace.gutter,
                NxSpace.xs,
                NxSpace.gutter,
                13.h,
              ),
              // +1 for the hint row: a swipe target with nothing saying it
              // can be swiped is a feature only the author knows about.
              itemCount: _history.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: EdgeInsets.only(bottom: NxSpace.sm),
                    child: Row(
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.handSwipeLeft,
                          size: NxIconSize.xs,
                          color: Ax.muted,
                        ),
                        SizedBox(width: NxSpace.xxs),
                        Text('swipe_to_delete'.tr(context), style: Ax.caption),
                      ],
                    ),
                  );
                }
                final i = index - 1;
                final record = _history[i];
                return Dismissible(
                  // Keyed by DATE, not by list position — see git history.
                  key: ValueKey(record['date']),
                  direction: DismissDirection.endToStart,
                  confirmDismiss: (_) => _confirm(
                    'delete_day_title'.tr(context),
                    'delete_day_body'.tr(context),
                  ),
                  onDismissed: (_) => _deleteAt(i),
                  background: Container(
                    margin: EdgeInsets.only(bottom: NxSpace.sm),
                    padding: EdgeInsetsDirectional.only(end: NxSpace.xl),
                    alignment: AlignmentDirectional.centerEnd,
                    decoration: BoxDecoration(
                      color: Ax.danger,
                      borderRadius: NxRadius.lgAll,
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.trash,
                      color: Colors.white,
                      size: NxIconSize.md,
                    ),
                  ),
                  child: _buildHistoryCard(record, context),
                );
              },
            ),
    );
  }

  /// Records carry their day as `yyyy-MM-dd`, so string order is date order.
  static int _newestFirst(Map<String, dynamic> a, Map<String, dynamic> b) =>
      (b['date'] as String? ?? '').compareTo(a['date'] as String? ?? '');

  Widget _buildHistoryCard(Map<String, dynamic> record, BuildContext context) {
    final date = record['date'];
    final num consumedKcal = record['consumedKcal'] as num? ?? 0;
    final num targetKcal = record['targetKcal'] as num? ?? 0;
    final num protein = record['protein'] as num? ?? 0;
    final num carbs = record['carbs'] as num? ?? 0;
    final num fat = record['fat'] as num? ?? 0;

    final progress = targetKcal == 0 ? 0.0 : consumedKcal / targetKcal;
    final onTarget = progress >= 0.7;

    Widget macro(String label, String value, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 2.w,
                height: 2.w,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              SizedBox(width: NxSpace.xxs),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Ax.caption,
                ),
              ),
            ],
          ),
          SizedBox(height: NxSpace.xxs * 0.5),
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: Ax.heading.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    return Container(
      margin: EdgeInsets.only(bottom: NxSpace.sm),
      padding: EdgeInsets.all(NxSpace.md),
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppGlyph(
                PhosphorIconsDuotone.calendarBlank,
                size: NxIconSize.xs,
                color: Ax.muted,
              ),
              SizedBox(width: NxSpace.xs),
              Expanded(
                child: Text(
                  '$date',
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.start,
                  style: Ax.heading,
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: NxSpace.xs,
                  vertical: NxSpace.xxs * 0.6,
                ),
                decoration: BoxDecoration(
                  color: onTarget ? Ax.goodBg : Ax.dangerBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  "${(progress * 100).toInt()}% ${'achieved'.tr(context)}",
                  style: NxType.caption.copyWith(
                    fontWeight: NxType.strong,
                    color: onTarget ? Ax.goodText : Ax.danger,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: NxSpace.md),
          // The day in one line: eaten against target, then a bar.
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('calories_title'.tr(context), style: Ax.caption),
              const Spacer(),
              Text(
                '\u2066$consumedKcal / $targetKcal kcal\u2069',
                style: Ax.heading.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          SizedBox(height: NxSpace.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress.clamp(0.0, 1.0).toDouble(),
              minHeight: 6,
              backgroundColor: Ax.fill,
              valueColor: const AlwaysStoppedAnimation(Ax.orange),
            ),
          ),
          SizedBox(height: NxSpace.md),
          // The app's macro colours — the same three the plan builder and
          // the dashboard chart use. This card had its own set (iOS blue,
          // orange and red), so "protein" was a different colour here.
          Row(
            children: [
              macro('protein_title'.tr(context), '${protein}g',
                  NexusPalette.protein),
              macro('carbs_title'.tr(context), '${carbs}g', NexusPalette.carbs),
              macro('fat_title'.tr(context), '${fat}g', NexusPalette.fat),
            ],
          ),
        ],
      ),
    );
  }
}
