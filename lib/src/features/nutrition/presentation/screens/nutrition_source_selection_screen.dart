import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/providers/shared_preferences_provider.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../auth/data/auth_repository.dart';

class NutritionSourceSelectionScreen extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  const NutritionSourceSelectionScreen({super.key, required this.navigatorKey});

  @override
  ConsumerState<NutritionSourceSelectionScreen> createState() =>
      _NutritionSourceSelectionScreenState();
}

class _NutritionSourceSelectionScreenState
    extends ConsumerState<NutritionSourceSelectionScreen> {
  // Selected plan source — the "recommended" AI plan is pre-selected, matching
  // the reference design. Tapping a card only SELECTS it; the sticky
  // "Apply plan" button is what actually navigates into the flow.
  String _selected = 'ai';

  static const _routes = {
    'ai': '/ai_coach',
    'coach': '/coach_plan',
    'build': '/build_own',
  };

  void _navigate(String path) {
    ref
        .read(sharedPreferencesProvider)
        .setString('nutrition_last_flow_path', path);
    widget.navigatorKey.currentState!.pushNamed(path);
  }

  void _applyPlan() {
    final path = _routes[_selected];
    if (path != null) _navigate(path);
  }

  @override
  Widget build(BuildContext context) {
    // Real per-player data — no hardcoded coach name / calories.
    final userModel = ref.watch(currentUserModelProvider).asData?.value;
    final coachName = userModel?.assignedCoachName?.trim() ?? '';
    final coachSubtitle = coachName.isNotEmpty
        ? '${L.t('By Coach ', 'من المدرب ')}$coachName'
        : L.t('From your assigned coach', 'من مدرّبك المعتمد');

    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F7),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'nav_nutrition'.tr(context),
          style: TextStyle(
            color: const Color(0xFF0D0D0F),
            fontSize: 18.sp,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.5,
          ),
        ),
        centerTitle: true,
      ),
      // bottom: false — the sticky button below applies the system-nav inset
      // itself. Letting SafeArea apply it too counted that inset twice and
      // pushed the button noticeably higher than the nav bar.
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding:
                          EdgeInsetsDirectional.only(start: 1.w, bottom: 2.h),
                      child: Text(
                        'how_plan_meals'.tr(context),
                        style: TextStyle(
                          fontSize: 16.5.sp,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF8A8A90),
                        ),
                      ),
                    ),

                    // ── Featured / recommended: AI Coach plan ──
                    _buildFeaturedCard(context),

                    _sectionHead(
                      context,
                      L.t('Or choose another source', 'أو اختر مصدراً آخر'),
                    ),
                    // IntrinsicHeight bounds the stretch so both cards match
                    // the taller one — a bare stretch Row in this unbounded
                    // scroll column would demand infinite height.
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _buildOptionCard(
                              source: 'coach',
                              iconBg: const Color(0xFFE2F6F4),
                              // Full-colour artwork — not tinted, or it would
                              // flatten into a single-colour blob.
                              icon: const AppIcon(
                                AppIcons.coachPlan,
                                size: 30,
                                tintable: false,
                              ),
                              title: 'coach_plan'.tr(context),
                              subtitle: coachSubtitle,
                            ),
                          ),
                          SizedBox(width: 3.w),
                          Expanded(
                            child: _buildOptionCard(
                              source: 'build',
                              iconBg: const Color(0xFFEFEAFE),
                              icon: const AppIcon(
                                AppIcons.customPlan,
                                size: 30,
                                color: Color(0xFF6F4FE0),
                              ),
                              title: 'build_my_own'.tr(context),
                              subtitle: 'build_my_own_desc'.tr(context),
                            ),
                          ),
                        ],
                      ),
                    ),

                    _sectionHead(context, L.t('Tools', 'أدوات')),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _buildToolCard(
                              iconBg: const Color(0xFFFDF3E0),
                              icon: const AppIcon(
                                AppIcons.supplements,
                                size: 28,
                                tintable: false,
                              ),
                              title: 'supplements'.tr(context),
                              subtitle: 'creatine_whey'.tr(context),
                              onTap: () => _navigate('/supplements'),
                            ),
                          ),
                          SizedBox(width: 3.w),
                          Expanded(
                            child: _buildToolCard(
                              // Light chip instead of the black one: the
                              // food-search artwork is full-colour and was
                              // unreadable on a near-black background.
                              iconBg: const Color(0xFFF0F0F5),
                              icon: const AppIcon(
                                AppIcons.foodSearch,
                                size: 28,
                                tintable: false,
                              ),
                              title: 'food_search'.tr(context),
                              subtitle: 'gym_score'.tr(context),
                              onTap: () => _navigate('/food_search'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 2.h),
                  ],
                ),
              ),
            ),

            // ── Sticky "Apply plan" button ──
            Padding(
              padding: EdgeInsetsDirectional.only(
                start: 4.w,
                end: 4.w,
                top: 1.h,
                // Sits directly above the app's persistent bottom nav bar,
                // which overlays this screen. Mirrors that bar's own height
                // math (1.1.h top + icon/label + 2.2.h bottom) plus the same
                // Android system-nav inset the bar absorbs, so the button
                // clears it by a small gap on every device.
                bottom: 9.h +
                    (Theme.of(context).platform == TargetPlatform.android
                        ? MediaQuery.of(context).padding.bottom * 0.7
                        : 0),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 6.5.h,
                child: ElevatedButton(
                  onPressed: _applyPlan,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFA4D5E),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        L.t('Apply plan', 'تطبيق الخطة'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(width: 2.w),
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: Colors.white,
                        size: 18.sp,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHead(BuildContext context, String text) {
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 1.w, top: 3.h, bottom: 1.5.h),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15.sp,
          fontWeight: FontWeight.w800,
          color: const Color(0xFF8A8A90),
        ),
      ),
    );
  }

  // Highlighted AI card — accent border + blush gradient + "recommended"
  // badge. Selected → red border + a check badge in the corner.
  Widget _buildFeaturedCard(BuildContext context) {
    final selected = _selected == 'ai';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _selected = 'ai'),
      child: Container(
        padding: EdgeInsets.all(4.4.w),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: selected
                ? const [Colors.white, Color(0xFFFEF2F3)]
                : const [Colors.white, Colors.white],
          ),
          borderRadius: BorderRadius.circular(6.w),
          border: Border.all(
            color: selected ? const Color(0xFFFA4D5E) : const Color(0xFFE7E9ED),
            width: selected ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 13.w,
                  height: 13.w,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDE9EB),
                    borderRadius: BorderRadius.circular(4.w),
                  ),
                  alignment: Alignment.center,
                  child: const AppIcon(
                    AppIcons.aiPlan,
                    size: 30,
                    color: Color(0xFFFA4D5E),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          'ai_coach_plan'.tr(context),
                          style: TextStyle(
                            fontSize: 19.sp,
                            fontWeight: FontWeight.w900,
                            color: const Color(0xFF0D0D0F),
                          ),
                        ),
                      ),
                      SizedBox(height: 0.4.h),
                      Text(
                        // No fake numbers — the real targets are computed
                        // per-player once the plan is generated.
                        L.t('Personalized to your data & today\'s workout',
                            'مخصّصة لبياناتك ولتمرينك اليوم'),
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: const Color(0xFF8A8A90),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 2.w),
                selected
                    ? Container(
                        width: 7.w,
                        height: 7.w,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFA4D5E),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.check_rounded,
                            color: Colors.white, size: 15.sp),
                      )
                    : Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 2.6.w, vertical: 0.5.h),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFA4D5E),
                          borderRadius: BorderRadius.circular(2.2.w),
                        ),
                        child: Text(
                          L.t('Recommended', 'موصى به'),
                          style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
              ],
            ),
            SizedBox(height: 1.6.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: [
                _macroChip(L.t('Protein', 'بروتين'), const Color(0xFFF5CF4E)),
                _macroChip(
                    L.t('Carbs', 'كربوهيدرات'), const Color(0xFF4ECEC0)),
                _macroChip(L.t('Fat', 'دهون'), const Color(0xFF9B7BF0)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _macroChip(String label, Color dot) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
      decoration: BoxDecoration(
        color: const Color(0xFFECEEF1),
        borderRadius: BorderRadius.circular(2.5.w),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 2.2.w,
            height: 2.2.w,
            decoration: BoxDecoration(
                color: dot, borderRadius: BorderRadius.circular(0.8.w)),
          ),
          SizedBox(width: 1.5.w),
          Text(
            label,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0D0D0F),
            ),
          ),
        ],
      ),
    );
  }

  // Square option card (vertical): icon chip, title, subtitle, corner radio.
  // Selected → red border + filled red radio.
  Widget _buildOptionCard({
    required String source,
    required Color iconBg,
    required Widget icon,
    required String title,
    required String subtitle,
  }) {
    final selected = _selected == source;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _selected = source),
      child: Container(
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5.w),
          border: Border.all(
            color: selected ? const Color(0xFFFA4D5E) : const Color(0xFFE7E9ED),
            width: selected ? 1.8 : 1.5,
          ),
        ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 12.5.w,
                  height: 12.5.w,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(4.w),
                  ),
                  child: icon,
                ),
                SizedBox(height: 1.4.h),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w900,
                    color: const Color(0xFF0D0D0F),
                  ),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    height: 1.5,
                    color: const Color(0xFF8A8A90),
                  ),
                ),
              ],
            ),
            PositionedDirectional(
              top: 0,
              end: 0,
              child: Container(
                width: 5.5.w,
                height: 5.5.w,
                decoration: BoxDecoration(
                  color: selected ? const Color(0xFFFA4D5E) : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? const Color(0xFFFA4D5E)
                        : const Color(0xFFD3D7DD),
                    width: 2,
                  ),
                ),
                child: selected
                    ? Icon(Icons.check_rounded, color: Colors.white, size: 12.sp)
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Centered tool card: icon chip, title, subtitle. Tools navigate directly.
  Widget _buildToolCard({
    required Color iconBg,
    required Widget icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 2.2.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5.w),
          border: Border.all(color: const Color(0xFFE7E9ED)),
        ),
        child: Column(
          children: [
            Container(
              width: 12.w,
              height: 12.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              alignment: Alignment.center,
              child: icon,
            ),
            SizedBox(height: 1.2.h),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: const Color(0xFF0D0D0F),
              ),
            ),
            SizedBox(height: 0.3.h),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  TextStyle(fontSize: 13.5.sp, color: const Color(0xFF8A8A90)),
            ),
          ],
        ),
      ),
    );
  }
}
