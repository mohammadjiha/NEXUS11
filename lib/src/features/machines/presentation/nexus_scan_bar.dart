import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/design/nexus_tokens.dart';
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
          await Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const GymMachinesScreen()),
          );
        } else {
          AppSnackbar.info(
            context,
            L.t(
              "Your gym hasn't added its machines to NEXUS Scan yet.",
              'ناديك لسا ما ضاف أجهزته على NEXUS Scan.',
            ),
          );
        }
        return;
      }
      final m = search
          ? await showMachineSearch(context)
          : await scanMachine(context);
      if (m != null && context.mounted) await openMachineFromScan(context, m);
    }

    // The same white card as the Home cards (Form Checker): an icon chip,
    // the name and one line, with search as a quiet chip at the end.
    return Padding(
      padding: padding ?? EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.6.h),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: NxRadius.lgAll,
          onTap: () => open(false),
          child: Ink(
            padding: EdgeInsets.all(NxSpace.md),
            decoration: Ax.card,
            child: Row(
              children: [
                Container(
                  width: 12.w,
                  height: 12.w,
                  decoration: const BoxDecoration(
                    color: Ax.orangeBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.qr_code_scanner_rounded,
                    color: Ax.orangeText,
                    size: NxIconSize.md,
                  ),
                ),
                SizedBox(width: NxSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'NEXUS Scan',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NxType.heading.copyWith(color: Ax.ink),
                      ),
                      SizedBox(height: NxSpace.xxs * 0.5),
                      Text(
                        machines.isEmpty && canManage
                            ? L.t(
                                'Add your machines and their exercise videos',
                                'ضيف أجهزة النادي وفيديوهات تمارينها',
                              )
                            : L.t(
                                'Scan a machine — its exercises, videos and how-to',
                                'امسح الجهاز — تمارينه بالفيديو وطريقة استعماله',
                              ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: NxType.caption.copyWith(color: Ax.muted),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: NxSpace.xs),
                if (machines.isNotEmpty)
                  Tooltip(
                    message: L.t('Find a machine', 'دوّر على جهاز'),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => open(true),
                      child: Container(
                        width: 10.w,
                        height: 10.w,
                        decoration: const BoxDecoration(
                          color: Ax.fill,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.search_rounded,
                          color: Ax.ink,
                          size: NxIconSize.xs,
                        ),
                      ),
                    ),
                  )
                else
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: NxIconSize.xs * 0.8,
                    color: Ax.muted,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
