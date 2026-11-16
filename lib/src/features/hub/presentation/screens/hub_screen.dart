import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../../features/ai_tracking/presentation/screens/ai_tracking_screen.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_chat_screen.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_live_screen.dart';
import '../../../../features/coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../../features/gym/presentation/screens/exercises_screen.dart';
import '../../../../features/nutrition/presentation/screens/ai_food_scanner_screen.dart';
import '../../../../features/profile/presentation/screens/profile_screen.dart';
import '../../../../features/shop/presentation/screens/nexus_shop_screen.dart';
import '../../../app_tour/tour_practice.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../trial/domain/trial_info.dart';
import '../../../trial/presentation/trial_gate.dart';

class HubScreen extends ConsumerWidget {
  const HubScreen({super.key});

  // THE HUB, REORGANISED
  // ────────────────────
  // It was eight cards in eight unrelated iOS accent colours (blue, green,
  // purple, violet, black, orange, cyan, pink) in two shapes — square tiles
  // and wide rows — mixed inside the same section with no rule for which
  // was which. Colour meant nothing and shape meant nothing.
  //
  // Now shape carries the meaning:
  //   • the four AI tools are the one grid of equal tiles — they are the
  //     reason the hub exists;
  //   • everything else is a grouped list of rows with chevrons — places you
  //     go, the way every settings screen shows them.
  // And the three tools behind PRO now SAY so, on the tile, before the tap —
  // they used to look free and open a lock sheet.
  //
  // Every destination and every gate is the one it was.

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foodScanOpen = ref.watch(proFeatureProvider(ProFeature.foodScan));
    final formOpen = ref.watch(proFeatureProvider(ProFeature.formCheck));

