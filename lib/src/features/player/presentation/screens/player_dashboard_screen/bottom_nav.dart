part of '../player_dashboard_screen.dart';

extension _PlayerDashboardScreenStateBottomNav on _PlayerDashboardScreenState {
  Widget _buildBottomNav(BuildContext context, WidgetRef ref) {
    final currentIndex = ref.watch(bottomNavIndexProvider);

    return PositionedDirectional(
      bottom: 0,
      start: 0,
      end: 0,
      // Its own Consumer, so the tour flag redraws the bar alone.
      child: Consumer(
        builder: (context, ref, _) =>
            _buildNavBarContent(context, ref, currentIndex),
      ),
    );
  }

  Widget _buildNavBarContent(
    BuildContext context,
    WidgetRef ref,
    int currentIndex,
  ) {
    // The mockup's bar: one white rounded panel with five labelled
    // destinations. «المزيد» opens the quick-actions sheet that the «+»
    // used to (the Hub's tools). Index 2 still opens the Hub for a
    // notification link.
    final touring = ref.watch(tourPracticeProvider) != TourPractice.off;
    return Padding(
      padding: EdgeInsets.only(
        left: 3.w,
        right: 3.w,
        // The FULL Android system-nav-bar inset, so the items sit above the
        // back/home/recents buttons instead of behind them.
        bottom:
            1.2.h +
            (Theme.of(context).platform == TargetPlatform.android
                ? MediaQuery.of(context).padding.bottom * 0.7
                : 1.2.h),
      ),
      child: Container(
        height: 18.w,
        padding: EdgeInsets.symmetric(horizontal: NxSpace.xxs),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6.w),
          border: Border.all(color: _kLine.withValues(alpha: 0.6)),
          boxShadow: [
            BoxShadow(
              color: _kViolet.withValues(alpha: 0.10),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Row(
          children: [
            _buildNavItem(PhosphorIconsDuotone.house, L.t('Home', 'الرئيسية'),
                0, currentIndex, ref, touring: touring),
            _buildNavItem(PhosphorIconsDuotone.barbell,
                L.t('Workouts', 'التمارين'), 1, currentIndex, ref,
                touring: touring),
            _buildNavItem(PhosphorIconsDuotone.leaf,
                L.t('Nutrition', 'التغذية'), 3, currentIndex, ref,
                touring: touring),
            _buildNavItem(PhosphorIconsDuotone.users,
                L.t('Community', 'المجتمع'), 4, currentIndex, ref,
                touring: touring),
            Expanded(
              child: KeyedSubtree(
                key: tourSectionKeys[TourPractice.homePlus],
                child: _navCell(
                  icon: PhosphorIconsDuotone.squaresFour,
                  label: L.t('More', 'المزيد'),
                  selected: false,
                  onTap: () => _showQuickActions(context, ref),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A round white floating button (the quick-actions sheet's «×»).
  Widget _floatingDisc({
    required String label,
    required VoidCallback onTap,
    required Widget child,
  }) => Semantics(
    button: true,
    label: label,
    child: Pressable(
      onTap: onTap,
      child: Container(
        width: 15.w,
        height: 15.w,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: _kLine),
          boxShadow: [
            BoxShadow(
              color: _kInk.withValues(alpha: 0.10),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: child,
      ),
    ),
  );
}
