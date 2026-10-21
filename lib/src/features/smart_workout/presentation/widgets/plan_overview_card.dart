import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../app_tour/tour_practice.dart';
import '../../providers/intro_week_provider.dart';
import '../../providers/plan_questionnaire_provider.dart';
import 'intro_week_card.dart';
import 'plan_block_card.dart';
import 'plan_questionnaire_widgets.dart';
import 'workout_section_label.dart';

/// «خطتك» on the workout tab: where the player is in the block, the first
/// week's note, the temporary situations (sick, travelling, Ramadan) and
/// when the plan data was last updated — one card.
///
/// These were three cards and a line between other cards, each styled on
/// its own, and together they pushed today's workout off the screen. Each
/// part still decides for itself whether it shows; the card goes when none
/// does.
class PlanOverviewCard extends ConsumerWidget {
  const PlanOverviewCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final block = PlanBlockCard.shows(ref);
    final intro = ref.watch(introWeekProvider).active;
    final q = ref.watch(planQuestionnaireProvider);
    // As TrainingCheckCards had it: not while a sore area is to review
    // (that card says what to do), and only once it is complete.
    final line = q.loaded &&
        q.hasPlan &&
        q.complete &&
        q.review != QReview.pain;
    if (!block && !intro && !line) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkoutSectionLabel(L.t('Your plan', 'خطتك')),
        Container(
          margin: EdgeInsets.fromLTRB(4.4.w, 0, 4.4.w, 1.6.h),
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(5.5.w),
            border: Border.all(color: Ax.line),
            boxShadow: Ax.cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (block)
                KeyedSubtree(
                  key: tourSectionKeys[TourPractice.wBlock],
                  child: const PlanBlockCard(embedded: true),
                ),
              if (intro) ...[
                if (block) SizedBox(height: 1.6.h),
                KeyedSubtree(
                  key: tourSectionKeys[TourPractice.wIntro],
                  child: const IntroWeekCard(embedded: true),
                ),
              ],
              if (line) ...[
                if (block || intro)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 1.4.h),
                    child: const Divider(height: 1, color: Ax.line),
                  ),
                const PlanQuestionnaireUpdatedLine(embedded: true),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
