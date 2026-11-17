import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../../core/providers/locale_provider.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../core/widgets/spinning_dumbbell.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coach_attendance/admin_coach_attendance_screen.dart';
import '../../../machines/presentation/gym_machines_screen.dart';
import '../../../smart_workout/presentation/screens/gym_training_screen.dart';
import '../../../smart_workout/presentation/widgets/gym_missing_exercises_tile.dart';
import '../../../spotter/spotter_widgets.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import 'admin_checkin_view.dart';
import 'admin_subscription_plans_view.dart';

part 'admin_more_view/assign_players_sheet.dart';
part 'admin_more_view/coach_detail_sheet.dart';
part 'admin_more_view/dumbbell_loader.dart';
part 'admin_more_view/edit_coach_sheet.dart';
part 'admin_more_view/invite_coach_sheet.dart';
part 'admin_more_view/invite_codes_sheet.dart';
part 'admin_more_view/topbar.dart';
part 'admin_more_view/coach_card.dart';

class AdminMoreView extends ConsumerWidget {
  const AdminMoreView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = user?.gymId ?? '';
    final adminUid = user?.uid ?? '';

    final coachesAsync = ref.watch(adminCoachesProvider(gymId));
    final playersAsync = ref.watch(adminPlayersProvider(gymId));
    final allPlayers = playersAsync.asData?.value ?? [];

    return SafeArea(
      child: Column(
        children: [
          _buildTopbar(context, ref, gymId),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(adminCoachesProvider(gymId));
                ref.invalidate(adminPlayersProvider(gymId));
              },
              color: Hp.orange,
              backgroundColor: Colors.white,
              child: ListView(
                padding: EdgeInsets.only(bottom: 12.h),
                children: [
                  _buildSettingsCard(context, ref, gymId, adminUid),
                  if (gymId.isNotEmpty)
                    Container(
                      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      // Its own Material, so the tile's tap ripple shows above the white card.
                      child: Material(
                        type: MaterialType.transparency,
                        child: GymLocationTile(gymId: gymId),
                      ),
                    ),
                  // Coaches' shift hours and check-in / check-out by location.
                  if (gymId.isNotEmpty)
                    Container(
                      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      // Its own Material, so the tile's tap ripple shows above the white card.
                      child: Material(
                        type: MaterialType.transparency,
                        child: CoachAttendanceTile(gymId: gymId),
                      ),
                    ),
                  // Exercises members reported as not on the gym floor.
                  if (gymId.isNotEmpty)
                    Container(
                      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      // Its own Material, so the tile's tap ripple shows above the white card.
                      child: Material(
                        type: MaterialType.transparency,
                        child: GymMissingExercisesTile(gymId: gymId),
                      ),
                    ),
                  // The gym's equipment, and alternatives per exercise.
                  if (gymId.isNotEmpty)
                    Container(
                      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      // Its own Material, so the tile's tap ripple shows above the white card.
                      child: const Material(
                        type: MaterialType.transparency,
                        child: GymTrainingTile(),
                      ),
                    ),
                  // NEXUS Scan: the gym's actual machines and their QR codes.
                  if (gymId.isNotEmpty)
                    Container(
                      margin: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(4.w),
                      ),
                      // Its own Material, so the tile's tap ripple shows above the white card.
                      child: const Material(
                        type: MaterialType.transparency,
                        child: GymMachinesTile(),
                      ),
                    ),
                  SizedBox(height: 1.h),
                  _buildCoachesSection(
                    context,
                    ref,
                    coachesAsync,
                    allPlayers,
                    gymId,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Top bar ───────────────────────────────────────────────────────────────
}

// ─── Coach Detail Sheet ───────────────────────────────────────────────────────

/// The phone sheets of «More», for hosts that present them their own way
/// (the desktop admin program shows them in a side panel).
Widget adminCoachDetailSheet(
  WidgetRef ref,
  UserModel coach,
  List<UserModel> allPlayers,
  String gymId,
) => _CoachDetailSheet(
  coach: coach,
  assignedPlayers:
      allPlayers.where((p) => p.assignedCoachUid == coach.uid).toList(),
  allPlayers: allPlayers,
  gymId: gymId,
  adminRepo: ref.read(adminRepositoryProvider),
  onRefresh: () {
    ref.invalidate(adminCoachesProvider(gymId));
    ref.invalidate(adminPlayersProvider(gymId));
  },
);

Widget adminGymSettingsSheet(WidgetRef ref, String gymId) => _GymSettingsSheet(
  gymId: gymId,
  adminRepo: ref.read(adminRepositoryProvider),
);

Widget adminInviteCoachSheet(WidgetRef ref, String gymId) => _InviteCoachSheet(
  gymId: gymId,
  onInvited: () => ref.invalidate(adminCoachesProvider(gymId)),
);
