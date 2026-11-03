import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/app_glyph.dart';
import '../../../app_tour/tour_practice.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/providers/shared_preferences_provider.dart';
import '../../../../core/services/gemini_proxy_service.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../meal_vendors/presentation/widgets/meal_market_entry.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';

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

  @override
  void initState() {
    super.initState();
    // Wakes NEXUS's own model while the player is still here: a plan from the AI is the likely next tap,
    // and a cold start would otherwise eat the time it has to answer
    // before the server hands the plan to Gemini.
    GeminiProxy.warmUp();
  }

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

  /// The AI coach plan is PRO: unlocked per player or for a whole gym by the
  /// super admin (see proFeatureProvider).
  bool get _aiOpen => ref.read(proFeatureProvider(ProFeature.aiCoachPlan));

  /// What is actually selected. 'ai' is the default, but a player without
  /// the plan can't be left on it — they would tap "continue" into a lock.
  String _effectiveSelection(bool aiOpen, bool hasCoach) {
    if (_selected == 'ai' && !aiOpen) return hasCoach ? 'coach' : 'build';
    return _selected;
  }

  Future<void> _applyPlan() async {
    final hasCoach = (ref
                .read(currentUserModelProvider)
                .asData
                ?.value
                ?.assignedCoachName ??
            '')
        .trim()
        .isNotEmpty;
    final selected = _effectiveSelection(_aiOpen, hasCoach);
    if (selected == 'ai' && !_aiOpen) {
      await ProLockSheet.show(context, ProFeature.aiCoachPlan);
      return;
    }
    final path = _routes[selected];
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

    final aiOpen = ref.watch(proFeatureProvider(ProFeature.aiCoachPlan));
    final selection = _effectiveSelection(aiOpen, coachName.isNotEmpty);

    final selectedName = switch (selection) {
      'coach' => 'coach_plan'.tr(context),
      'build' => 'build_my_own'.tr(context),
      _ => 'ai_coach_plan'.tr(context),
    };

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The navy header runs under the status bar: light icons.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: Column(
          children: [
            _buildHeader(context),
            Expanded(
              child: Stack(
                children: [
                  SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      NxSpace.gutter,
                      NxSpace.lg,
                      NxSpace.gutter,
                      NxSpace.xs,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── Choose a plan ────────────────────────────────
                        // One group, one question, one selection style. The
                        // featured card and the two option cards used to mark
                        // "selected" three different ways (a check, a radio,
                        // an outline) — so it was not obvious they were the
                        // SAME choice.
                        _sectionHead(
                          L.t('Your meal plan', 'خطتك الغذائية'),
                          L.t(
                            'Pick one — you can switch any time',
                            'اختار وحدة — وبتقدر تغيّر بأي وقت',
                          ),
                          first: true,
                        ),
                        KeyedSubtree(
                          key: tourKeyIfTop(context, TourPractice.nPlan),
                          child: Column(children: [
                        _buildFeaturedCard(context, selection, aiOpen),
                        SizedBox(height: NxSpace.sm),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _buildOptionCard(
                                  selection: selection,
                                  source: 'coach',
                                  icon: const AppIcon(
                                    AppIcons.coachPlan,
                                    size: 28,
                                    tintable: false,
                                  ),
                                  title: 'coach_plan'.tr(context),
                                  subtitle: coachSubtitle,
                                ),
                              ),
                              SizedBox(width: NxSpace.sm),
                              Expanded(
                                child: _buildOptionCard(
                                  selection: selection,
                                  source: 'build',
                                  icon: const AppIcon(
                                    AppIcons.customPlan,
                                    size: 28,
                                    color: Hp.orangeText,
                                  ),
                                  title: 'build_my_own'.tr(context),
                                  subtitle: 'build_my_own_desc'.tr(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                        ])),

                        // Orders one meal today, not a plan — shaped unlike
                        // the plan cards on purpose.
                        MealMarketEntry(padding: EdgeInsets.only(top: NxSpace.xl)),

                        // ── Tools ────────────────────────────────────────
                        // Rows, not big cards: these open straight away and
                        // are secondary to the plan choice above. As cards
                        // of the same size they competed with it.
                        _sectionHead(L.t('Tools', 'أدوات'), null),
                        Container(
                          key: tourKeyIfTop(context, TourPractice.nTools),
                          decoration: Hp.card,
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              _buildToolRow(
                                icon: const AppIcon(
                                  AppIcons.supplements,
                                  size: 24,
                                  tintable: false,
                                ),
                                title: 'supplements'.tr(context),
                                subtitle: 'creatine_whey'.tr(context),
                                onTap: () => _navigate('/supplements'),
                              ),
                              Divider(
                                height: 1,
                                thickness: 1,
                                indent: NxSpace.md + 11.w + NxSpace.sm,
                                endIndent: NxSpace.md,
                                color: Hp.line,
                              ),
                              _buildToolRow(
                                icon: const AppIcon(
                                  AppIcons.foodSearch,
                                  size: 24,
                                  tintable: false,
                                ),
                                title: 'food_search'.tr(context),
                                subtitle: 'gym_score'.tr(context),
                                onTap: () => _navigate('/food_search'),
                              ),
                            ],
                          ),
                        ),
                        // Clears the action bar and the nav bar beneath it.
                        SizedBox(height: _buttonBlock(context) + 12.h),
                      ],
                    ),
                  ),

                  // ── Action bar ──────────────────────────────────────────
                  // The button used to float bare over the cards and cut
                  // across whatever scrolled under it (the meal banner, the
                  // "Tools" heading). A fade from the page colour now sits
                  // behind it, so content slides away instead of colliding.
                  PositionedDirectional(
                    start: 0,
                    end: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Container(
                        height: _buttonBlock(context) + 6.5.h + NxSpace.xl,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Hp.ground.withValues(alpha: 0),
                              Hp.ground,
                              Hp.ground,
                            ],
                            stops: const [0, 0.35, 1],
                          ),
                        ),
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    start: NxSpace.gutter,
                    end: NxSpace.gutter,
                    bottom: _buttonBlock(context),
                    child: Pressable(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        _applyPlan();
                      },
                      child: Container(
                        height: 6.5.h,
                        decoration: BoxDecoration(
                          color: Hp.orange,
                          borderRadius: BorderRadius.circular(99),
                          boxShadow: Hp.orangeShadow,
                        ),
                        padding: EdgeInsets.symmetric(horizontal: NxSpace.lg),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // Names what it will open. "Apply plan" left the
                            // player to remember which card was selected.
                            Flexible(
                              child: Text(
                                L.t(
                                  'Continue with $selectedName',
                                  'تابع مع $selectedName',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NxType.heading.copyWith(
                                  color: Hp.onOrange,
                                ),
                              ),
                            ),
                            SizedBox(width: NxSpace.xs),
                            AppGlyph(
                              // matchTextDirection: points the right way in
                              // Arabic.
                              PhosphorIconsDuotone.arrowRight, matchTextDirection: true,
                              color: Hp.onOrange,
                              size: NxIconSize.md,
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
  /// clear it. Mirrors that bar's own height math plus the same Android
  /// system-nav inset the bar absorbs.
  double _buttonBlock(BuildContext context) {
    // 12.h, up from 10.5.h: at 10.5 the button's lower edge sat right on
    // the floating tab bar, with no air between them.
    // 12.h: clears the floating tab bar with air between them.
    return 12.h +
        (Theme.of(context).platform == TargetPlatform.android
            ? MediaQuery.of(context).padding.bottom * 0.7
            : 0);
  }

  /// Navy header behind the status bar — the same hero the workout tab uses,
  /// so the middle tabs read as one app.
  Widget _buildHeader(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadiusDirectional.only(
          bottomStart: Radius.circular(7.w),
          bottomEnd: Radius.circular(7.w),
        ),
        boxShadow: Hp.heroShadow,
      ),
      padding: EdgeInsetsDirectional.only(
        start: NxSpace.gutter,
        end: NxSpace.gutter,
        top: MediaQuery.paddingOf(context).top + NxSpace.sm,
        bottom: NxSpace.lg,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'nav_nutrition'.tr(context),
                  style: NxType.display.copyWith(
                    color: Colors.white,
                    fontSize: 24.sp,
                  ),
                ),
                SizedBox(height: NxSpace.xxs),
                Text(
                  'how_plan_meals'.tr(context),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NxType.body.copyWith(color: Hp.onHeroMuted),
                ),
              ],
            ),
          ),
          // A quiet mark on the right so the header is not a lone word.
          Container(
            width: 12.w,
            height: 12.w,
            decoration: const BoxDecoration(
              color: Hp.heroRaised,
              shape: BoxShape.circle,
            ),
            child: AppGlyph(
              PhosphorIconsDuotone.forkKnife,
              color: Hp.orange,
              size: NxIconSize.md,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHead(String text, String? sub, {bool first = false}) {
    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: first ? 0 : NxSpace.xl,
        bottom: NxSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: Hp.title),
          if (sub != null) ...[
            SizedBox(height: NxSpace.xxs * 0.5),
            Text(sub, style: Hp.caption),
          ],
        ],
      ),
    );
  }

  /// One selection language for all three plan cards: white card; the chosen
  /// one gets an orange outline and a filled radio. Nothing else changes, so
  /// the eye compares cards, not styles.
  BoxDecoration _cardBox(bool selected, double radius) {
    return BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: selected ? Hp.orange : Colors.transparent,
        width: 2,
      ),
      boxShadow: selected ? Hp.orangeShadow : Hp.cardShadow,
    );
  }

  Widget _iconTile(Widget icon, {required double size}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      child: icon,
    );
  }

  /// The radio every plan card carries, in the same corner.
  Widget _radio(bool selected) => AnimatedContainer(
    duration: NxMotion.fast,
    width: 6.w,
    height: 6.w,
    decoration: BoxDecoration(
      color: selected ? Hp.orange : Colors.transparent,
      shape: BoxShape.circle,
      border: Border.all(color: selected ? Hp.orange : Hp.faint, width: 2),
    ),
    child: selected
        ? AppGlyph(PhosphorIconsDuotone.check, color: Hp.onOrange, size: 14.sp)
        : null,
  );

  // Featured AI card — the recommendation, and a full-width row. PRO: when
  // the player does not have it, the card shows a PRO lock instead of the
  // radio, and tapping it explains how to get it rather than selecting it.
  Widget _buildFeaturedCard(BuildContext context, String selection, bool open) {
    final selected = open && selection == 'ai';
    return Pressable(
      scale: 0.98,
      onTap: () {
        HapticFeedback.selectionClick();
        if (!open) {
          ProLockSheet.show(context, ProFeature.aiCoachPlan);
          return;
        }
        setState(() => _selected = 'ai');
      },
      child: AnimatedContainer(
        duration: NxMotion.fast,
        padding: EdgeInsets.all(NxSpace.md),
        decoration: _cardBox(selected, NxRadius.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _iconTile(
              const AppIcon(AppIcons.aiPlan, size: 28, color: Hp.orangeText),
              size: 13.w,
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The recommendation is a label ABOVE the title, not a pill
                  // competing with the radio for the same corner.
                  Text(
                    open
                        ? L.t('RECOMMENDED', 'موصى به')
                        : L.t('PRO · ask to unlock', 'PRO · اطلب تفعيلها'),
                    style: NxType.caption.copyWith(
                      fontWeight: NxType.strong,
                      color: Hp.orangeText,
                      letterSpacing: 0.4,
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text('ai_coach_plan'.tr(context), style: Hp.title),
                  ),
                  SizedBox(height: NxSpace.xxs * 0.5),
                  Text(
                    // No fake numbers — the real targets are computed
                    // per-player once the plan is generated.
                    L.t(
                      'Personalized to your data & today\'s workout',
                      'مخصّصة لبياناتك ولتمرينك اليوم',
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Hp.caption,
                  ),
                  SizedBox(height: NxSpace.sm),
                  // What the plan covers, as three quiet dots — the old
                  // chips were the loudest thing on the card and said the
                  // least.
                  Wrap(
                    spacing: NxSpace.sm,
                    runSpacing: NxSpace.xxs,
                    children: [
                      _macroDot(L.t('Protein', 'بروتين'), Hp.blue),
                      _macroDot(L.t('Carbs', 'كربوهيدرات'), Hp.good),
                      _macroDot(L.t('Fat', 'دهون'), Hp.orange),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(width: NxSpace.xs),
            open ? _radio(selected) : _proBadge(),
          ],
        ),
      ),
    );
  }

  /// Where the radio would be, for a plan the player hasn't unlocked.
  Widget _proBadge() => Container(
    padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.5.h),
    decoration: BoxDecoration(
      color: Hp.ink,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppGlyph(PhosphorIconsDuotone.lock, size: 11.sp, color: Hp.orange),
        SizedBox(width: 1.w),
        Text(
          'PRO',
          style: NxType.caption.copyWith(
            fontWeight: NxType.strong,
            color: Colors.white,
            letterSpacing: 0.6,
          ),
        ),
      ],
    ),
  );

  Widget _macroDot(String label, Color dot) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 2.w,
        height: 2.w,
        decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
      ),
      SizedBox(width: NxSpace.xxs),
      Text(
        label,
        style: NxType.caption.copyWith(
          fontWeight: NxType.emphasis,
          color: Hp.inkSoft,
        ),
      ),
    ],
  );

  // Option card (vertical): icon tile, title, subtitle, the same radio.
  Widget _buildOptionCard({
    required String selection,
    required String source,
    required Widget icon,
    required String title,
    required String subtitle,
  }) {
    final selected = selection == source;
    return Pressable(
      scale: 0.98,
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _selected = source);
      },
      child: AnimatedContainer(
        duration: NxMotion.fast,
        padding: EdgeInsets.all(NxSpace.md),
        decoration: _cardBox(selected, NxRadius.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _iconTile(icon, size: 12.w),
                const Spacer(),
                _radio(selected),
              ],
            ),
            SizedBox(height: NxSpace.sm),
            Text(
              title,
              // Two lines: the Arabic and any longer coach label do not fit
              // on one, and a clipped title is the one thing that must read.
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Hp.heading,
            ),
            SizedBox(height: NxSpace.xxs * 0.5),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Hp.caption,
            ),
          ],
        ),
      ),
    );
  }

  // Tool row: opens straight away, so it carries a chevron, never a radio.
  Widget _buildToolRow({
    required Widget icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: NxSpace.md,
          vertical: NxSpace.sm,
        ),
        child: Row(
          children: [
            _iconTile(icon, size: 11.w),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Hp.heading,
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Hp.caption,
                  ),
                ],
              ),
            ),
            AppGlyph(
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              size: NxIconSize.xs * 0.8,
              color: Hp.muted,
            ),
          ],
        ),
      ),
    );
  }
}
