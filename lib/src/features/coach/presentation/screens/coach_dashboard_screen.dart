import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../../core/widgets/fade_indexed_stack.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/models/user_model.dart';
import 'coach_home_view.dart';
import 'coach_messages_view.dart';
import 'coach_players_view.dart';

class CoachBottomNavNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setIndex(int index) => state = index;
}

final coachBottomNavProvider = NotifierProvider<CoachBottomNavNotifier, int>(
  CoachBottomNavNotifier.new,
);

class CoachDashboardScreen extends ConsumerWidget {
  const CoachDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentIndex = ref.watch(coachBottomNavProvider);

    // ── Backend role guard ────────────────────────────────────────────────────
    // GoRouter redirect is client-side only. We re-validate the role from the
    // live Firestore stream so a downgraded account is ejected immediately,
    // even if the user is already on this screen.
    ref.listen<AsyncValue<UserModel?>>(currentUserModelProvider, (_, next) {
      final role = next.asData?.value?.role;
      if (next.hasValue && !AppRole.isPrivileged(role)) {
        context.go('/dashboard');
      }
    });

    // Synchronous guard for initial render (stream already resolved)
    final userModel = ref.watch(currentUserModelProvider).asData?.value;
    if (userModel != null && !AppRole.isPrivileged(userModel.role)) {
      // Role was revoked — redirect on next frame to avoid build-phase navigation
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.go('/dashboard');
      });
      return const Scaffold(
        backgroundColor: Hp.ground,
        body: Center(child: CircularProgressIndicator(color: Hp.orange)),
      );
    }
    // ─────────────────────────────────────────────────────────────────────────

    return Scaffold(
      backgroundColor: Hp.ground,
      body: Stack(
        children: [
          FadeIndexedStack(
            index: currentIndex,
            children: const [
              CoachHomeView(),
              CoachPlayersView(),
              CoachMessagesView(),
            ],
          ),
          _buildBottomNav(context, ref, currentIndex),
        ],
      ),
    );
  }

  /// The player's tab bar: a floating white pill, outlined icons that fill
  /// when open, a short orange bar under the open tab. Same three tabs, same
  /// indices, same provider.
  Widget _buildBottomNav(BuildContext context, WidgetRef ref, int currentIndex) {
    return PositionedDirectional(
      bottom: 0,
      start: 0,
      end: 0,
      child: Padding(
        padding: EdgeInsets.only(
          left: 4.w,
          right: 4.w,
          bottom: 1.4.h +
              (Theme.of(context).platform == TargetPlatform.android
                  ? MediaQuery.of(context).padding.bottom * 0.7
                  : 1.2.h),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              padding: EdgeInsets.only(top: 1.4.h, bottom: 0.6.h),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: Hp.line),
                boxShadow: [
                  BoxShadow(
                    color: Hp.ink.withValues(alpha: 0.10),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildNavItem(
                    ref: ref,
                    index: 0,
                    currentIndex: currentIndex,
                    icon: PhosphorIconsDuotone.house,
                    activeIcon: PhosphorIconsDuotone.house,
                    label: 'nav_home'.tr(context),
                  ),
                  _buildNavItem(
                    ref: ref,
                    index: 1,
                    currentIndex: currentIndex,
                    icon: PhosphorIconsDuotone.users,
                    activeIcon: PhosphorIconsDuotone.users,
                    label: 'coach_players'.tr(context),
                  ),
                  _buildNavItem(
                    ref: ref,
                    index: 2,
                    currentIndex: currentIndex,
                    icon: PhosphorIconsDuotone.chatCircle,
                    activeIcon: PhosphorIconsDuotone.chatCircle,
                    label: 'coach_messages'.tr(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required WidgetRef ref,
    required int index,
    required int currentIndex,
    required DuoIcon icon,
    required DuoIcon activeIcon,
    required String label,
  }) {
    final isSelected = index == currentIndex;
    final color = isSelected ? Hp.ink : Hp.muted;
    return Pressable(
      onTap: () => ref.read(coachBottomNavProvider.notifier).setIndex(index),
      child: SizedBox(
        width: 22.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 3 + 0.3.h),
            AppGlyph(isSelected ? activeIcon : icon, size: 21.sp, color: color, filled: isSelected),
            SizedBox(height: 0.3.h),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: color,
                ),
              ),
            ),
            SizedBox(height: 0.3.h),
            AnimatedContainer(
              duration: NxMotion.fast,
              width: isSelected ? 4.w : 0,
              height: 3,
              decoration: BoxDecoration(
                color: Hp.orange,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
