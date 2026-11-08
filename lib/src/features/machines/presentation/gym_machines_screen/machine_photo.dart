part of '../gym_machines_screen.dart';

String machineStatusLabel(MachineStatus s) => switch (s) {
      MachineStatus.available => L.t('Available', 'متاح'),
      MachineStatus.maintenance => L.t('Under maintenance', 'تحت الصيانة'),
      MachineStatus.outOfService => L.t('Out of service', 'خارج الخدمة'),
    };

(Color, Color) machineStatusColors(MachineStatus s) => switch (s) {
      MachineStatus.available => (Ax.goodText, Ax.goodBg),
      MachineStatus.maintenance => (Ax.orangeText, Ax.orangeBg),
      MachineStatus.outOfService => (Ax.danger, Ax.warnBg),
    };

String machineTypeName(MachineType? t) =>
    t == null ? '' : (L.isAr ? t.ar : t.en);

/// The staff's photo of [machine], or a machine icon when there is none.
class MachinePhoto extends StatelessWidget {
  const MachinePhoto({
    super.key,
    required this.url,
    required this.size,
    this.radius,
  });

  final String url;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final icon = Container(
      width: size,
      height: size,
      color: Ax.fill,
      alignment: Alignment.center,
      child: AppGlyph(PhosphorIconsDuotone.barbell,
          color: Ax.muted, size: size * 0.45),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius ?? size * 0.22),
      child: url.isEmpty
          ? icon
          : CachedNetworkImage(
              imageUrl: url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              placeholder: (_, _) => icon,
              errorWidget: (_, _, _) => icon,
            ),
    );
  }
}

class _ReportsCard extends ConsumerWidget {
  const _ReportsCard({required this.reports, required this.machines});
  final List<MachineReport> reports;
  final List<GymMachine> machines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final byId = {for (final m in machines) m.id: m};
    final ids = {for (final r in reports) r.machineId};
    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Ax.warnBg,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            L.t('Fault reports', 'بلاغات أعطال'),
            style: TextStyle(
                fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.warn),
          ),
          for (final id in ids)
            if (byId[id] case final m?)
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${m.name} · ${m.code} — ${reports.where((r) => r.machineId == id).length} ${L.t('reports', 'بلاغ')}',
                            style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w800,
                                color: Ax.ink),
                          ),
                          for (final r in reports.where(
                              (r) => r.machineId == id && r.note.isNotEmpty))
                            Text('“${r.note}”',
                                style: TextStyle(
                                    fontSize: 12.5.sp, color: Ax.inkSoft)),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      icon: const AppGlyph(PhosphorIconsDuotone.dotsThreeVertical),
                      onSelected: (v) async {
                        final me =
                            ref.read(currentUserModelProvider).asData?.value;
                        final gymId = me?.gymId ?? '';
                        if (me == null || gymId.isEmpty) return;
                        final repo = ref.read(machinesRepositoryProvider);
                        try {
                          if (v == 'maint') {
                            await repo.setStatus(
                                gymId, me.uid, id, MachineStatus.maintenance);
                          } else {
                            await repo.resolveReports(gymId, me.uid, id);
                          }
                        } catch (caught) {
                          logIgnoredError(caught, 'machines.machine_photo');
                          if (context.mounted) {
                            AppSnackbar.error(
                                context, L.t("Couldn't save", 'ما انحفظ'));
                          }
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(
                          value: 'maint',
                          child: Text(L.t('Mark under maintenance',
                              'حطّه تحت الصيانة')),
                        ),
                        PopupMenuItem(
                          value: 'ok',
                          child: Text(L.t('Checked — it works',
                              'اتأكدت — شغّال')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _MachineTile extends StatelessWidget {
  const _MachineTile({
    required this.machine,
    required this.type,
    required this.reports,
  });
  final GymMachine machine;
  final MachineType? type;
  final int reports;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = machineStatusColors(machine.status);
    return Container(
      margin: EdgeInsets.only(bottom: 1.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.5.w),
        border: Border.all(color: Ax.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(3.5.w),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => MachineEditScreen(machine: machine),
        )),
        child: Padding(
          padding: EdgeInsets.all(3.5.w),
          child: Row(
            children: [
              if (machine.photoUrl.isNotEmpty) ...[
                MachinePhoto(url: machine.photoUrl, size: 12.w),
                SizedBox(width: 2.5.w),
              ],
              Container(
                padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.8.h),
                decoration: BoxDecoration(
                  color: Ax.fill,
                  borderRadius: BorderRadius.circular(2.w),
                ),
                child: Text(
                  machine.code,
                  style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink,
                      letterSpacing: 1),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(machine.name,
                        style: TextStyle(
                            fontSize: 14.5.sp,
                            fontWeight: FontWeight.w800,
                            color: Ax.ink)),
                    Text(
                      [
                        machineTypeName(type),
                        if (machine.location.isNotEmpty) machine.location,
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: TextStyle(fontSize: 12.sp, color: Ax.muted),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding:
                        EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.4.h),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(machineStatusLabel(machine.status),
                        style: TextStyle(
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w800,
                            color: fg)),
                  ),
                  if (reports > 0 || machine.flagged)
                    Padding(
                      padding: EdgeInsets.only(top: 0.4.h),
                      child: Text(
                        L.t('$reports reports', '$reports بلاغ'),
                        style: TextStyle(
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w800,
                            color: Ax.warn),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Add or edit one machine.
class MachineEditScreen extends ConsumerStatefulWidget {
  const MachineEditScreen({super.key, this.machine});
  final GymMachine? machine;

  @override
  ConsumerState<MachineEditScreen> createState() => _MachineEditScreenState();
}
