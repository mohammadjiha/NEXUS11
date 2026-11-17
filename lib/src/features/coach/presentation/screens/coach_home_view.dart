import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../admin/data/admin_repository.dart';
import '../../../admin/presentation/views/admin_checkin_view.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coach_attendance/coach_attendance_card.dart';
import '../../../machines/presentation/gym_machines_screen.dart';
import '../../../player/providers/dashboard_providers.dart' show dashboardDateLabel;
import '../../../profile/data/avatar_catalog.dart';
import '../../../profile/data/body_data.dart';
import '../../../smart_workout/presentation/screens/gym_training_screen.dart';
import '../../../spotter/spotter_widgets.dart';
import '../../../super_admin/presentation/shell/sa_exercise_review_screen.dart';
import '../../../user/models/user_model.dart';
import '../../data/coach_repository.dart';
import '../../providers/notifications_provider.dart';
import '../widgets/coach_priority_list.dart';
import 'coach_broadcast_screen.dart';
import 'coach_dashboard_screen.dart' show coachBottomNavProvider;
import 'notifications_sheet.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'coach_home_view/header.dart';
part 'coach_home_view/quick_send_sheet_state.dart';

class CoachHomeView extends ConsumerWidget {
  const CoachHomeView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final firstName = (me?.firstName ?? '').trim();

    return ColoredBox(
      color: Hp.ground,
      child: Column(
        children: [
          _Header(me: me, firstName: firstName),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                NxSpace.gutter,
                NxSpace.md,
                NxSpace.gutter,
                14.h, // clears the floating tab bar
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TodayHero(me: me),
                  SizedBox(height: NxSpace.xl),

                  Text(L.t('What do you want to do?', 'شو بدك تعمل؟'), style: Hp.title),
                  SizedBox(height: NxSpace.sm),
                  _ActionGrid(me: me),
                  SizedBox(height: NxSpace.xl),

                  Text(L.t("Today's priorities", 'أولويات اليوم'), style: Hp.title),
                  SizedBox(height: NxSpace.xxs),
                  Text(
                    L.t('Who needs you today, and why — tap a name to open them.',
                        'مين محتاجك اليوم وليش — اكبس على الاسم لتفتحه.'),
                    style: Hp.caption,
                  ),
                  SizedBox(height: NxSpace.sm),
                  const CoachPriorityList(),
                  SizedBox(height: NxSpace.lg),

                  const CoachAttendanceCard(),
                  SizedBox(height: NxSpace.lg),

                  const SpotAvailabilityCard(),
                  SizedBox(height: NxSpace.xl),

                  _SectionHeader(
                    title: L.t('My players', 'لاعبيني'),
                    link: L.t('All', 'الكل'),
                    onTap: () => ref.read(coachBottomNavProvider.notifier).setIndex(1),
                  ),
                  SizedBox(height: NxSpace.sm),
                  const _PlayersPreview(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Header ──────────────────────────────────────────────────────────────────
