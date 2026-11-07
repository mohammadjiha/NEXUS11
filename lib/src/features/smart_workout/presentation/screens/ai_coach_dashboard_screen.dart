import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../features/auth/data/auth_repository.dart';
import '../../models/routine_model.dart';
import '../../providers/routines_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../widgets/routine_edit_bottom_sheet.dart';

part 'ai_coach_dashboard_screen/get_category_for_day.dart';
part 'ai_coach_dashboard_screen/muscle_chip.dart';

class AiCoachDashboardScreen extends ConsumerStatefulWidget {
  const AiCoachDashboardScreen({super.key});

  @override
  ConsumerState<AiCoachDashboardScreen> createState() =>
      _AiCoachDashboardScreenState();
}

class _AiCoachDashboardScreenState
    extends ConsumerState<AiCoachDashboardScreen> {
  @override
  Widget build(BuildContext context) {
    final routinesAsync = ref.watch(msRoutinesProvider);
    final firstName = ref.watch(currentUserFirstNameProvider);
    final initials = ref.watch(currentUserInitialsProvider);
    final todayWeekday = DateTime.now().weekday;
    final todayCategory = _getCategoryForDay(todayWeekday);
    final tomorrowCategory = _getCategoryForDay((todayWeekday % 7) + 1);

    final history = ref.watch(workoutHistoryProvider);
    CompletedSession? completedSessionToday;
    if (history.isNotEmpty) {
      final last = history.first;
      if (last.timestampIso != null) {
        try {
          final t = last.timestamp!.toLocal();
          if (DateTime.now().difference(t).inHours < 16 &&
              t.day == DateTime.now().day) {
            completedSessionToday = last;
          }
        } catch (_) {}
      }
      if (completedSessionToday == null) {
        final str1 = DateFormat('MMM d').format(DateTime.now());
        if (last.date == str1) {
          completedSessionToday = last;
        }
      }
    }

    return Scaffold(
      backgroundColor: Hp.fill,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: 12.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildGreeting(context, firstName: firstName, initials: initials),
              if (todayCategory == 'Rest')
                _buildTodayRestCard(context)
              else
                routinesAsync.when(
                  data: (routines) {
                    if (routines.isEmpty) return const SizedBox();
                    if (completedSessionToday != null) {
                      return _buildTodayCompletedCard(
                        context,
                        completedSessionToday,
                      );
                    }
                    final routine = routines.firstWhere(
                      (r) => r.category == todayCategory,
                      orElse: () => routines.first,
                    );
                    final recoveryScore = ref.watch(
                      recoveryScoreProvider(routine.category),
                    );
                    return _buildTodayHeroCard(
                      context,
                      ref,
                      routine,
                      recoveryScore,
                    );
                  },
                  loading: () => const SkeletonListPage(count: 5),
                  error: (err, stack) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppGlyph(PhosphorIconsDuotone.warningCircle, size: 10.w, color: Hp.danger),
                        SizedBox(height: 1.h),
                        Text(
                          '${'error'.tr(context)}: $err',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13.sp, color: Hp.muted),
                        ),
                        SizedBox(height: 2.h),
                        ElevatedButton.icon(
                          onPressed: () => ref.refresh(msRoutinesProvider),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Hp.ink,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const AppGlyph(PhosphorIconsDuotone.arrowClockwise, size: 18),
                          label: Text('retry'.tr(context), style: TextStyle(fontSize: 13.sp)),
                        ),
                      ],
                    ),
                  ),
                ),
              if (tomorrowCategory == 'Rest') _buildRestCard(context),
              _buildWeekView(context),
              _buildRecentSessions(context, history),
            ],
          ),
        ),
      ),
    );
  }
}
