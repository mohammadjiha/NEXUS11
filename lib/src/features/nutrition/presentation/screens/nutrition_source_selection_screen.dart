import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/providers/shared_preferences_provider.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../meal_vendors/presentation/widgets/meal_market_entry.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;

class NutritionSourceSelectionScreen extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  const NutritionSourceSelectionScreen({super.key, required this.navigatorKey});

  @override
  ConsumerState<NutritionSourceSelectionScreen> createState() =>
      _NutritionSourceSelectionScreenState();
}

class _NutritionSourceSelectionScreenState
    extends ConsumerState<NutritionSourceSelectionScreen> {
  // Palette shared with the rest of the redesign.
  static const _ink = Color(0xFF0D0D0F);
  static const _muted = Color(0xFF6E6E73);
  static const _fill = Color(0xFFF5F5F7);

  // ── Type scale ─────────────────────────────────────────────────────────────
  // Written out as one list rather than scattered through the widgets, because
  // the sizes only make sense relative to each other.
  //
  // Three tiers, and every tier keeps its subtitle at roughly 0.8x its title.
  // Before this the screen had three different title sizes (19 / 16.5 / 15.5)
  // sharing ONE subtitle size, so the gap between a title and its subtitle
  // shrank as the cards got smaller — the tool cards read as almost a single
  // block of text while the featured card read as two clear lines.
  //
  //   header   31 / 15.5   page title
  //   section  19.5        group heading
  //   large    21 / 14.5   the featured card
  //   small    17 / 13.5   the option and tool cards
  //
  // Option and tool cards are deliberately the SAME size: they sit at the same
  // width, one row apart. Making one a point larger than the other looked like
  // a mistake rather than a hierarchy.
  //
  // Every tier moved up together on the second pass, so the ratios above are
  // unchanged — enlarging the titles alone would have flattened the very
  // hierarchy this table exists to hold.
  static const _tHeader = 26.0;
  static const _sHeader = 13.5;
  static const _tSection = 19.5;
  static const _tCardLg = 21.0;
  static const _sCardLg = 14.5;
  static const _tCard = 17.0;
  static const _sCard = 13.5;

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

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The header runs under the status bar, so its icons flip to white.
      // Scoped here rather than globally, so the other tabs keep dark ones.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        // The AppBar is gone: the orange panel below IS the header, and it has
        // to paint behind the status bar the way the workout and hub tabs do.
        // An AppBar would have reserved a white strip above it.
        body: Column(
          children: [
            _buildHeader(context),
            Expanded(
              // The button used to be a third child of this Column, which gave
              // it an opaque white strip of its own and hard-cut the scroll
              // above it. Now it floats inside the same box the content
              // scrolls in, over nothing — cards pass underneath it.
              child: Stack(
                children: [
                  SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 1.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                              icon: const AppIcon(
                                AppIcons.customPlan,
                                size: 30,
                                color: kBrandOrange,
                              ),
                              title: 'build_my_own'.tr(context),
                              subtitle: 'build_my_own_desc'.tr(context),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Not one of the option cards above, and deliberately
                    // shaped unlike them: those pick which PLAN the player
                    // follows, this orders one meal today. Giving it the same
                    // card would invite tapping it expecting a plan.
                    //
                    // No horizontal padding of its own — the scroll view
                    // already insets 5.w, and passing the default would
                    // indent it past everything beside it.
                    MealMarketEntry(padding: EdgeInsets.only(top: 2.h)),

                    _sectionHead(context, L.t('Tools', 'أدوات')),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _buildToolCard(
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
                    // Clears the floating button plus the nav bar beneath it,
                    // so the last card can still be scrolled fully into view.
                    SizedBox(height: _buttonBlock(context) + 8.h),
                  ],
                ),
              ),

                  // ── Floating "Apply plan" button ──
                  PositionedDirectional(
                    start: 5.w,
                    end: 5.w,
                    bottom: _buttonBlock(context),
                    child: SizedBox(
                      height: 6.5.h,
                      child: ElevatedButton(
                        onPressed: _applyPlan,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kBrandOrange,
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
                                fontSize: 17.sp,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            SizedBox(width: 2.w),
                            Icon(
                              // Carries matchTextDirection, so it points the
                              // right way once the app flips to Arabic.
                              Icons.arrow_forward_rounded,
                              color: Colors.white,
                              size: 19.sp,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// How far the floating button sits above the bottom of the scroll area.
  ///
  /// The app's persistent nav bar overlays this screen, so the button has to
  /// clear it. Mirrors that bar's own height math (1.1.h top + icon/label +
  /// 2.2.h bottom) plus the same Android system-nav inset the bar absorbs.
  ///
  /// 10.5.h rather than the bar's bare 9.h: at 9.h the button's rounded bottom
  /// edge landed right on the bar's rounded top edge, so the two curves read
  /// as one stacked shape. The extra 1.5.h is breathing room, not padding —
  /// 3.h opened a gap wide enough to look like a mistake.
  double _buttonBlock(BuildContext context) {
    return 10.5.h +
        (Theme.of(context).platform == TargetPlatform.android
            ? MediaQuery.of(context).padding.bottom * 0.7
            : 0);
  }

  /// Orange panel behind the status bar — the same one the workout and hub
  /// tabs use, so the three middle tabs read as one app.
  ///
  /// The question that used to sit as grey all-caps text at the top of the
  /// scroll is now the header's subtitle: it belongs with the title, and
  /// moving it there buys the first card a full screen-width of room.
  Widget _buildHeader(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: kBrandOrange,
        borderRadius: BorderRadiusDirectional.only(
          bottomStart: Radius.circular(7.w),
          bottomEnd: Radius.circular(7.w),
        ),
      ),
      // Tighter than it was: top 2.h → 1.2.h, bottom 3.h → 2.h.
      //
      // The panel is a header, not a hero. At the old padding it took a fifth
      // of the screen to say one word, and the first card started below the
      // fold on a small phone.
      padding: EdgeInsetsDirectional.only(
        start: 5.w,
        end: 5.w,
        top: MediaQuery.paddingOf(context).top + 1.2.h,
        bottom: 2.h,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'nav_nutrition'.tr(context),
            style: TextStyle(
              fontSize: _tHeader.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -1,
              height: 1.1,
            ),
          ),
          SizedBox(height: 0.5.h),
          Text(
            'how_plan_meals'.tr(context),
            // Two lines: the English string is a full sentence and clipped to
            // "HOW ARE YOU PLANNING YOUR..." on a narrow phone.
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _sHeader.sp,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.85),
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHead(BuildContext context, String text) {
    return Padding(
      padding: EdgeInsetsDirectional.only(top: 3.h, bottom: 1.5.h),
      child: Text(
        text,
        // Sentence case at 18.sp, matching the hub's section titles. The old
        // small grey label read as a caption for the card above it rather
        // than a heading for the ones below.
        style: TextStyle(
          fontSize: _tSection.sp,
          fontWeight: FontWeight.w900,
          color: _ink,
          letterSpacing: -0.5,
        ),
      ),
    );
  }

  /// Selection outline.
  ///
  /// The redesign drops borders from cards, which leaves nothing to mark a
  /// choice with — so the border comes back for exactly one job: showing which
  /// source is picked. Unselected cards stay flat.
  BoxDecoration _cardBox(bool selected, double radius) {
    return BoxDecoration(
      color: selected ? Colors.white : _fill,
      borderRadius: BorderRadius.circular(radius),
      border: selected ? Border.all(color: kBrandOrange, width: 1.8) : null,
    );
  }

  /// White rounded tile behind an icon — the same one the schedule and hub
  /// cards use.
  Widget _iconTile(Widget icon, {required double size, required bool onWhite}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        // A white tile disappears on a selected (white) card, so it borrows
        // the page fill instead. Same tile, inverted ground.
        color: onWhite ? _fill : Colors.white,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      child: icon,
    );
  }

  // Featured AI card — carries the "recommended" badge, and a check once
  // selected.
  Widget _buildFeaturedCard(BuildContext context) {
    final selected = _selected == 'ai';
    return Pressable(
      onTap: () => setState(() => _selected = 'ai'),
      child: Container(
        padding: EdgeInsets.all(4.4.w),
        decoration: _cardBox(selected, 6.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // The tiles grow with the text. Leaving them at the old size
                // beside a 21sp title would have made the icons look shrunken
                // rather than left the layout alone.
                _iconTile(
                  const AppIcon(
                    AppIcons.aiPlan,
                    size: 30,
                    color: kBrandOrange,
                  ),
                  size: 14.w,
                  onWhite: selected,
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
                            fontSize: _tCardLg.sp,
                            fontWeight: FontWeight.w900,
                            color: _ink,
                            letterSpacing: -0.5,
                            height: 1.15,
                          ),
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Text(
                        // No fake numbers — the real targets are computed
                        // per-player once the plan is generated.
                        L.t('Personalized to your data & today\'s workout',
                            'مخصّصة لبياناتك ولتمرينك اليوم'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: _sCardLg.sp,
                          fontWeight: FontWeight.w600,
                          color: _muted,
                          height: 1.45,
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
                          color: kBrandOrange,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.check_rounded,
                            color: Colors.white, size: 15.sp),
                      )
                    : Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: 2.8.w, vertical: 0.5.h),
                        decoration: BoxDecoration(
                          color: kBrandOrange,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          L.t('Recommended', 'موصى به'),
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
              ],
            ),
            SizedBox(height: 1.8.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: [
                _macroChip(
                    L.t('Protein', 'بروتين'), const Color(0xFFF5CF4E), selected),
                _macroChip(L.t('Carbs', 'كربوهيدرات'),
                    const Color(0xFF4ECEC0), selected),
                _macroChip(
                    L.t('Fat', 'دهون'), const Color(0xFF9B7BF0), selected),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _macroChip(String label, Color dot, bool onWhite) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
      decoration: BoxDecoration(
        color: onWhite ? _fill : Colors.white,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 2.2.w,
            height: 2.2.w,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          SizedBox(width: 1.8.w),
          Text(
            label,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
        ],
      ),
    );
  }

  // Square option card (vertical): icon tile, title, subtitle, corner radio.
  Widget _buildOptionCard({
    required String source,
    required Widget icon,
    required String title,
    required String subtitle,
  }) {
    final selected = _selected == source;
    return Pressable(
      onTap: () => setState(() => _selected = source),
      child: Container(
        padding: EdgeInsets.all(4.w),
        decoration: _cardBox(selected, 5.w),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _iconTile(icon, size: 13.5.w, onWhite: selected),
                SizedBox(height: 1.4.h),
                Text(
                  title,
                  // Two lines. "Build My Own" and "Coach's Plan" fit on one,
                  // but their Arabic and any longer coach label do not, and a
                  // clipped title is the one thing on the card that has to be
                  // readable.
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _tCard.sp,
                    fontWeight: FontWeight.w900,
                    color: _ink,
                    letterSpacing: -0.3,
                    height: 1.2,
                  ),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _sCard.sp,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                    color: _muted,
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
                  color: selected ? kBrandOrange : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? kBrandOrange : const Color(0xFFD1D1D6),
                    width: 2,
                  ),
                ),
                child: selected
                    ? Icon(Icons.check_rounded,
                        color: Colors.white, size: 12.sp)
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Centered tool card: icon tile, title, subtitle. Tools navigate directly,
  // so they never carry a selected state.
  Widget _buildToolCard({
    required Widget icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 2.4.h),
        decoration: BoxDecoration(
          color: _fill,
          borderRadius: BorderRadius.circular(5.w),
        ),
        child: Column(
          children: [
            _iconTile(icon, size: 13.w, onWhite: false),
            SizedBox(height: 1.2.h),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _tCard.sp,
                fontWeight: FontWeight.w900,
                color: _ink,
                letterSpacing: -0.3,
                height: 1.2,
              ),
            ),
            SizedBox(height: 0.4.h),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _sCard.sp,
                fontWeight: FontWeight.w600,
                color: _muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
