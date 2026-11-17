import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/nexus_athletic.dart';
import '../auth/data/auth_repository.dart';
import 'app_tour_state.dart';
import 'tour_practice.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

/// Starts «جولة NEXUS» by itself once, for a new player (tourAutoOpens) —
/// on the dashboard's first frame, straight on the live app. Draws nothing.
class AppTourGate extends ConsumerStatefulWidget {
  const AppTourGate({super.key});

  @override
  ConsumerState<AppTourGate> createState() => _AppTourGateState();
}

class _AppTourGateState extends ConsumerState<AppTourGate> {
  /// Opened in this run already (it is marked seen when they leave it).
  static bool _opened = false;

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final state = ref.watch(appTourProvider).asData?.value ?? const TourState();
    if (!_opened &&
        me != null &&
        tourAutoOpens(
          state: state,
          role: me.role,
          accountCreated: me.createdAt,
          now: DateTime.now(),
        )) {
      _opened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) startTour(context, ref);
      });
    }
    return const SizedBox.shrink();
  }
}

/// «جولة سريعة بـ NEXUS» on home, for a player who joined before the tour
/// existed: until they take it or close the card.
class TourHomeCard extends ConsumerWidget {
  const TourHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final state = ref.watch(appTourProvider).asData?.value ?? const TourState();
    if (me == null ||
        !tourCardShows(
          state: state,
          role: me.role,
          accountCreated: me.createdAt,
          now: DateTime.now(),
        )) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
      padding: EdgeInsets.fromLTRB(4.w, 1.4.h, 2.w, 1.4.h),
      decoration: BoxDecoration(
        color: Ax.ink,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        children: [
          AppIcon(AppIcons.introWeek, size: (20.sp) * 1.3),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(L.t('A quick tour of NEXUS', 'جولة سريعة بـ NEXUS'),
                    style: TextStyle(
                        fontSize: 14.5.sp,
                        fontWeight: FontWeight.w900,
                        color: Colors.white)),
                Text(L.t('One minute — what is where.', 'دقيقة وحدة — شو وين.'),
                    style: TextStyle(fontSize: 12.sp, color: Colors.white70)),
              ],
            ),
          ),
          TextButton(
            onPressed: () => startTour(context, ref),
            child: Text(L.t('Take it', 'شوفها'),
                style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.orange)),
          ),
          IconButton(
            tooltip: L.t('Close', 'سكّر'),
            onPressed: () {
              final uid = me.uid;
              ref
                  .read(appTourRepositoryProvider)
                  .dismissCard(uid)
                  .catchError((Object _) {});
            },
            icon: const AppGlyph(PhosphorIconsDuotone.x, color: Colors.white54),
          ),
        ],
      ),
    );
  }
}
