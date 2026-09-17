import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../../features/ai_tracking/presentation/screens/ai_tracking_screen.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_chat_screen.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_live_screen.dart';
import '../../../../features/coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../../features/gym/presentation/screens/exercises_screen.dart';
import '../../../../features/nutrition/presentation/screens/ai_food_scanner_screen.dart';
import '../../../../features/profile/presentation/screens/profile_screen.dart';
import '../../../../features/shop/presentation/screens/nexus_shop_screen.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;

class HubScreen extends ConsumerWidget {
  const HubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The header runs under the status bar, so its icons flip to white.
      // Scoped here rather than set globally, so the other tabs keep dark ones.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
      backgroundColor: Colors.white,
      body: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: 15.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header ─────────────────────────────────────────────────────
              // Same orange panel the workout tab uses, so the two centre tabs
              // read as one app rather than two.
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: kBrandOrange,
                  borderRadius: BorderRadiusDirectional.only(
                    bottomStart: Radius.circular(7.w),
                    bottomEnd: Radius.circular(7.w),
                  ),
                ),
                padding: EdgeInsetsDirectional.only(
                  start: 5.w,
                  end: 5.w,
                  top: MediaQuery.paddingOf(context).top + 2.h,
                  bottom: 3.h,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'the_hub'.tr(context),
                      style: TextStyle(
                        fontSize: 26.sp,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -1,
                      ),
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      'hub_subtitle'.tr(context),
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: Colors.white.withValues(alpha: 0.80),
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 3.h),
              Padding(
                padding: EdgeInsetsDirectional.only(start: 5.w, end: 5.w),
                child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              
              // AI TOOLS SECTION
              _buildSectionTitle('ai_tools'.tr(context)),
              SizedBox(height: 2.h),
              Row(
                children: [
                  Expanded(
                    child: _buildHubCard(
                      context,
                      title: 'food_scanner'.tr(context),
                      subtitle: 'food_scanner_desc'.tr(context),
                      iconAsset: AppIcons.foodScan,
                      color: const Color(0xFF007AFF),
                      onTap: () => pushIfPro(context, ref, ProFeature.foodScan,
                          () => const AIFoodScannerScreen()),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: _buildHubCard(
                      context,
                      title: 'form_coach'.tr(context),
                      subtitle: 'form_coach_desc'.tr(context),
                      iconAsset: AppIcons.formCoach,
                      tintable: false,
                      color: const Color(0xFF34C759),
                      onTap: () => pushIfPro(context, ref, ProFeature.formCheck,
                          () => const AICoachLiveScreen()),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 3.w),
              _buildHubCard(
                context,
                title: 'ai_tracking'.tr(context),
                subtitle: 'ai_tracking_desc'.tr(context),
                iconAsset: AppIcons.aiTracking,
                      tintable: false,
                color: const Color(0xFFAF52DE),
                isWide: true,
                onTap: () => pushIfPro(context, ref, ProFeature.formCheck,
                    () => const AiTrackingScreen()),
              ),
              SizedBox(height: 3.w),
              _buildHubCard(
                context,
                title: 'ai_chat_assistant'.tr(context),
                subtitle: 'ai_chat_assistant_desc'.tr(context),
                iconAsset: AppIcons.aiChat,
                color: const Color(0xFF8E2DE2),
                isWide: true,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiCoachChatScreen())),
              ),
              
              SizedBox(height: 4.h),

              // ACCOUNT & SHOP SECTION
              _buildSectionTitle('lifestyle'.tr(context)),
              SizedBox(height: 2.h),
              Row(
                children: [
                  Expanded(
                    child: _buildHubCard(
                      context,
                      title: 'my_profile'.tr(context),
                      subtitle: 'my_profile_desc'.tr(context),
                      iconAsset: AppIcons.profile,
                      color: const Color(0xFF1C1C1E),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: _buildHubCard(
                      context,
                      title: 'nexus_shop'.tr(context),
                      subtitle: 'nexus_shop_desc'.tr(context),
                      iconAsset: AppIcons.shop,
                      color: const Color(0xFFFF9500),
                      onTap: () => Navigator.push(context,
                          MaterialPageRoute(builder: (_) => const NexusShopScreen())),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 3.w),
              _buildHubCard(
                context,
                title: 'exercises_label'.tr(context),
                subtitle: 'search_exercises'.tr(context),
                iconAsset: AppIcons.exercises,
                color: const Color(0xFF5AC8FA),
                isWide: true,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExercisesScreen())),
              ),
              
              SizedBox(height: 4.h),

              // SUPPORT
              _buildSectionTitle('support'.tr(context)),
              SizedBox(height: 2.h),
              _buildHubCard(
                context,
                title: 'human_coach'.tr(context),
                subtitle: 'human_coach_desc'.tr(context),
                iconAsset: AppIcons.humanCoach,
                      tintable: false,
                color: const Color(0xFFFF2D55),
                isWide: true,
                onTap: () {
                  final currentUser = ref.read(currentUserModelProvider).value;
                  if (currentUser != null &&
                      currentUser.assignedCoachUid != null &&
                      currentUser.assignedCoachUid!.trim().isNotEmpty) {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => HumanCoachChatScreen(
                      chatId: '${currentUser.uid.trim()}_${currentUser.assignedCoachUid!.trim()}',
                      participantName: currentUser.assignedCoachName ?? 'coach_label'.tr(context),
                    )));
                  } else {
                    // Was a silent no-op when the player has no assigned
                    // coach yet — tapping did nothing with zero feedback,
                    // which just looks broken. Same message/pattern already
                    // used for this exact case in player_dashboard_screen.dart.
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('no_coach_assigned_yet'.tr(context))),
                    );
                  }
                },
              ),
            ],
          ),
              ),
            ],
          ),
      ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      // Sentence case, not SHOUTED: these are headings in a list, and the
      // uppercase + wide tracking made them compete with the card titles.
      title,
      style: TextStyle(
        fontSize: 18.sp,
        fontWeight: FontWeight.w900,
        color: const Color(0xFF0D0D0F),
        letterSpacing: -0.3,
      ),
    );
  }

  Widget _buildHubCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String iconAsset,
    required Color color,
    required VoidCallback onTap,
    bool isWide = false,
    // Full-colour artwork keeps its own palette; flat glyphs get tinted to
    // match the card's accent. See AppIcon.
    bool tintable = true,
    double iconScale = 1.0,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(isWide ? 5.w : 4.5.w),
        decoration: BoxDecoration(
          // Flat grey fill, no shadow — the surface every card in the redesign
          // now uses. The white-card-with-shadow look was the old theme's.
          color: const Color(0xFFF5F5F7),
          borderRadius: BorderRadius.circular(5.w),
        ),
        child: isWide 
            ? Row(
                children: [
                  Container(
                    width: 14.w,
                    height: 14.w,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(4.w),
                    ),
                    alignment: Alignment.center,
                    child: AppIcon(
                      iconAsset,
                      size: 22.sp,
                      color: color,
                      tintable: tintable,
                      scale: iconScale,
                    ),
                  ),
                  SizedBox(width: 4.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17.sp,
                            fontWeight: FontWeight.w900,
                            color: const Color(0xFF0D0D0F),
                            letterSpacing: -0.2,
                            height: 1.2,
                          ),
                        ),
                        SizedBox(height: 0.5.h),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            color: const Color(0xFF6E6E73),
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // arrow_forward carries matchTextDirection — it mirrors for
                  // Arabic on its own, which chevron_right does not.
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    color: const Color(0xFF8E8E93),
                    size: 14.sp,
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 14.w,
                    height: 14.w,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(4.w),
                    ),
                    alignment: Alignment.center,
                    child: AppIcon(
                      iconAsset,
                      size: 22.sp,
                      color: color,
                      tintable: tintable,
                      scale: iconScale,
                    ),
                  ),
                  SizedBox(height: 2.5.h),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.5.sp,
                      fontWeight: FontWeight.w900,
                      color: const Color(0xFF0D0D0F),
                      letterSpacing: -0.2,
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 0.6.h),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: const Color(0xFF6E6E73),
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
      ),
    );
  }
}
