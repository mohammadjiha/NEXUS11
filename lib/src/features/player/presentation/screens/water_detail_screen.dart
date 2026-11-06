import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../nutrition/data/water_repository.dart';
import '../widgets/metric_detail_scaffold.dart';

/// Water logging: today's total against the plan's target.
///
/// The only screen in this group that WRITES. Everything else in the redesign
/// reads data other features already produce; there was no drinking-water
/// figure anywhere in the app, so this screen is also the thing that creates it.
class WaterDetailScreen extends ConsumerWidget {
  const WaterDetailScreen({super.key});

  static const _blue = Color(0xFF2563EB);

  /// Glass sizes offered by the quick-add row.
  static const _increments = [200, 250, 500];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(waterTodayProvider).asData?.value ?? 0;
    final goal = ref.watch(waterGoalProvider);
    final repo = ref.watch(waterRepositoryProvider);

    final remaining = (goal - current).clamp(0, goal);
    final mlUnit = L.t('ml', 'مل');

    final messenger = ScaffoldMessenger.of(context);

    Future<void> add(int ml) async {
      if (repo == null) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(L.t('Not signed in.', 'لست مسجّل الدخول.')),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final error = await repo.add(ml);
      if (error != null) {
        // Firestore rejected it. Say so with the code — a counter that silently
        // refuses to move is the worst possible version of this failure.
        //
        // permission-denied has several causes with identical symptoms, so
        // show the rule's own inputs rather than a guess dressed as a cause.
        if (error == 'permission-denied' && context.mounted) {
          final report = await repo.diagnose();
          if (!context.mounted) return;
          await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(
                L.t('Save blocked', 'الحفظ محجوب'),
                style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900),
              ),
              content: SingleChildScrollView(
                child: Directionality(
                  // The report is field names and ids — Latin, and unreadable
                  // when mirrored.
                  textDirection: TextDirection.ltr,
                  child: SelectableText(
                    report,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(L.t('Close', 'إغلاق')),
                ),
              ],
            ),
          );
          return;
        }

        messenger.showSnackBar(
          SnackBar(
            content: Text(
              L.t("Couldn't save ($error).", 'تعذّر الحفظ ($error).'),
            ),
            backgroundColor: Hp.danger,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 5),
          ),
        );
        return;
      }

      // An undo past zero would leave a negative total, which is meaningless.
      if (ml < 0) await repo.clampToZero();
    }

    return MetricDetailScaffold(
      title: L.t('Hydration', 'الماء'),
      icon: PhosphorIconsDuotone.drop,
      iconColor: _blue,
      value: '$current',
      unit: mlUnit,
      caption: remaining > 0
          ? L.t(
              'You need $remaining$mlUnit more today.',
              'تحتاج $remaining $mlUnit أخرى اليوم.',
            )
          : L.t("Today's goal reached.", 'بلغتَ هدف اليوم.'),
      children: [
        // ── Glass ────────────────────────────────────────────────────────────
        Container(
          height: 34.h,
          width: double.infinity,
          decoration: BoxDecoration(
            color: kMdFill,
            borderRadius: BorderRadius.circular(6.w),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              // Fill rises from the bottom in proportion to the goal.
              Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  widthFactor: 1,
                  heightFactor: goal <= 0
                      ? 0
                      : (current / goal).clamp(0.0, 1.0).toDouble(),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          _blue.withValues(alpha: 0.85),
                          _blue,
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Goal, top-start.
              PositionedDirectional(
                top: 3.w,
                start: 4.w,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      L.t('Goal', 'الهدف'),
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w700,
                        color: kMdMuted,
                      ),
                    ),
                    Text(
                      '$goal$mlUnit',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: kMdInk,
                      ),
                    ),
                  ],
                ),
              ),

              // Current, bottom-end — white so it reads against the fill.
              PositionedDirectional(
                bottom: 3.w,
                end: 4.w,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      L.t('Current', 'الحالي'),
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w700,
                        color: current > 0
                            ? Colors.white.withValues(alpha: 0.75)
                            : kMdMuted,
                      ),
                    ),
                    Text(
                      '$current$mlUnit',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: current > 0 ? Colors.white : kMdInk,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 3.h),

        // ── Quick add ────────────────────────────────────────────────────────
        Row(
          children: [
            for (var i = 0; i < _increments.length; i++) ...[
              if (i > 0) SizedBox(width: 2.5.w),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => add(_increments[i]),
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.8.h),
                    decoration: BoxDecoration(
                      color: _blue,
                      borderRadius: BorderRadius.circular(4.w),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '+${_increments[i]}$mlUnit',
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        SizedBox(height: 1.6.h),

        // ── Undo ─────────────────────────────────────────────────────────────
        // A mis-tap on a +500 is otherwise unfixable: the total is a single
        // counter, with no per-entry log to delete from.
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: current <= 0 ? null : () => add(-_increments.last),
            style: TextButton.styleFrom(
              padding: EdgeInsets.symmetric(vertical: 1.4.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4.w),
              ),
            ),
            child: Text(
              L.t('Undo 500ml', 'تراجع عن ٥٠٠ مل'),
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
                color: current <= 0 ? kMdMuted : kMdInk,
              ),
            ),
          ),
        ),

        SizedBox(height: 2.h),
        Text(
          L.t(
            'Your target comes from your active nutrition plan, and resets '
                'every day at midnight.',
            'هدفك مأخوذ من خطتك الغذائية النشطة، ويُصفَّر كل يوم عند منتصف الليل.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11.sp,
            fontWeight: FontWeight.w500,
            color: kMdMuted,
            height: 1.6,
          ),
        ),
      ],
    );
  }
}
