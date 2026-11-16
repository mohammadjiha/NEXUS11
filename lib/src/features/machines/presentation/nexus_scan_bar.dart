import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/design/nexus_tokens.dart';
import '../../../core/widgets/app_icon.dart';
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
  const NexusScanBar({super.key, this.padding, this.tile = false});

  /// Defaults to the workout tab's.
  final EdgeInsetsGeometry? padding;

  /// Half a row on the workout tab («أدوات الصالة»), next to the spotting
  /// switch: icon and search on top, the name and one line under them. No
  /// padding of its own.
  final bool tile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gymId = ref.watch(currentUserModelProvider.select((u) => u.asData?.value?.gymId));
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

    final sub = machines.isEmpty && canManage
        ? L.t(
            'Add your machines and their exercise videos',
            'ضيف أجهزة النادي وفيديوهات تمارينها',
          )
        : L.t(
            'Scan a machine — its exercises, videos and how-to',
            'امسح الجهاز — تمارينه بالفيديو وطريقة استعماله',
          );
    final icon = Container(
      width: tile ? 10.w : 12.w,
      height: tile ? 10.w : 12.w,
      decoration: const BoxDecoration(
        color: Ax.orangeBg,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: AppIcon(AppIcons.machineScan, size: tile ? 7.5.w : 9.w),
    );
    final end = machines.isNotEmpty
        ? Tooltip(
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
                child: AppGlyph(
                  PhosphorIconsDuotone.magnifyingGlass,
                  color: Ax.ink,
                  size: NxIconSize.xs,
                ),
              ),
            ),
          )
        : AppGlyph(
            PhosphorIconsDuotone.caretRight, matchTextDirection: true,
            size: NxIconSize.xs * 0.8,
            color: Ax.muted,
          );

    if (tile) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: NxRadius.lgAll,
          onTap: () => open(false),
          child: Ink(
            padding: EdgeInsets.all(3.6.w),
            decoration: Ax.card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [icon, const Spacer(), end]),
                const Spacer(),
                SizedBox(height: 1.4.h),
                Text(
                  'NEXUS Scan',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.ink,
                  ),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  sub,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: Ax.muted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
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
                icon,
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
                        sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: NxType.caption.copyWith(color: Ax.muted),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: NxSpace.xs),
                end,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
