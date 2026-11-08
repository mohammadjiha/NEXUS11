import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../admin/data/admin_repository.dart';
import '../../../admin/presentation/screens/import_players_screen.dart';
import '../../data/super_admin_repository.dart';
import '../../data/super_admin_service.dart';

part 'super_admin_gym_detail_screen/stats_strip.dart';
part 'super_admin_gym_detail_screen/super_admin_payment_sheet.dart';

/// Super Admin → Gym Detail
/// Shows coaches + players for a specific gym.
class SuperAdminGymDetailScreen extends ConsumerWidget {
  final Map<String, dynamic> gym;

  const SuperAdminGymDetailScreen({super.key, required this.gym});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gymId   = gym['id'] as String? ?? '';
    final gymName = gym['name'] as String? ?? 'Gym';
    final city    = gym['city'] as String? ?? '';
    final isActive = gym['isActive'] as bool? ?? true;

    final coachesAsync  = ref.watch(gymCoachesStreamProvider(gymId));
    final playersAsync  = ref.watch(gymPlayersStreamProvider(gymId));
    final allPlayers    = playersAsync.asData?.value ?? [];

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A0F),
        elevation: 0,
        leading: AppBackButton(onPressed: () => Navigator.pop(context)),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(gymName,
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800)),
            if (city.isNotEmpty)
              Text(city,
                  style: TextStyle(color: Colors.white38, fontSize: 9.sp)),
          ],
        ),
        actions: [
          Container(
            margin: EdgeInsets.only(right: 4.w),
            padding:
                EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.5.h),
            decoration: BoxDecoration(
              color: isActive
                  ? Hp.good.withValues(alpha: 0.15)
                  : Colors.red.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              isActive ? L.t('Active', 'نشط') : L.t('Suspended', 'موقوف'),
              style: TextStyle(
                fontSize: 9.sp,
                fontWeight: FontWeight.w700,
                color: isActive
                    ? Hp.good
                    : Hp.danger,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        // Slivers, so the players list is built lazily: a gym of 270
        // members used to build every card up front before showing any.
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 0),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
            // ── Stats strip ──────────────────────────────────────────
            _StatsStrip(coachesAsync: coachesAsync, playersAsync: playersAsync),
            SizedBox(height: 2.h),

            // ── Coaches section ──────────────────────────────────────
            _SectionHeader(
              icon: Icons.sports_rounded,
              label: L.t('Coaches', 'المدربون'),
              count: coachesAsync.asData?.value.length,
            ),
            SizedBox(height: 1.h),
            coachesAsync.when(
              loading: () => const SkeletonListPage(),
              error: (e, _) => _ErrorTile('$e'),
              data: (coaches) {
                if (coaches.isEmpty) {
                  return _EmptyState(
                      icon: '🧑‍💼', message: L.t('No coaches in this club', 'لا يوجد مدربون في هذا النادي'));
                }
                return Column(
                  children: coaches
                      .map((c) => _CoachCard(
                            coach: c,
                            allPlayers: allPlayers,
                          ))
                      .toList(),
                );
              },
            ),

            SizedBox(height: 2.5.h),

            // ── Players section ──────────────────────────────────────
            Row(
              children: [
                Expanded(
                  child: _SectionHeader(
                    icon: Icons.fitness_center_rounded,
                    label: L.t('Players', 'اللاعبون'),
                    count: playersAsync.asData?.value.length,
                  ),
                ),
                GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ImportPlayersScreen(overrideGymId: gymId),
                    ),
                  ),
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
                    decoration: BoxDecoration(
                      color: const Color(0xFF5BA8FF).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.upload_file_rounded,
                            color: const Color(0xFF5BA8FF), size: 11.sp),
                        SizedBox(width: 1.w),
                        Text(L.t('Import', 'استيراد'),
                            style: TextStyle(
                                fontSize: 9.sp,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF5BA8FF))),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.h),
                ]),
              ),
            ),
            playersAsync.when(
              loading: () => const SliverToBoxAdapter(
                child: SkeletonListPage(),
              ),
              error: (e, _) => SliverToBoxAdapter(child: _ErrorTile('$e')),
              data: (players) {
                if (players.isEmpty) {
                  return SliverToBoxAdapter(
                    child: _EmptyState(
                        icon: '🏋️', message: L.t('No players in this club', 'لا يوجد لاعبون في هذا النادي')),
                  );
                }
                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 4.h),
                  sliver: SliverList.builder(
                    itemCount: players.length,
                    itemBuilder: (_, i) => _PlayerTile(player: players[i]),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ── Stats strip ───────────────────────────────────────────────────────────────
