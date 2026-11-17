import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../meal_vendors/presentation/widgets/meal_market_entry.dart';
import '../../../nutrition/data/coach_nutrition_repository.dart';
import '../../../nutrition/data/daily_meal_tracking_repository.dart';
import '../../../nutrition/domain/models/coach_nutrition_plan.dart';
import '../../../nutrition/domain/models/daily_meal_tracking.dart';
import '../widgets/nutrition_settings_sheet.dart';
import 'meal_tracking_screen.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'coach_plan_screen/round_button.dart';
part 'coach_plan_screen/meals_section.dart';
part 'coach_plan_screen/k_ink.dart';

class CoachPlanScreen extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  const CoachPlanScreen({super.key, required this.navigatorKey});

  @override
  ConsumerState<CoachPlanScreen> createState() => _CoachPlanScreenState();
}

class _CoachPlanScreenState extends ConsumerState<CoachPlanScreen> {
  @override
  Widget build(BuildContext context) {
    final authUser = ref.watch(authStateProvider).asData?.value;
    final uid = authUser?.uid;

    if (uid == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final currentUser = ref.watch(currentUserModelProvider).asData?.value;
    final coachAsync = ref.watch(assignedCoachProvider);
    final coach = coachAsync.asData?.value;

    final playerName =
        '${currentUser?.firstName ?? ''} ${currentUser?.lastName ?? ''}'.trim();
    final coachUid = currentUser?.assignedCoachUid ?? '';

    final planAsync = ref.watch(coachNutritionPlanProvider(uid));

    // One definition of "open the chat", used by the header button and by
    // the empty state — where the player most needs it.
    void openChat() {
      final chatId = '${uid}_$coachUid';
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => HumanCoachChatScreen(
            chatId: chatId,
            participantName: coach != null
                ? '${coach.firstName ?? ''} ${coach.lastName ?? ''}'.trim()
                : 'Coach',
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        elevation: 0,
        scrolledUnderElevation: 0,
        // Wider than the default 56, so the round button isn't clipped.
        leadingWidth: 16.w,
        leading: Padding(
          padding: EdgeInsetsDirectional.only(start: 4.w),
          child: _roundButton(
            // Carries matchTextDirection, so it flips in Arabic. The old
            // arrow_back_ios_new_rounded does NOT, and pointed the wrong way.
            PhosphorIconsDuotone.arrowLeft,
            () => widget.navigatorKey.currentState!.pop(),
          ),
        ),
        title: Text(
          'coach_plan_title'.tr(context),
          style: Hp.title,
        ),
        centerTitle: true,
        actions: [
          _roundButton(
            PhosphorIconsDuotone.slidersHorizontal,
            () => NutritionSettingsSheet.show(
              context,
              widget.navigatorKey.currentState!,
              playerUid: uid,
              playerName: playerName,
              assignedCoachUid: coachUid,
            ),
          ),
          SizedBox(width: 2.w),
          // ── Chat with coach ─────────────────────────────────────────
          if (coachUid.isNotEmpty)
            _roundButton(PhosphorIconsDuotone.chatCircle, openChat)
          else
            _roundButton(PhosphorIconsDuotone.chatCircle, null),
          SizedBox(width: 4.w),
        ],
      ),
      body: planAsync.when(
        loading: () => const SkeletonListPage(count: 5),
        error: (e, _) =>
            Center(child: Text('error_with_detail'.trP(context, {'e': e}))),
        data: (plan) {
          if (plan == null) {
            return _buildEmptyState(
              context,
              onChat: coachUid.isNotEmpty ? openChat : null,
            );
          }
          return _buildPlan(context, plan);
        },
      ),
    );
  }
}
