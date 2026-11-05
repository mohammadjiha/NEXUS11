import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../meal_vendors/presentation/widgets/meal_market_entry.dart';
import '../../../nutrition/data/coach_nutrition_repository.dart';
import '../../../nutrition/data/daily_meal_tracking_repository.dart';
import '../../../nutrition/domain/models/coach_nutrition_plan.dart';
import '../../../nutrition/domain/models/daily_meal_tracking.dart';
import '../../services/alarm_service.dart';
import '../widgets/nutrition_settings_sheet.dart';
import 'meal_tracking_screen.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/widgets/pressable.dart';

// Local aliases for the shared tokens, so the widget code below stays
// readable. Change a colour in NexusPalette, not here.
const _kInk = Hp.ink;
const _kMuted = Hp.muted;
const _kFill = Hp.fill;
const _kGreen = Hp.good;

class CoachPlanScreen extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  const CoachPlanScreen({super.key, required this.navigatorKey});

  @override
  ConsumerState<CoachPlanScreen> createState() => _CoachPlanScreenState();
}

class _CoachPlanScreenState extends ConsumerState<CoachPlanScreen> {
  bool _following = false;

  Future<void> _followPlan(BuildContext context, CoachNutritionPlan plan) async {
    setState(() => _following = true);
    try {
      final alarm = AlarmService();
      await alarm.cancelAll(); // clear old meal alarms
      int id = 200;
      for (final meal in plan.meals) {
        final t = _parseTimeOfDay(meal.time);
        if (t != null) {
          await alarm.scheduleMealAlarm(
            id: id++,
            title: '🍽️ ${meal.name}',
            body: meal.time.isNotEmpty ? 'Meal time: ${meal.time}' : 'Time to eat!',
            time: t,
          );
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('meal_reminders_set'.tr(context)),
            backgroundColor: Hp.good,
          ),
        );
      }
    } catch (e, st) {
      reportSilentError(e, st, 'nutrition.coachPlan.scheduleAlarms');
    }
    if (mounted) setState(() => _following = false);
  }

  TimeOfDay? _parseTimeOfDay(String s) {
    if (s.isEmpty) return null;
    try {
      final parts = s.split(':');
      if (parts.length < 2) return null;
      int hour = int.parse(parts[0].trim());
      final rest = parts[1].trim().split(' ');
      int minute = int.parse(rest[0]);
      final isPm = rest.length > 1 && rest[1].toUpperCase() == 'PM';
      if (isPm && hour != 12) hour += 12;
      if (!isPm && hour == 12) hour = 0;
      return TimeOfDay(hour: hour, minute: minute);
    } catch (_) {
      return null;
    }
  }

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
        MaterialPageRoute(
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

  /// Circular icon button on the page fill — the same one the metric detail
  /// screens use for their back arrow.
  Widget _roundButton(DuoIcon icon, VoidCallback? onTap) {
    final enabled = onTap != null;
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: enabled ? Hp.cardShadow : const [],
        ),
        alignment: Alignment.center,
        child: AppGlyph(
          icon,
          size: NxIconSize.sm,
          color: enabled ? _kInk : Hp.faint,
        ),
      ),
    );
  }

  /// Not a dead end: the plan is the coach's to write, so the one useful
  /// thing to offer is a way to ask them. It used to be an icon and two
  /// lines, with the chat button hidden in the header's corner.
  Widget _buildEmptyState(BuildContext context, {VoidCallback? onChat}) {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          NxSpace.xl,
          NxSpace.xl,
          NxSpace.xl,
          14.h,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24.w,
              height: 24.w,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: Hp.cardShadow,
              ),
              alignment: Alignment.center,
              child: AppGlyph(
                PhosphorIconsDuotone.forkKnife,
                size: NxIconSize.lg,
                color: Hp.orangeText,
              ),
            ),
            SizedBox(height: NxSpace.lg),
            Text(
              'no_coach_plan_yet'.tr(context),
              style: Hp.title,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: NxSpace.xs),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 72.w),
              child: Text(
                'coach_will_set_plan'.tr(context),
                style: Hp.body.copyWith(color: Hp.muted),
                textAlign: TextAlign.center,
              ),
            ),
            if (onChat != null) ...[
              SizedBox(height: NxSpace.xl),
              Pressable(
                onTap: onChat,
                child: Container(
                  height: 12.w,
                  padding: EdgeInsets.symmetric(horizontal: NxSpace.xl),
                  decoration: BoxDecoration(
                    color: Hp.orange,
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: Hp.orangeShadow,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(
                        PhosphorIconsDuotone.chatCircle,
                        size: NxIconSize.sm,
                        color: Hp.onOrange,
                      ),
                      SizedBox(width: NxSpace.xs),
                      Text(
                        L.t('Message your coach', 'راسل مدرّبك'),
                        style: Hp.heading.copyWith(color: Hp.onOrange),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlan(BuildContext context, CoachNutritionPlan plan) {
    final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
    final trackingAsync = ref.watch(todayMealTrackingProvider(uid));
    final tracking = trackingAsync.asData?.value;

    return Stack(
      children: [
        SingleChildScrollView(
          padding: EdgeInsets.only(bottom: 14.h),
          child: Column(
            children: [
              _buildCoachCard(context, plan),
              _buildTodayProgress(context, plan, tracking),
              // Directly under the calorie figure it is ranked against, so
              // the offer reads as "something that fits this number" rather
              // than an ad for food. Hides itself when no kitchen is open.
              const MealMarketEntry(),
              _buildCoachNote(context, plan),
              _buildMealsSection(context, plan, tracking),
            ],
          ),
        ),
        // Follow button
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(5.w, 4.h, 5.w, 5.h),
            decoration: BoxDecoration(
              // Fades to the page colour, which is now white. It was still
              // fading to #F5F5F7 — a grey band across the bottom of a white
              // page.
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Colors.white, Colors.white.withValues(alpha: 0.0)],
                stops: const [0.68, 1.0],
              ),
            ),
            child: ElevatedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MealTrackingScreen()),
              ),
              style: ElevatedButton.styleFrom(
                // Was dark green. Green is the "completed" colour throughout
                // the app — this button STARTS the tracking, so it belongs to
                // the brand, not to the done state.
                backgroundColor: Hp.orange,
                minimumSize: Size(double.infinity, 6.5.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
                elevation: 0,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppGlyph(
                    PhosphorIconsDuotone.checkCircle,
                    color: Hp.onOrange,
                    size: 18.sp,
                  ),
                  SizedBox(width: 2.w),
                  Text(
                    'follow_coach_plan'.tr(context),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.onOrange,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCoachCard(BuildContext context, CoachNutritionPlan plan) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'assigned_by'.tr(context),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: _kMuted,
              letterSpacing: 0.7,
            ),
          ),
          SizedBox(height: 1.5.h),
          Row(
            children: [
              // Was a 👨‍💼 emoji. Every coach got the same one, drawn by the
              // system font — so it identified nothing and matched nothing.
              Container(
                width: 14.w,
                height: 14.w,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: AppGlyph(
                  PhosphorIconsDuotone.user,
                  size: 24.sp,
                  color: Hp.orangeText,
                ),
              ),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.coachName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 19.sp,
                        fontWeight: FontWeight.w900,
                        color: _kInk,
                        letterSpacing: -0.5,
                        height: 1.2,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      plan.coachDesc,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                        color: _kMuted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 2.5.h),
          // Four figures on one white strip, inset into the card — the same
          // treatment the workout screens use for their stats row.
          Container(
            padding: EdgeInsets.symmetric(vertical: 1.6.h, horizontal: 2.w),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildMacroStat(
                  '${plan.computedCalories}',
                  'KCAL',
                  Hp.orange,
                ),
                // Blue / orange / red are the macro identity colours used by
                // the plan builder's sliders. Kept so the same nutrient reads
                // the same colour on both screens.
                _buildMacroStat(
                  '${plan.computedProtein.toStringAsFixed(0)}g',
                  'PROTEIN',
                  NexusPalette.protein,
                ),
                _buildMacroStat(
                  '${plan.computedCarbs.toStringAsFixed(0)}g',
                  'CARBS',
                  NexusPalette.carbs,
                ),
                _buildMacroStat(
                  '${plan.computedFat.toStringAsFixed(0)}g',
                  'FAT',
                  NexusPalette.fat,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMacroStat(String val, String lbl, Color color) {
    return Column(
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w900,
            color: color,
          ),
          // Tajawal ships no Latin digits; without a forced strut the fallback
          // face sits high and the four figures don't share a baseline.
          strutStyle: StrutStyle(
            fontSize: 16.sp,
            forceStrutHeight: true,
            height: 1.0,
            leading: 0,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
        SizedBox(height: 0.4.h),
        Text(
          lbl,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w700,
            color: _kMuted,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  Widget _buildTodayProgress(
      BuildContext context, CoachNutritionPlan plan, DailyMealTracking? tracking) {
    final total = plan.meals.length;
    if (total == 0) return const SizedBox.shrink();

    final done = tracking == null
        ? 0
        : tracking.meals.where((m) => m.completed).length;
    final rate = total > 0 ? done / total : 0.0;

    final allDone = done >= total;

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
      padding: EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 2.h),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                // These two strings were hardcoded English — they stayed
                // "Today's Progress" and "2 / 5 meals" with the app in Arabic.
                L.t("Today's progress", 'تقدّم اليوم'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: _kInk,
                ),
              ),
              Text(
                L.t('$done of $total meals', '$done من $total وجبات'),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w800,
                  // Green only once the day is actually finished. Painting the
                  // counter green at 0/5 called an untouched plan a success.
                  color: allDone ? _kGreen : _kMuted,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.2.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: rate,
              minHeight: 8,
              backgroundColor: Hp.line,
              valueColor: AlwaysStoppedAnimation<Color>(
                allDone ? _kGreen : Hp.orange,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCoachNote(BuildContext context, CoachNutritionPlan plan) {
    if (plan.coachNote.isEmpty) return const SizedBox.shrink();

    String timeLabel = 'coach_note_updated'.tr(context);
    try {
      timeLabel =
          'Updated ${DateFormat('MMM d').format(plan.updatedAt)}';
    } catch (_) {}

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // An orange quote mark makes it read as the coach speaking
              // rather than as one more grey block of body text.
              AppGlyph(PhosphorIconsDuotone.quotes, size: 17.sp, color: Hp.orangeText),
              SizedBox(width: 1.5.w),
              Expanded(
                child: Text(
                  timeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: _kMuted,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          Text(
            // The surrounding quote characters are gone: the icon above says
            // the same thing, and doubling it looked like a typo in Arabic,
            // where the marks sit on the wrong side of the text.
            plan.coachNote,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: _kInk,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMealsSection(BuildContext context, CoachNutritionPlan plan,
      DailyMealTracking? tracking) {
    if (plan.meals.isEmpty) return const SizedBox.shrink();

    final uid = ref.read(authStateProvider).asData?.value?.uid ?? '';
    final mealNames = plan.meals.map((m) => m.name).toList();

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.5.w, 2.5.h, 4.5.w, 1.5.h),
            child: Row(
              children: [
                Text(
                  'coachs_meal_plan'.tr(context),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    color: _kInk,
                    letterSpacing: -0.4,
                  ),
                ),
              ],
            ),
          ),
          ...plan.meals.asMap().entries.map((e) {
            final isCompleted = tracking != null &&
                e.key < tracking.meals.length &&
                tracking.meals[e.key].completed;
            return _buildMealRow(
              context,
              meal: e.value,
              mealIdx: e.key,
              playerUid: uid,
              mealNames: mealNames,
              isCompleted: isCompleted,
              isLast: e.key == plan.meals.length - 1,
            );
          }),
        ],
      ),
    );
  }

  Widget _buildMealRow(BuildContext context,
      {required CoachMeal meal,
      required int mealIdx,
      required String playerUid,
      required List<String> mealNames,
      bool isCompleted = false,
      bool isLast = false}) {
    final mealCal = meal.totalCalories;
    // LRI…PDI: a Latin run inside an Arabic line. Without the isolate the
    // bidi algorithm put the unit before the number ("kcal 480").
    final macroStr = '\u2066$mealCal kcal'
        ' · P:${meal.totalProtein.toStringAsFixed(0)}g'
        ' · C:${meal.totalCarbs.toStringAsFixed(0)}g'
        ' · F:${meal.totalFat.toStringAsFixed(0)}g\u2069';

    return Container(
      // Hairline separators, now white on the card fill instead of grey on
      // white — the same divider, the other way round.
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Colors.white, width: 1.2)),
      ),
      padding: EdgeInsets.only(bottom: isLast ? 2.h : 0),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.all(4.5.w),
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: isCompleted
                        ? _kGreen.withValues(alpha: 0.12)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  alignment: Alignment.center,
                  // meal.icon is the COACH's own emoji, typed per meal — it
                  // varies and it's theirs, so it stays. Only the app's own
                  // decorative emoji were replaced with icons.
                  child: Text(meal.icon, style: TextStyle(fontSize: 19.sp)),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        meal.time.isNotEmpty
                            ? '${meal.name} · ${meal.time}'
                            : meal.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w900,
                          color: isCompleted ? _kGreen : _kInk,
                          letterSpacing: -0.3,
                          height: 1.25,
                        ),
                      ),
                      SizedBox(height: 0.3.h),
                      Text(
                        macroStr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w600,
                          color: _kMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 2.w),
                // ── Done button ─────────────────────────────────────────────
                GestureDetector(
                  // opaque: the tick was an 8.w circle with no padding around
                  // it, well under a comfortable tap target.
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    ref
                        .read(dailyMealTrackingRepositoryProvider)
                        .toggleMeal(
                          playerUid: playerUid,
                          mealIdx: mealIdx,
                          mealNames: mealNames,
                        );
                  },
                  child: Padding(
                    padding: EdgeInsets.all(1.5.w),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 7.w,
                      height: 7.w,
                      decoration: BoxDecoration(
                        color: isCompleted ? _kGreen : Colors.transparent,
                        border: Border.all(
                          color: isCompleted
                              ? _kGreen
                              : Hp.line,
                          width: 2,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: isCompleted
                          ? AppGlyph(
                              PhosphorIconsDuotone.check,
                              color: Colors.white,
                              size: 14.sp,
                            )
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ...meal.foods.map((f) => _buildFoodItem(f)),
        ],
      ),
    );
  }

  Widget _buildFoodItem(CoachFoodItem food) {
    final macroStr =
        '${food.amount}${food.amount.isNotEmpty ? ' · ' : ''}P:${food.protein.toStringAsFixed(0)}g · C:${food.carbs.toStringAsFixed(0)}g · F:${food.fat.toStringAsFixed(0)}g';

    return Container(
      // Indented and untinted, so the foods read as belonging to the meal
      // above them rather than as more rows of the same rank.
      padding: EdgeInsetsDirectional.fromSTEB(9.w, 1.4.h, 4.5.w, 1.4.h),
      child: Row(
        children: [
          // Also the coach's own emoji, per food item.
          Text(food.emoji, style: TextStyle(fontSize: 19.sp)),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  food.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: _kInk,
                  ),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  macroStr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w600,
                    color: _kMuted,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 2.w),
          Text(
            '\u2066${food.calories} kcal\u2069',
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w900,
              color: Hp.orangeText,
            ),
            strutStyle: StrutStyle(
              fontSize: 12.5.sp,
              forceStrutHeight: true,
              height: 1.0,
              leading: 0,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          ),
        ],
      ),
    );
  }
}
