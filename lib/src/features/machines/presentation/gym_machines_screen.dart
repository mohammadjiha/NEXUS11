import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/widgets/app_snackbar.dart';
import '../../admin/data/admin_repository.dart';
import '../../auth/data/auth_repository.dart';
import '../../gym/data/exercises_repository.dart';
import '../../gym/models/exercise_model.dart';
import '../../smart_workout/presentation/screens/gym_training_screen.dart'
    show pickLibraryExercises;
import '../data/machines_repository.dart';
import '../models/machine_models.dart';
import 'machine_exercise_editor.dart';
import 'machine_stickers.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'gym_machines_screen/machine_photo.dart';
part 'gym_machines_screen/machine_edit_screen_state.dart';

/// «أجهزة النادي» (NEXUS Scan) — the gym's actual machines: add one from the
/// library, give it a name, place and exercises, set its status, print its
/// QR sticker. For the owner, admins and the gym's coaches.
class GymMachinesScreen extends ConsumerWidget {
  const GymMachinesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId ?? '';
    final canManage = ref.watch(canManageMachinesProvider);
    final machines =
        ref.watch(gymMachinesProvider).asData?.value ?? const <GymMachine>[];
    final types = ref.watch(machineTypesProvider).asData?.value;
    final reports = ref.watch(openMachineReportsProvider).asData?.value ??
        const <MachineReport>[];
    final gymName =
        '${ref.watch(gymInfoProvider(gymId)).asData?.value['name'] ?? ''}';

    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.ground,
        elevation: 0,
        foregroundColor: Ax.ink,
        title: Text(
          L.t('Gym machines · NEXUS Scan', 'أجهزة النادي · NEXUS Scan'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
        ),
        actions: [
          if (canManage && machines.isNotEmpty)
            IconButton(
              tooltip: L.t('Print all stickers', 'اطبع كل الملصقات'),
              icon: const AppGlyph(PhosphorIconsDuotone.printer),
              onPressed: () =>
                  printMachineStickers(machines, gymName: gymName),
            ),
        ],
      ),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              backgroundColor: Ax.orange,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const MachineEditScreen(),
              )),
              icon: const AppGlyph(PhosphorIconsDuotone.plus, color: Ax.onOrange),
              label: Text(
                L.t('Add a machine', 'أضف جهاز'),
                style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.onOrange),
              ),
            )
          : null,
      body: !canManage
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(8.w),
                child: Text(
                  L.t(
                    "The gym's owner and coaches manage its machines.",
                    'صاحب النادي والمدربين هم اللي بيديروا الأجهزة.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.sp, color: Ax.muted),
                ),
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 12.h),
              children: [
                if (reports.isNotEmpty) ...[
                  _ReportsCard(reports: reports, machines: machines),
                  SizedBox(height: 1.6.h),
                ],
                if (machines.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 6.h),
                    child: Text(
                      L.t(
                        'No machines yet. Add each one on the floor — two leg presses are two machines, each with its own QR.',
                        'لسا ما في أجهزة. ضيف كل جهاز موجود — جهازين ضغط أرجل يعني جهازين، كل واحد إله QR.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14.sp, color: Ax.muted, height: 1.5),
                    ),
                  ),
                for (final m in machines)
                  _MachineTile(
                    machine: m,
                    type: machineTypeOf(types, m.typeId),
                    reports:
                        reports.where((r) => r.machineId == m.id).length,
                  ),
              ],
            ),
    );
  }
}
