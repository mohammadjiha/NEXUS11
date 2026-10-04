import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/fade_indexed_stack.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/models/user_model.dart';
import '../views/admin_finance_view.dart';
import '../views/admin_more_view.dart';
import '../views/admin_notifications_view.dart';
import '../views/admin_overview_view.dart';
import '../views/admin_players_view.dart';

class AdminBottomNavNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setIndex(int index) => state = index;
}

final adminBottomNavProvider = NotifierProvider<AdminBottomNavNotifier, int>(
  AdminBottomNavNotifier.new,
);

class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentIndex = ref.watch(adminBottomNavProvider);

    // Guard: Only admins/owners/gymAdmins can stay here
    ref.listen<AsyncValue<UserModel?>>(currentUserModelProvider, (_, next) {
      final role = next.asData?.value?.role?.toLowerCase();
      if (next.hasValue && role != AppRole.admin && role != AppRole.owner && role != AppRole.gymAdmin) {
        context.go('/dashboard');
      }
    });

    final userModel = ref.watch(currentUserModelProvider).asData?.value;
    final userRole = userModel?.role?.toLowerCase();
    if (userModel != null && userRole != AppRole.admin && userRole != AppRole.owner && userRole != AppRole.gymAdmin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.go('/dashboard');
      });
      return const Scaffold(
        backgroundColor: Color(0xFF0A0A0F),
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }

    return Scaffold(
      backgroundColor: Ax.ground,
      body: Stack(
        children: [
          FadeIndexedStack(
            // Re-create children when the locale changes so kept-alive tabs
            // don't keep showing the previous language (L.t strings).
            key: ValueKey(ref.watch(localeProvider).languageCode),
            index: currentIndex,
            // The overview is in the player look. The other four are still
            // the dark panel (next phases) and draw on a dark ground, so each
            // keeps the background it was designed for.
            children: const [
              AdminOverviewView(),
              ColoredBox(color: Color(0xFF0A0A0F), child: AdminPlayersView()),
              ColoredBox(color: Color(0xFF0A0A0F), child: AdminFinanceView()),
              ColoredBox(color: Color(0xFF0A0A0F), child: AdminNotificationsView()),
              ColoredBox(color: Color(0xFF0A0A0F), child: AdminMoreView()),
            ],
          ),
          _buildBottomNav(context, ref, currentIndex),
        ],
      ),
    );
  }

  /// The player's tab bar: a floating white pill, outlined icons that fill
  /// when open, a short orange bar under the open tab. Same five tabs, same
  /// indices, same provider.
  Widget _buildBottomNav(BuildContext context, WidgetRef ref, int currentIndex) {
    return PositionedDirectional(
      bottom: 0,
      start: 0,
      end: 0,
      child: Padding(
        padding: EdgeInsets.only(
          left: 3.w,
          right: 3.w,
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
                color: Colors.white.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: Ax.line),
                boxShadow: [
                  BoxShadow(color: Ax.ink.withValues(alpha: 0.12), blurRadius: 28, offset: const Offset(0, 10)),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildNavItem(ref: ref, index: 0, currentIndex: currentIndex, icon: Icons.dashboard_outlined, activeIcon: Icons.dashboard_rounded, label: 'admin_nav_overview'.tr(context)),
                  _buildNavItem(ref: ref, index: 1, currentIndex: currentIndex, icon: Icons.people_alt_outlined, activeIcon: Icons.people_alt_rounded, label: 'admin_nav_players'.tr(context)),
                  _buildNavItem(ref: ref, index: 2, currentIndex: currentIndex, icon: Icons.account_balance_wallet_outlined, activeIcon: Icons.account_balance_wallet_rounded, label: 'admin_nav_finance'.tr(context)),
                  _buildNavItem(ref: ref, index: 3, currentIndex: currentIndex, icon: Icons.notifications_none_rounded, activeIcon: Icons.notifications_rounded, label: 'admin_nav_notifs'.tr(context)),
                  _buildNavItem(ref: ref, index: 4, currentIndex: currentIndex, icon: Icons.grid_view_outlined, activeIcon: Icons.grid_view_rounded, label: 'admin_nav_more'.tr(context)),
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
    required IconData icon,
    required IconData activeIcon,
    required String label,
  }) {
    final isSelected = index == currentIndex;
    final color = isSelected ? Ax.ink : Ax.muted;
    return Pressable(
      onTap: () => ref.read(adminBottomNavProvider.notifier).setIndex(index),
      child: SizedBox(
        width: 17.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: 3 + 0.3.h),
            Icon(isSelected ? activeIcon : icon, color: color, size: 20.sp),
            SizedBox(height: 0.3.h),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.5.sp,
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
              decoration: BoxDecoration(color: Ax.orange, borderRadius: BorderRadius.circular(99)),
            ),
          ],
        ),
      ),
    );
  }
}
