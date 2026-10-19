import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../auth/data/auth_repository.dart';
import '../data/machines_repository.dart';
import 'gym_machines_screen.dart';
import 'machine_profile_screen.dart';
import 'machine_scan_screen.dart';

/// «NEXUS Scan — امسح الجهاز» on the home and workout tabs, for every
/// member of a gym: scan a machine (or find it) to see what it is, how to
/// use it and what to do on it. Before the gym has put its machines on it,
/// staff who may add them are taken there, and players are told so.
class NexusScanBar extends ConsumerWidget {
  const NexusScanBar({super.key, this.padding});

  /// Defaults to the workout tab's.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gymId = ref.watch(currentUserModelProvider).asData?.value?.gymId;
    if (gymId == null || gymId.isEmpty) return const SizedBox.shrink();
    final machines = ref.watch(gymMachinesProvider).asData?.value ?? const [];
    final canManage = ref.watch(canManageMachinesProvider);
    Future<void> open(bool search) async {
      if (machines.isEmpty) {
        if (canManage) {
          await Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const GymMachinesScreen()));
        } else {
          AppSnackbar.info(
              context,
              L.t("Your gym hasn't added its machines to NEXUS Scan yet.",
                  'ناديك لسا ما ضاف أجهزته على NEXUS Scan.'));
        }
        return;
      }
      final m = search
          ? await showMachineSearch(context)
          : await scanMachine(context);
      if (m != null && context.mounted) await openMachineFromScan(context, m);
    }

    return Padding(
      padding: padding ?? EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.6.h),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(3.5.w),
              onTap: () => open(false),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
                decoration: BoxDecoration(
                  color: Ax.ink,
                  borderRadius: BorderRadius.circular(3.5.w),
                ),
                child: Row(
                  children: [
                    Icon(Icons.qr_code_scanner_rounded,
                        color: Colors.white, size: 19.sp),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('NEXUS Scan',
                              style: TextStyle(
                                  fontSize: 14.5.sp,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white)),
                          Text(
                            machines.isEmpty && canManage
                                ? L.t('Add your machines and their exercise videos',
                                    'ضيف أجهزة النادي وفيديوهات تمارينها')
                                : L.t('Scan a machine — its exercises, videos and how-to',
                                    'امسح الجهاز — تمارينه بالفيديو وطريقة استعماله'),
                            style: TextStyle(
                                fontSize: 12.sp, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(width: 2.w),
          IconButton.filledTonal(
            tooltip: L.t('Find a machine', 'دوّر على جهاز'),
            onPressed: () => open(true),
            icon: Icon(Icons.search_rounded, size: 20.sp),
          ),
        ],
      ),
    );
  }
}