    void openHumanCoach() {
      final currentUser = ref.read(currentUserModelProvider).value;
      if (currentUser != null &&
          currentUser.assignedCoachUid != null &&
          currentUser.assignedCoachUid!.trim().isNotEmpty) {
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => HumanCoachChatScreen(
              chatId:
                  '${currentUser.uid.trim()}_${currentUser.assignedCoachUid!.trim()}',
              participantName:
                  currentUser.assignedCoachName ?? 'coach_label'.tr(context),
            ),
          ),
        );
      } else {
        // Not a silent no-op when no coach is assigned yet.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('no_coach_assigned_yet'.tr(context))),
        );
      }
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The navy header runs under the status bar: light icons.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Ax.ground,
        // The navy header is pinned; the page scrolls beneath it, under its
        // rounded corners.
        body: CustomMultiChildLayout(
          delegate: _PinnedHeaderLayout(overlap: 7.w),
          children: [
            LayoutId(
              id: _PinnedHeaderLayout.body,
              child: SingleChildScrollView(
                padding: EdgeInsets.only(top: 7.w, bottom: 15.h),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: NxSpace.gutter),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── AI tools: the grid ─────────────────────────────────
                      _sectionTitle('ai_tools'.tr(context)),
                      KeyedSubtree(
                        key: tourSectionKeys[TourPractice.hubAi],
                        child: Column(children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _tile(
                                title: 'food_scanner'.tr(context),
                                subtitle: 'food_scanner_desc'.tr(context),
                                iconAsset: AppIcons.foodScan,
                                locked: !foodScanOpen,
                                onTap: () => pushIfPro(
                                  context,
                                  ref,
                                  ProFeature.foodScan,
                                  () => const AIFoodScannerScreen(),
                                ),
                              ),
                            ),
                            SizedBox(width: NxSpace.sm),
                            Expanded(
                              child: _tile(
                                title: 'form_coach'.tr(context),
                                subtitle: 'form_coach_desc'.tr(context),
                                iconAsset: AppIcons.formCoach,
                                tintable: false,
                                locked: !formOpen,
                                onTap: () => pushIfPro(
                                  context,
                                  ref,
                                  ProFeature.formCheck,
                                  () => const AICoachLiveScreen(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: NxSpace.sm),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _tile(
                                title: 'ai_tracking'.tr(context),
                                subtitle: 'ai_tracking_desc'.tr(context),
                                iconAsset: AppIcons.aiTracking,
                                tintable: false,
                                // Gated on formCheck — the same gate it had.
                                locked: !formOpen,
                                onTap: () => pushIfPro(
                                  context,
                                  ref,
                                  ProFeature.formCheck,
                                  () => const AiTrackingScreen(),
                                ),
                              ),
                            ),
                            SizedBox(width: NxSpace.sm),
                            Expanded(
                              child: _tile(
                                title: 'ai_chat_assistant'.tr(context),
                                subtitle: 'ai_chat_assistant_desc'.tr(context),
                                iconAsset: AppIcons.aiChat,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => const AiCoachChatScreen(),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ])),

                      // ── Lifestyle: a list ──────────────────────────────────
                      _sectionTitle('lifestyle'.tr(context)),
                      KeyedSubtree(
                        key: tourSectionKeys[TourPractice.hubLife],
                        child: _group([
                        _row(
                          title: 'my_profile'.tr(context),
                          subtitle: 'my_profile_desc'.tr(context),
                          iconAsset: AppIcons.profile,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const ProfileScreen(),
                            ),
                          ),
                        ),
                        _row(
                          title: 'nexus_shop'.tr(context),
                          subtitle: 'nexus_shop_desc'.tr(context),
                          iconAsset: AppIcons.shop,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const NexusShopScreen(),
                            ),
                          ),
                        ),
                        _row(
                          title: 'exercises_label'.tr(context),
                          subtitle: 'search_exercises'.tr(context),
                          iconAsset: AppIcons.exercises,
                          onTap: () => ref.read(trialLockedProvider(
                                  TrialFeature.exerciseLibrary))
                              ? showTrialLockedSheet(
                                  context, TrialFeature.exerciseLibrary)
                              : Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (_) => const ExercisesScreen(),
                                  ),
                                ),
                        ),
                      ])),

                      // ── Support ────────────────────────────────────────────
                      _sectionTitle('support'.tr(context)),
                      KeyedSubtree(
                        key: tourSectionKeys[TourPractice.hubSupport],
                        child: _group([
                        _row(
                          title: 'human_coach'.tr(context),
                          subtitle: 'human_coach_desc'.tr(context),
                          iconAsset: AppIcons.humanCoach,
                          tintable: false,
                          onTap: openHumanCoach,
                        ),
                      ])),
                    ],
                  ),
                ),
              ),
            ),
            LayoutId(
              id: _PinnedHeaderLayout.header,
              child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Ax.hero,
                    borderRadius: BorderRadiusDirectional.only(
                      bottomStart: Radius.circular(7.w),
                      bottomEnd: Radius.circular(7.w),
                    ),
                    boxShadow: Ax.heroShadow,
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
                              'the_hub'.tr(context),
                              style: NxType.display.copyWith(
                                color: Colors.white,
                                fontSize: 24.sp,
                              ),
                            ),
                            SizedBox(height: NxSpace.xxs),
                            Text(
                              'hub_subtitle'.tr(context),
                              style: NxType.body.copyWith(
                                color: Ax.onHeroMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 12.w,
                        height: 12.w,
                        decoration: const BoxDecoration(
                          color: Ax.heroRaised,
                          shape: BoxShape.circle,
                        ),
                        child: AppGlyph(
                          PhosphorIconsDuotone.squaresFour,
                          color: Ax.orange,
                          size: NxIconSize.md,
                        ),
                      ),
                    ],
                  ),
                ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) => Padding(
    padding: EdgeInsets.only(top: NxSpace.xl, bottom: NxSpace.sm),
    child: Text(title, style: Ax.title),
  );

  Widget _iconTile(String iconAsset, bool tintable, Color tint, double size) =>
      Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Ax.fill,
          borderRadius: BorderRadius.circular(size * 0.3),
        ),
        alignment: Alignment.center,
        child: AppIcon(
          iconAsset,
          size: size * 0.72,
          // Full-colour artwork keeps its own palette; flat glyphs take one
          // colour — the same one on every tile.
          color: tint,
          tintable: tintable,
        ),
      );

  /// An AI tool: equal tile in the grid. [locked] adds a PRO label so the
  /// gate is visible before the tap, not after it.
  Widget _tile({
    required String title,
    required String subtitle,
    required String iconAsset,
    required VoidCallback onTap,
    bool tintable = false,
    bool locked = false,
  }) {
    return Pressable(
      scale: 0.97,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(NxSpace.md),
        decoration: Ax.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _iconTile(iconAsset, tintable, Ax.orangeText, 12.w),
                const Spacer(),
                if (locked)
                  // A filled badge, not a hairline outline: the thin ring with
                  // tiny text read as a smudge in the card corner.
                  Container(
                    // Fixed height + centred children: vertical padding left
                    // the Latin "PRO" (a fallback face) riding low.
                    height: 6.4.w,
                    padding: EdgeInsets.symmetric(horizontal: 2.4.w),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Ax.orange,
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: [
                        BoxShadow(
                          color: Ax.orange.withValues(alpha: 0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.lock,
                          size: 12.sp,
                          color: Ax.onOrange,
                        ),
                        SizedBox(width: 1.w),
                        Text(
                          'PRO',
                          textDirection: TextDirection.ltr,
                          strutStyle: StrutStyle(
                            fontSize: 12.5.sp,
                            height: 1,
                            forceStrutHeight: true,
                            leadingDistribution: TextLeadingDistribution.even,
                          ),
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w900,
                            // Navy: white on this orange is 2.8:1.
                            color: Ax.onOrange,
                            height: 1,
                            leadingDistribution: TextLeadingDistribution.even,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            SizedBox(height: NxSpace.md),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Ax.heading,
            ),
            SizedBox(height: NxSpace.xxs * 0.5),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Ax.caption,
            ),
          ],
        ),
      ),
    );
  }

  /// A white group of rows separated by hairlines, inset to the text.
  Widget _group(List<Widget> rows) => Container(
    decoration: Ax.card,
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final (i, r) in rows.indexed) ...[
          if (i > 0)
            Divider(
              height: 1,
              thickness: 1,
              indent: NxSpace.md + 11.w + NxSpace.sm,
              endIndent: NxSpace.md,
              color: Ax.line,
            ),
          r,
        ],
      ],
    ),
  );

  Widget _row({
    required String title,
    required String subtitle,
    required String iconAsset,
    required VoidCallback onTap,
    bool tintable = false,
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
            _iconTile(iconAsset, tintable, Ax.ink, 11.w),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Ax.heading,
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Ax.caption,
                  ),
                ],
              ),
            ),
            // arrow_forward_ios carries matchTextDirection — mirrors in RTL.
            AppGlyph(
              PhosphorIconsDuotone.caretRight, matchTextDirection: true,
              color: Ax.muted,
              size: NxIconSize.xs * 0.8,
            ),
          ],
        ),
      ),
    );
  }
}

/// Pins the navy header over the scrolling page: the header takes the height
/// it needs, the scroll area starts [overlap] above its bottom edge so content
/// passes under the rounded corners, and the header is painted last so its
/// shadow falls on the cards.
class _PinnedHeaderLayout extends MultiChildLayoutDelegate {
  _PinnedHeaderLayout({required this.overlap});

  static const header = 'header';
  static const body = 'body';

  final double overlap;

  @override
  void performLayout(Size size) {
    final headerHeight = layoutChild(
      header,
      // Unbounded height on purpose: a header whose Column is MainAxisSize.max
      // would otherwise stretch to the whole screen. Unbounded, it takes
      // exactly the height of what it holds.
      BoxConstraints(minWidth: size.width, maxWidth: size.width),
    ).height;
    final top = (headerHeight - overlap).clamp(0.0, size.height).toDouble();
    layoutChild(
      body,
      BoxConstraints.tight(Size(size.width, size.height - top)),
    );
    positionChild(body, Offset(0, top));
    positionChild(header, Offset.zero);
  }

  @override
  bool shouldRelayout(_PinnedHeaderLayout oldDelegate) =>
      oldDelegate.overlap != overlap;
}
