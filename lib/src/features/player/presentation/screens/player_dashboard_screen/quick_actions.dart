part of '../player_dashboard_screen.dart';

extension _PlayerDashboardScreenStateQuickActions on _PlayerDashboardScreenState {
  /// The «+» sheet: the Hub's tools, now that the Hub has no tab. Each tile
  /// opens what the Hub's tile opened, behind the same PRO or trial gate.
  /// Hub entries that home already shows (smart coach, your coach, profile)
  /// are left out, so nothing appears twice.
  ///
  /// Drawn as Bevel's: a frosted card floating over the blurred page, one
  /// dark glyph per white disc, and an «×» where the «+» was.
  void _showQuickActions(BuildContext context, WidgetRef ref) {
    void push(Widget page) =>
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    final foodScanOpen = ref.read(proFeatureProvider(ProFeature.foodScan));
    final formOpen = ref.read(proFeatureProvider(ProFeature.formCheck));

    final actions = <(DuoIcon, String, bool, VoidCallback)>[
      (
        PhosphorIconsDuotone.scan,
        'food_scanner'.tr(context),
        !foodScanOpen,
        () => pushIfPro(
          context,
          ref,
          ProFeature.foodScan,
          () => const AIFoodScannerScreen(),
        ),
      ),
      (
        PhosphorIconsDuotone.videoCamera,
        'form_coach'.tr(context),
        !formOpen,
        () => pushIfPro(
          context,
          ref,
          ProFeature.formCheck,
          () => const AICoachLiveScreen(),
        ),
      ),
      (
        PhosphorIconsDuotone.sparkle,
        'ai_tracking'.tr(context),
        // Gated on formCheck — the same gate the Hub gave it.
        !formOpen,
        () => pushIfPro(
          context,
          ref,
          ProFeature.formCheck,
          () => const AiTrackingScreen(),
        ),
      ),
      (
        PhosphorIconsDuotone.barbell,
        'exercises_label'.tr(context),
        false,
        () => ref.read(trialLockedProvider(TrialFeature.exerciseLibrary))
            ? showTrialLockedSheet(context, TrialFeature.exerciseLibrary)
            : push(const ExercisesScreen()),
      ),
      (
        PhosphorIconsDuotone.shoppingBag,
        'nexus_shop'.tr(context),
        false,
        () => push(const NexusShopScreen()),
      ),
    ];

    // Same bottom inset as the tab bar, so the «×» lands on the «+».
    final bottom =
        1.4.h +
        (Theme.of(context).platform == TargetPlatform.android
            ? MediaQuery.of(context).padding.bottom * 0.7
            : 1.2.h);

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: L.t('Close', 'إغلاق'),
      barrierColor: Colors.transparent,
      transitionDuration: NxMotion.fast,
      pageBuilder: (sheetContext, _, _) {
        void close() => Navigator.pop(sheetContext);
        // A dialog route has no Material of its own: without this the
        // labels draw with the debug underline.
        return Material(
          type: MaterialType.transparency,
          child: Stack(
          children: [
            // The page stays in view, frosted (Bevel).
            Positioned.fill(
              child: GestureDetector(
                onTap: close,
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                  child: ColoredBox(color: _kGround.withValues(alpha: 0.4)),
                ),
              ),
            ),
            PositionedDirectional(
              start: 3.w,
              end: 3.w,
              bottom: bottom,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(NxRadius.sheet),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: NxSpace.sm,
                          vertical: NxSpace.lg,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.82),
                          borderRadius: BorderRadius.circular(NxRadius.sheet),
                          border: Border.all(color: Colors.white),
                          boxShadow: [
                            BoxShadow(
                              color: _kInk.withValues(alpha: 0.12),
                              blurRadius: 32,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: LayoutBuilder(
                          builder: (context, box) => Wrap(
                            // A short last row sits in the middle.
                            alignment: WrapAlignment.center,
                            runSpacing: NxSpace.lg,
                            children: [
                              for (final (icon, label, locked, onTap)
                                  in actions)
                                SizedBox(
                                  width: box.maxWidth / 3,
                                  child: _quickAction(
                                    icon: icon,
                                    label: label,
                                    locked: locked,
                                    onTap: () {
                                      // Close first, so the page opens on
                                      // top of the app, not under the card.
                                      close();
                                      onTap();
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: NxSpace.sm),
                  _floatingDisc(
                    label: L.t('Close', 'إغلاق'),
                    onTap: close,
                    child: AppGlyph(PhosphorIconsDuotone.x, size: 24.sp, color: _kInk),
                  ),
                ],
              ),
            ),
          ],
          ),
        );
      },
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.04),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  /// One tile of the «+» card: a dark glyph on a white disc, its name under.
  /// A PRO tool carries a small lock before the tap, as on the Hub.
  Widget _quickAction({
    required DuoIcon icon,
    required String label,
    required bool locked,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 15.w,
                height: 15.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: _kCardShadow,
                ),
                child: AppGlyph(icon, size: NxIconSize.lg, color: _kInk),
              ),
              if (locked)
                PositionedDirectional(
                  top: -4,
                  end: -4,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: _kAccent,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.lock,
                      size: 13.sp,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: NxSpace.xs),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: NxType.caption.copyWith(
              color: _kInk,
              fontWeight: NxType.emphasis,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildNavItem(
    DuoIcon inactiveIcon,
    DuoIcon activeIcon,
    String label,
    int index,
    int currentIndex,
    WidgetRef ref, {
    required bool touring,
  }) {
    final isSelected = index == currentIndex;

    final color = isSelected ? _kAccent : _kNavInactive;
    // No visible label: the icon alone. The label is still read out by
    // screen readers.
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: Pressable(
      onTap: () => ref.read(bottomNavIndexProvider.notifier).select(index),
      child: SizedBox(
        // The tour lights each tab (TourWorkoutCoach). Only while it runs:
        // the bar cross-fades as home scrolls, and for that moment two bars
        // are drawn.
        key: touring ? tourTabKeys[index] : null,
        width: 17.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Matches the underline's height + gap below, so the icon is
            // centred in the bar instead of riding high above the
            // "you are here" mark.
            SizedBox(height: 3 + 0.6.h),
            AppGlyph(
              isSelected ? activeIcon : inactiveIcon,
              size: 24.sp,
              color: color,
              filled: isSelected,
            ),
            SizedBox(height: 0.6.h),
            // The "you are here" mark: a short orange bar under the open tab.
            AnimatedContainer(
              duration: NxMotion.fast,
              width: isSelected ? 4.w : 0,
              height: 3,
              decoration: BoxDecoration(
                color: _kAccent,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
